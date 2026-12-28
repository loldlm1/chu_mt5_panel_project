#ifndef CSM_POSITION_HISTORY
#define CSM_POSITION_HISTORY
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
bool SameBrokerVolume(const double a,const double b)
{
   // Allow binary roundoff only, never an entire 8-decimal volume step.
   return MathIsValidNumber(a) && MathIsValidNumber(b) &&
      MathAbs(a-b)<=MathMin(1e-10,4*DBL_EPSILON*MathMax(MathAbs(a),MathAbs(b)));
}
// A stable count cannot prove distinct fills. Sort a copy of the IDs
// only after reading the deals in broker order, before accepting any sum.
struct BrokerTickets
{
   ulong tickets[];
   bool Add(const ulong ticket)
   {
      int n=ArraySize(tickets);
      if(!ticket || ArrayResize(tickets,n+1,128)!=n+1)return false;
      tickets[n]=ticket;
      return true;
   }
   bool Distinct()
   {
      int n=ArraySize(tickets);
      if(n<2)return true;
      if(!ArraySort(tickets))return false;
      for(int i=1;i<n;i++)if(tickets[i-1]==tickets[i])return false;
      return true;
   }
};
// Hedging positions do not reverse. Validate every volume transition
// before trusting opening costs, an entry receipt or the original risk.
struct PositionVolumeBalance
{
   CompensatedSum entered,exited;
   bool Add(const long type,const long kind,const bool buy,const double volume)
   {
      if(!MathIsValidNumber(volume) || volume<=0)return false;
      if((type==DEAL_TYPE_BUY)!=(kind==DEAL_ENTRY_IN?buy:!buy))return false;
      if(kind==DEAL_ENTRY_IN)entered.Add(volume);
      else if(kind==DEAL_ENTRY_OUT || kind==DEAL_ENTRY_OUT_BY)exited.Add(volume);
      else return false;
      return exited.Value()<=entered.Value() || SameBrokerVolume(exited.Value(),entered.Value());
   }
   bool Matches(const double live) const
   {
      return live>=0 && entered.Value()>0 && SameBrokerVolume(entered.Value(),exited.Value()+live);
   }
};
enum OpeningFeePolicy { NET_OPENING_FEES, OPENING_CHARGES_ONLY };
// In a hedging account an opening fill can be missing even if the
// visible entries cover the current volume. Account for every exit first.
bool OpeningCostFromSelection(const ulong identifier,const bool buy,const double live,double &cost,
                             const OpeningFeePolicy policy=NET_OPENING_FEES,const int maxDeals=INT_MAX)
{
   if(!identifier || !MathIsValidNumber(live) || live<=0)return false;
   ResetLastError();
   int count=HistoryDealsTotal();
   if(GetLastError()!=0 || count<=0 || count>maxDeals)return false;
   BrokerTickets selected;
   PositionVolumeBalance balance={};
   CompensatedSum fees={};
   for(int i=0;i<count;i++)
   {
      ulong deal=HistoryDealGetTicket(i);
      long type=0,kind=0,position=0;
      if(!selected.Add(deal) || !HistoryDealGetInteger(deal,DEAL_TYPE,type))return false;
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)continue;
      double volume=0;
      if(!HistoryDealGetInteger(deal,DEAL_POSITION_ID,position) || (ulong)position!=identifier ||
         !HistoryDealGetInteger(deal,DEAL_ENTRY,kind) ||
         !HistoryDealGetDouble(deal,DEAL_VOLUME,volume) || !balance.Add(type,kind,buy,volume))return false;
      if(kind!=DEAL_ENTRY_IN)continue;
      double commission=0,fee=0;
      if(!HistoryDealGetDouble(deal,DEAL_COMMISSION,commission) ||
         !HistoryDealGetDouble(deal,DEAL_FEE,fee) || !MathIsValidNumber(commission) || !MathIsValidNumber(fee))return false;
      // Credits offset charges in net profit, never in the risk budget.
      if(policy==OPENING_CHARGES_ONLY)
      {fees.Add(MathMax(0,-commission));fees.Add(MathMax(0,-fee));}
      else{fees.Add(commission);fees.Add(fee);}
   }
   if(HistoryDealsTotal()!=count || GetLastError()!=0 || !selected.Distinct() || !balance.Matches(live))return false;
   cost=fees.Value()*(live/balance.entered.Value());
   return MathIsValidNumber(cost);
}
bool OpeningCostForRemainder(const ulong identifier,const bool buy,const double live,double &cost,
                             const OpeningFeePolicy policy=NET_OPENING_FEES,const int maxDeals=INT_MAX)
{
   ResetLastError();
   return identifier && HistorySelectByPosition(identifier) && GetLastError()==0 &&
      OpeningCostFromSelection(identifier,buy,live,cost,policy,maxDeals);
}
#endif
