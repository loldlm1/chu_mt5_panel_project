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
#include "LiveInventory.mqh"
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
bool ReadManagedSide(int &side)
{
   side=0;
   string symbol=PositionGetString(POSITION_SYMBOL);
   if(GetLastError()!=0 || symbol=="")return false;
   if(symbol!=_Symbol)return true;
   if(!IncludeOtherPositions)
   {
      long magic=PositionGetInteger(POSITION_MAGIC);
      if(GetLastError()!=0)return false;
      if(magic!=(long)Magic)return true;
   }
   long type=PositionGetInteger(POSITION_TYPE);
   if(GetLastError()!=0)return false;
   side=type==POSITION_TYPE_BUY?1:type==POSITION_TYPE_SELL?-1:0;
   return side!=0;
}
int SelectedManagedSide()
{
   int side=0;
   return ReadManagedSide(side)?side:0;
}
// Unreadable is different from outside scope. Retain the verified
// subset for explicit exits and protective stops, never for a total.
const int MANAGED_SIDE_UNKNOWN=2;
void ReadInventoryPosition(const int index,ulong &ticket,ulong &identifier,int &side)
{
   ResetLastError();
   ticket=PositionGetTicket(index);identifier=0;side=MANAGED_SIDE_UNKNOWN;
   if(!ticket || GetLastError()!=0){ticket=0;return;}
   identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   if(GetLastError()!=0)identifier=0;
   // A missing identifier need not erase a verified exclusion.
   ResetLastError();
   if(!ReadManagedSide(side))side=MANAGED_SIDE_UNKNOWN;
}
bool ReadManagedInventory(LiveInventory &live,int &sides[],const int individualSide=0)
{
   ResetLastError();
   int count=PositionsTotal();
   if(!live.Start(count,0) || ArrayResize(sides,count)!=count)return false;
   bool complete=true;
   for(int i=0;i<count;i++)
   {
      ReadInventoryPosition(i,live.positions[i],live.identifiers[i],sides[i]);
      if(sides[i]==MANAGED_SIDE_UNKNOWN)complete=false;
   }
   ResetLastError();
   int current=PositionsTotal();
   bool stable=current==count && GetLastError()==0;
   if(!live.Complete(current,0))complete=false;
   for(int i=0;i<count;i++)
   {
      ulong ticket,identifier;int side;
      ReadInventoryPosition(i,ticket,identifier,side);
      if(!ticket || ticket!=live.positions[i])stable=false;
      if(!ticket || !identifier || ticket!=live.positions[i] || identifier!=live.identifiers[i])
      {
         // A changed pair can also contradict another row in this pass.
         for(int j=0;j<count;j++)
            if((ticket && live.positions[j]==ticket && identifier && live.identifiers[j]!=identifier) ||
               (identifier && live.identifiers[j]==identifier && live.positions[j]!=ticket))
               sides[j]=MANAGED_SIDE_UNKNOWN;
         bool excluded=side==0 || (individualSide!=0 && side==-individualSide);
         if(!excluded || side!=sides[i])sides[i]=MANAGED_SIDE_UNKNOWN;
         complete=false;
      }
      else if(side!=sides[i])
      {sides[i]=MANAGED_SIDE_UNKNOWN;complete=false;}
   }
   ResetLastError();
   if(PositionsTotal()!=count || GetLastError()!=0)stable=false;
   if(individualSide!=0)
   {
      // Rank before dropping unreadable or conflicting rows. A lower
      // unreadable side cannot displace a verified higher ticket.
      int highest=-1;
      if(stable && (complete || DistinctTickets(live.positions,count)))
         for(int i=0;i<count;i++)
            if((sides[i]==individualSide || sides[i]==MANAGED_SIDE_UNKNOWN) &&
               (highest<0 || live.positions[i]>live.positions[highest]))highest=i;
      for(int i=0;i<count;i++)if(i!=highest)sides[i]=0;
   }
   // Compare against the entire inventory, including opposite and
   // excluded positions. Preserve independently identified Group rows.
   if(!complete)
      for(int i=0;i<count;i++)
      {
         if(sides[i]==0 || sides[i]==MANAGED_SIDE_UNKNOWN)continue;
         for(int j=0;j<count;j++)
         {
            if(i==j)continue;
            bool sameTicket=live.positions[j]==live.positions[i];
            bool samePosition=live.identifiers[j]==live.identifiers[i];
            if(sameTicket!=samePosition || (sameTicket && j<i))
            {sides[i]=MANAGED_SIDE_UNKNOWN;break;}
         }
      }
   return complete && stable;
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
int ResolveBEActivationSide(const int selected,bool &complete)
{
   bool buys=false,sells=false;
   LiveInventory live;int sides[];
   complete=ReadManagedInventory(live,sides);
   if(!complete)return 0;
   for(int i=0;i<ArraySize(sides);i++)
   {
      if(sides[i]>0)buys=true;
      else if(sides[i]<0)sells=true;
      if(buys && sells)return selected;
   }
   return buys?1:sells?-1:0;
}
// A negative count signals an incomplete selection. Only ticket-specific
// protective actions may use the remaining rows.
int CollectManagedPositionsForSide(PositionRow &rows[],const int direction,bool useUiCache=false)
{
   if(!useUiCache)InvalidatePositionFeeCache();
   ArrayResize(rows,0);
   LiveInventory live;int sides[];
   bool complete=ReadManagedInventory(live,sides,groupMode?0:direction);
   for(int i=0;i<ArraySize(sides);i++)
   {
      if(sides[i]!=direction)continue;
      ulong id=live.positions[i];
      ResetLastError();
      int side=0;
      if(!PositionSelectByTicket(id) || !ReadManagedSide(side) || side!=direction ||
         (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=live.identifiers[i] || GetLastError()!=0)
      {complete=false;continue;}
      int n=ArraySize(rows);
      if(ArrayResize(rows,n+1)!=n+1){complete=false;break;}
      rows[n].id=id;rows[n].identifier=live.identifiers[i];
      rows[n].open=PositionGetDouble(POSITION_PRICE_OPEN);
      rows[n].vol=PositionGetDouble(POSITION_VOLUME);
      if(GetLastError()!=0 || !MathIsValidNumber(rows[n].open) || rows[n].open<=0 ||
         !MathIsValidNumber(rows[n].vol) || rows[n].vol<=0){rows[n].vol=0;complete=false;}
      SelectedProtection(rows[n]);
      rows[n].cost=0;rows[n].costKnown=false;
      ResetLastError();
      rows[n].swap=PositionGetDouble(POSITION_SWAP);
      if(GetLastError()!=0 || !MathIsValidNumber(rows[n].swap))rows[n].swap=EMPTY_VALUE;
      ResetLastError();
      rows[n].gross=PositionGetDouble(POSITION_PROFIT);
      if(GetLastError()!=0 || !MathIsValidNumber(rows[n].gross))rows[n].gross=EMPTY_VALUE;
   }
   for(int i=1;i<ArraySize(rows);i++)
      for(int j=i;j>0 && direction*(rows[j].open-rows[j-1].open)>0;j--)
      {
         PositionRow tmp=rows[j];
         rows[j]=rows[j-1];
         rows[j-1]=tmp;
      }
   for(int i=0;i<ArraySize(rows);i++)
   {
      ulong identifier=rows[i].identifier;
      if(rows[i].vol<=0)continue;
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
   if(!complete)
   {
      for(int i=0;i<ArraySize(rows);i++){rows[i].costKnown=false;rows[i].floatPL=EMPTY_VALUE;}
      return -1;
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
