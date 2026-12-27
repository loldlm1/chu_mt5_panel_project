double NormalizeTradePrice(double p)
{
   double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   return NormalizeDouble(tick>0?MathRound(p/tick)*tick:p,_Digits);
}
double RoundVolumeDown(double v)
{
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   return step>0?NormalizeDouble(MathFloor(v/step+1e-9)*step,8):0;
}
ENUM_ORDER_TYPE SelectedOrderDirection(){return tradeSide>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;}
bool EstimateOrderProfit(double open,double end,double lots,double &result)
{
   return OrderCalcProfit(SelectedOrderDirection(),_Symbol,lots,open,end,result);
}
struct PositionRow {ulong id,identifier; double open,vol,stop,target,swap,cost,gross,floatPL; bool costKnown;};
#include "PositionHistory.mqh"
// Fold gross, swap and the allocated opening cost the same way for cached
// rows, freshly selected positions and projections.
double PositionNet(const double gross,const double swap,const double cost)
{
   CompensatedSum pnl={};
   pnl.Add(gross);pnl.Add(swap);pnl.Add(cost);
   return pnl.Value();
}
// Only preview/accounting displays reuse fee history; trade actions read it fresh.
struct PositionFeeCache
{
   ulong id,identifier,refreshed;
   double volume,cost;
};
PositionFeeCache uiFeeCache[];
void InvalidatePositionFeeCache(){ArrayResize(uiFeeCache,0);}
// Side and Magic can be zero. A failed read cannot establish scope.
int SelectedManagedSide()
{
   ResetLastError();
   if(PositionGetString(POSITION_SYMBOL)!=_Symbol ||
      (!IncludeOtherPositions && PositionGetInteger(POSITION_MAGIC)!=(long)Magic))return 0;
   long type=PositionGetInteger(POSITION_TYPE);
   if(GetLastError()!=0)return 0;
   return type==POSITION_TYPE_BUY?1:type==POSITION_TYPE_SELL?-1:0;
}
// Read both levels from the same selection. Only a successful read of zero
// means that the broker has no stop or target.
bool SelectedProtection(PositionRow &row)
{
   ResetLastError();
   row.stop=PositionGetDouble(POSITION_SL);row.target=PositionGetDouble(POSITION_TP);
   if(GetLastError()==0 && MathIsValidNumber(row.stop) && row.stop>=0 &&
      MathIsValidNumber(row.target) && row.target>=0)return true;
   row.stop=row.target=EMPTY_VALUE;
   return false;
}
// Determine the BE activation side without opening an order or querying history.
// The same symbol/Magic policy as the managed position collector applies.
int ResolveBEActivationSide(const int selected)
{
   bool buys=false,sells=false;
   for(int i=0;i<PositionsTotal();i++)
   {
      if(!PositionGetTicket(i))continue;
      int side=SelectedManagedSide();
      if(side>0)buys=true;
      else if(side<0)sells=true;
      if(buys && sells) return selected;
   }
   return buys?1:sells?-1:0;
}
int CollectManagedPositionsForSide(PositionRow &rows[],const int direction,bool useUiCache=false)
{
   // An action can discover stale or unavailable history before the next
   // transaction notification. Do not redisplay an older cached estimate.
   if(!useUiCache)InvalidatePositionFeeCache();
   ArrayResize(rows,0);
   for(int i=0;i<PositionsTotal();i++)
   {
      ulong id=PositionGetTicket(i);
      if(!id || SelectedManagedSide()!=direction)continue;
      int n=ArraySize(rows);
      ArrayResize(rows,n+1);
      rows[n].id=id;rows[n].identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      rows[n].open=PositionGetDouble(POSITION_PRICE_OPEN);
      rows[n].vol=PositionGetDouble(POSITION_VOLUME);
      if(GetLastError()!=0)rows[n].vol=0;
      SelectedProtection(rows[n]);
      rows[n].cost=0;rows[n].costKnown=false;
      ResetLastError();
      rows[n].swap=PositionGetDouble(POSITION_SWAP);
      if(GetLastError()!=0)rows[n].swap=EMPTY_VALUE;
      ResetLastError();
      rows[n].gross=PositionGetDouble(POSITION_PROFIT);
      if(GetLastError()!=0)rows[n].gross=EMPTY_VALUE;
   }
   for(int i=1;i<ArraySize(rows);i++)
      for(int j=i;j>0 && (groupMode?direction*(rows[j].open-rows[j-1].open)>0:rows[j].id>rows[j-1].id);j--)
      {
         PositionRow tmp=rows[j];
         rows[j]=rows[j-1];
         rows[j-1]=tmp;
      }
   if(!groupMode && ArraySize(rows)>1) ArrayResize(rows,1);
   for(int i=0;i<ArraySize(rows);i++)
   {
      if(!PositionSelectByTicket(rows[i].id)) continue;
      ResetLastError();
      ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(GetLastError()!=0 || !identifier || identifier!=rows[i].identifier || rows[i].vol<=0 || rows[i].open<=0)continue;
      int cached=-1;
      if(useUiCache)
      {
         for(int k=0;k<ArraySize(uiFeeCache);k++) if(uiFeeCache[k].id==rows[i].id){cached=k;break;}
         if(cached>=0 && uiFeeCache[cached].identifier==identifier &&
            SameBrokerVolume(uiFeeCache[cached].volume,rows[i].vol) &&
            GetTickCount64()-uiFeeCache[cached].refreshed<5000)
         {
            rows[i].cost=uiFeeCache[cached].cost;rows[i].costKnown=true;
            continue;
         }
      }
      rows[i].costKnown=OpeningCostForRemainder(identifier,direction>0,rows[i].vol,rows[i].cost);
      if(useUiCache && rows[i].costKnown)
      {
         if(cached<0){cached=ArraySize(uiFeeCache);ArrayResize(uiFeeCache,cached+1);}
         uiFeeCache[cached].id=rows[i].id;uiFeeCache[cached].identifier=identifier;
         uiFeeCache[cached].volume=rows[i].vol;uiFeeCache[cached].cost=rows[i].cost;
         uiFeeCache[cached].refreshed=GetTickCount64();
      }
   }
   for(int i=0;i<ArraySize(rows);i++)
      rows[i].floatPL=rows[i].costKnown && rows[i].gross!=EMPTY_VALUE && rows[i].swap!=EMPTY_VALUE?
         PositionNet(rows[i].gross,rows[i].swap,rows[i].cost):EMPTY_VALUE;
   return ArraySize(rows);
}
int CollectManagedPositions(PositionRow &rows[],bool useUiCache=false)
{
   return CollectManagedPositionsForSide(rows,tradeSide,useUiCache);
}
string BESideCaption(){return breakEvenSide>0?"BUY":"SELL";}
string TPSideCaption(){return takeProfitSide>0?"BUY":"SELL";}
// Ignore only roundoff at the scale of the amounts being offset. A fixed
// currency increment would discard real fractional fees after a partial exit.
double NetAfterRoundoff(const double net,const double magnitude)
{
   return MathAbs(net)<=8*DBL_EPSILON*magnitude?0:net;
}
struct ProfitTotal
{
   CompensatedSum balance;
   double magnitude;
   void Add(const double amount)
   {
      magnitude+=MathAbs(amount);
      balance.Add(amount);
   }
   void Add(const PositionRow &row,const double net)
   {
      magnitude+=MathAbs(row.swap)+MathAbs(row.cost);
      Add(net);
   }
   void AddFloating(const PositionRow &row,const double fraction=1)
   {
      // Do not round a ticket to one double before combining opposing lots.
      Add(row.gross*fraction);Add(row.swap*fraction);Add(row.cost*fraction);
   }
   void Merge(const ProfitTotal &other)
   {
      magnitude+=other.magnitude;
      balance.Add(other.balance.sum);
      balance.Add(other.balance.correction);
   }
   double Net() const {return NetAfterRoundoff(balance.Value(),magnitude);}
};
double FloatingProfit(const PositionRow &rows[])
{
   ProfitTotal total={};
   for(int i=0;i<ArraySize(rows);i++)
   {
      if(!rows[i].costKnown || rows[i].floatPL==EMPTY_VALUE)return EMPTY_VALUE;
      total.AddFloating(rows[i]);
   }
   return MathIsValidNumber(total.Net())?total.Net():EMPTY_VALUE;
}
double PositionProfitAtLevel(const PositionRow &row,const double level,const int direction)
{
   double value=0;
   if(!row.costKnown || row.swap==EMPTY_VALUE ||
      !OrderCalcProfit(direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,row.vol,row.open,level,value) ||
      !MathIsValidNumber(value+row.swap+row.cost)) return EMPTY_VALUE;
   return NetAfterRoundoff(PositionNet(value,row.swap,row.cost),MathAbs(value)+MathAbs(row.swap)+MathAbs(row.cost));
}
double ProfitAtPriceLevel(PositionRow &rows[],double level,const int direction)
{
   ProfitTotal total={};
   for(int i=0;i<ArraySize(rows);i++)
   {
      double value=PositionProfitAtLevel(rows[i],level,direction);
      if(value==EMPTY_VALUE) return EMPTY_VALUE;
      total.Add(rows[i],value);
   }
   return MathIsValidNumber(total.Net())?total.Net():EMPTY_VALUE;
}
double CalculateBreakEvenPrice(PositionRow &rows[],const int direction)
{
   double sum=0,vol=0;
   for(int i=0;i<ArraySize(rows);i++){sum+=rows[i].open*rows[i].vol;vol+=rows[i].vol;}
   if(vol<=0) return 0;
   double base=sum/vol, move=MathMax(_Point*100,SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE));
   double a=ProfitAtPriceLevel(rows,base,direction), b=ProfitAtPriceLevel(rows,base+move,direction);
   if(a==EMPTY_VALUE || b==EMPTY_VALUE || MathAbs(a-b)<1e-10)
      return 0;
   return NormalizeTradePrice(base-a*move/(b-a));
}
