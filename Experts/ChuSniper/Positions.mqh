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
// Keep low bits through split fills, including credits offsetting charges.
struct CompensatedSum
{
   double sum,correction;
   void Add(const double amount)
   {
      double next=sum+amount;
      correction+=MathAbs(sum)>=MathAbs(amount)?(sum-next)+amount:(amount-next)+sum;
      sum=next;
   }
   double Value() const {return sum+correction;}
};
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
// Determine the BE activation side without opening an order or querying history.
// The same symbol/Magic policy as the managed position collector applies.
int ResolveBEActivationSide(const int selected)
{
   bool buys=false,sells=false;
   for(int i=0;i<PositionsTotal();i++)
   {
      if(!PositionGetTicket(i) || PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      if(!IncludeOtherPositions && PositionGetInteger(POSITION_MAGIC)!=(long)Magic) continue;
      long type=PositionGetInteger(POSITION_TYPE);
      if(type==POSITION_TYPE_BUY) buys=true;
      else if(type==POSITION_TYPE_SELL) sells=true;
      if(buys && sells) return selected;
   }
   return buys?1:sells?-1:0;
}
bool ReadOpeningCost(PositionRow &row)
{
   if(!row.identifier || !HistorySelectByPosition(row.identifier))return false;
   CompensatedSum volume={},fees={};
   bool feeKnown=true;
   for(int j=0;j<HistoryDealsTotal();j++)
   {
      ulong deal=HistoryDealGetTicket(j);
      if(!deal){feeKnown=false;continue;}
      long entryKind=0;
      if(!HistoryDealGetInteger(deal,DEAL_ENTRY,entryKind)){feeKnown=false;continue;}
      if(entryKind!=DEAL_ENTRY_IN) continue;
      double v=0,commission=0,fee=0;
      if(!HistoryDealGetDouble(deal,DEAL_VOLUME,v) || !HistoryDealGetDouble(deal,DEAL_COMMISSION,commission) ||
         !HistoryDealGetDouble(deal,DEAL_FEE,fee) || !MathIsValidNumber(v) || v<=0 ||
         !MathIsValidNumber(commission) || !MathIsValidNumber(fee)){feeKnown=false;continue;}
      volume.Add(v);fees.Add(commission);fees.Add(fee);
   }
   double inVolume=volume.Value();
   if(inVolume>0) row.cost=fees.Value()*(row.vol/inVolume);
   return feeKnown && inVolume>0 && inVolume+1e-8>=row.vol &&
      MathIsValidNumber(inVolume) && MathIsValidNumber(row.cost);
}
int CollectManagedPositionsForSide(PositionRow &rows[],const int direction,bool useUiCache=false)
{
   ArrayResize(rows,0);
   for(int i=0;i<PositionsTotal();i++)
   {
      ulong id=PositionGetTicket(i);
      if(!id || PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      if(PositionGetInteger(POSITION_TYPE)!=(direction>0?POSITION_TYPE_BUY:POSITION_TYPE_SELL)) continue;
      if(!IncludeOtherPositions && PositionGetInteger(POSITION_MAGIC)!=(long)Magic) continue;
      int n=ArraySize(rows);
      ArrayResize(rows,n+1);
      rows[n].id=id;rows[n].identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      rows[n].open=PositionGetDouble(POSITION_PRICE_OPEN);
      rows[n].vol=PositionGetDouble(POSITION_VOLUME);
      rows[n].stop=PositionGetDouble(POSITION_SL);
      rows[n].target=PositionGetDouble(POSITION_TP);
      rows[n].swap=PositionGetDouble(POSITION_SWAP);
      rows[n].cost=0;rows[n].costKnown=false;
      rows[n].gross=PositionGetDouble(POSITION_PROFIT);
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
      ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(!identifier || identifier!=rows[i].identifier)continue;
      int cached=-1;
      if(useUiCache)
      {
         for(int k=0;k<ArraySize(uiFeeCache);k++) if(uiFeeCache[k].id==rows[i].id){cached=k;break;}
         if(cached>=0 && uiFeeCache[cached].identifier==identifier &&
            MathAbs(uiFeeCache[cached].volume-rows[i].vol)<1e-8 &&
            GetTickCount64()-uiFeeCache[cached].refreshed<5000)
         {
            rows[i].cost=uiFeeCache[cached].cost;rows[i].costKnown=true;
            continue;
         }
      }
      rows[i].costKnown=ReadOpeningCost(rows[i]);
      if(useUiCache && rows[i].costKnown)
      {
         if(cached<0){cached=ArraySize(uiFeeCache);ArrayResize(uiFeeCache,cached+1);}
         uiFeeCache[cached].id=rows[i].id;uiFeeCache[cached].identifier=identifier;
         uiFeeCache[cached].volume=rows[i].vol;uiFeeCache[cached].cost=rows[i].cost;
         uiFeeCache[cached].refreshed=GetTickCount64();
      }
   }
   for(int i=0;i<ArraySize(rows);i++)
      rows[i].floatPL=PositionNet(rows[i].gross,rows[i].swap,rows[i].cost);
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
double PositionProfitAtLevel(const PositionRow &row,const double level,const int direction,const bool requireKnownCost=false)
{
   double value=0;
   if((requireKnownCost && !row.costKnown) ||
      !OrderCalcProfit(direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL,_Symbol,row.vol,row.open,level,value) ||
      !MathIsValidNumber(value+row.swap+row.cost)) return EMPTY_VALUE;
   return NetAfterRoundoff(PositionNet(value,row.swap,row.cost),MathAbs(value)+MathAbs(row.swap)+MathAbs(row.cost));
}
double ProfitAtPriceLevel(PositionRow &rows[],double level,const int direction,const bool requireKnownCost=false)
{
   ProfitTotal total={};
   for(int i=0;i<ArraySize(rows);i++)
   {
      double value=PositionProfitAtLevel(rows[i],level,direction,requireKnownCost);
      if(value==EMPTY_VALUE) return EMPTY_VALUE;
      total.Add(rows[i],value);
   }
   return MathIsValidNumber(total.Net())?total.Net():EMPTY_VALUE;
}
double CalculateBreakEvenPrice(PositionRow &rows[],const int direction,const bool requireKnownCost=false)
{
   double sum=0,vol=0;
   for(int i=0;i<ArraySize(rows);i++){sum+=rows[i].open*rows[i].vol;vol+=rows[i].vol;}
   if(vol<=0) return 0;
   double base=sum/vol, move=MathMax(_Point*100,SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE));
   double a=ProfitAtPriceLevel(rows,base,direction,requireKnownCost), b=ProfitAtPriceLevel(rows,base+move,direction,requireKnownCost);
   if(a==EMPTY_VALUE || b==EMPTY_VALUE || MathAbs(a-b)<1e-10)
      return requireKnownCost?0:NormalizeTradePrice(base);
   return NormalizeTradePrice(base-a*move/(b-a));
}
