#ifndef CSM_GUARDIAN_FACTS
#define CSM_GUARDIAN_FACTS
#include "GuardianClient.mqh"
#include "PositionHistory.mqh"
#include "LiveInventory.mqh"
// Account-wide facts. The Manager's chart/magic filters only determine the
// candidate idea, never which existing exposure consumes the account budget.
#define GUARDIAN_MAX_INVENTORY 2048
#define GUARDIAN_MAX_HISTORY 20000
// Include each charge once, before combining the position with other rows.
// The same calculation applies to an existing position and a proposed SL.
struct GuardianRisk
{
   GuardianAmount total,realized,equity;
   bool Set(const double opening,const double current,const double swap=0)
   {
      ZeroMemory(realized);ZeroMemory(equity);
      if(!realized.Add(opening) || !realized.Add(MathMax(0,-swap)) || !equity.Add(current))return false;
      total=realized;total.Raise(equity);
      return true;
   }
   bool Include(const GuardianRisk &other)
   {
      return total.AddAmount(other.total) && realized.AddAmount(other.realized) && equity.AddAmount(other.equity);
   }
};
struct GuardianExposure
{
   ulong ticket,identifier,magic;
   bool position,buy;
   string symbol,idea;
   double volume,entry,stop;
   GuardianRisk risk;
   long setup;
};
bool GuardianTradeType(const ENUM_ORDER_TYPE type)
{
   return type==ORDER_TYPE_BUY || type==ORDER_TYPE_SELL || type==ORDER_TYPE_BUY_LIMIT ||
      type==ORDER_TYPE_SELL_LIMIT || type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_SELL_STOP ||
      type==ORDER_TYPE_BUY_STOP_LIMIT || type==ORDER_TYPE_SELL_STOP_LIMIT;
}
bool GuardianMoneyRisk(const string symbol,const bool buy,const double volume,const double entry,const double stop,double &risk)
{
   risk=0;
   if(symbol=="" || !MathIsValidNumber(volume) || volume<=0 || !MathIsValidNumber(entry) || entry<=0 ||
      !MathIsValidNumber(stop) || stop<=0)return false;
   double result=0;
   if(!OrderCalcProfit(buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL,symbol,volume,entry,stop,result) || !MathIsValidNumber(result))return false;
   risk=MathMax(0,-result);return true;
}
bool GuardianQuote(const string symbol,MqlTick &quote)
{
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) || !SymbolInfoTick(symbol,quote) ||
      !MathIsValidNumber(quote.bid) || !MathIsValidNumber(quote.ask) || quote.bid<=0 || quote.ask<quote.bid)return false;
   datetime server=TimeTradeServer();return server>=quote.time && server-quote.time<=10;
}
bool GuardianEntryRisk(const MqlTradeRequest &request,double &risk)
{
   bool buy=JournalBuyOrder(request.type);
   double entry=request.price;
   if(!GuardianTradeType(request.type) || request.sl<=0 || (buy?request.sl>=entry:request.sl<=entry))return false;
   if(request.action==TRADE_ACTION_DEAL)
   {
      MqlTick quote;if(!GuardianQuote(request.symbol,quote))return false;
      double point=SymbolInfoDouble(request.symbol,SYMBOL_POINT);
      if(point<=0 || (buy?request.sl>=quote.bid:request.sl<=quote.ask))return false;
      // Do not assume the broker honors deviation in market execution; this is
      // a conservative estimate, not a guarantee against gaps/slippage.
      entry=buy?MathMax(entry,quote.ask+request.deviation*point):MathMin(entry,quote.bid-request.deviation*point);
   }
   if(request.type==ORDER_TYPE_BUY_STOP_LIMIT || request.type==ORDER_TYPE_SELL_STOP_LIMIT)
   {
      if(request.stoplimit<=0)return false;
      entry=buy?MathMax(entry,request.stoplimit):MathMin(entry,request.stoplimit);
   }
   return GuardianMoneyRisk(request.symbol,buy,request.volume,entry,request.sl,risk);
}
bool GuardianPositionFees(const ulong identifier,const bool buy,const double volume,GuardianRisk &risk)
{
   GuardianAmount charges={};double unused=0;
   ResetLastError();
   if(!identifier || !HistorySelectByPosition(identifier) || GetLastError()!=0 ||
      !ReadOpeningCosts(identifier,buy,volume,unused,charges,OPENING_CHARGES_ONLY,GUARDIAN_MAX_HISTORY))return false;
   return risk.total.AddAmount(charges);
}
bool GuardianReadPosition(const ulong ticket,GuardianExposure &row)
{
   ResetLastError();
   if(ticket==0 || !PositionSelectByTicket(ticket) || GetLastError()!=0)return false;
   row.ticket=ticket;row.position=true;row.identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   row.magic=(ulong)PositionGetInteger(POSITION_MAGIC);row.symbol=PositionGetString(POSITION_SYMBOL);
   long type=PositionGetInteger(POSITION_TYPE);row.buy=type==POSITION_TYPE_BUY;
   row.volume=PositionGetDouble(POSITION_VOLUME);row.entry=PositionGetDouble(POSITION_PRICE_OPEN);
   row.stop=PositionGetDouble(POSITION_SL);row.setup=PositionGetInteger(POSITION_TIME_MSC);
   double swap=PositionGetDouble(POSITION_SWAP),openingRisk=0,currentRisk=0;
   if(GetLastError()!=0 || (type!=POSITION_TYPE_BUY && type!=POSITION_TYPE_SELL) || !MathIsValidNumber(swap) ||
      !GuardianMoneyRisk(row.symbol,row.buy,row.volume,row.entry,row.stop,openingRisk))return false;
   MqlTick quote;
   if(!GuardianQuote(row.symbol,quote) || (row.buy?row.stop>=quote.bid:row.stop<=quote.ask) ||
      !GuardianMoneyRisk(row.symbol,row.buy,row.volume,row.buy?quote.bid:quote.ask,row.stop,currentRisk) ||
      !row.risk.Set(openingRisk,currentRisk,swap) || !GuardianPositionFees(row.identifier,row.buy,row.volume,row.risk))return false;
   row.idea=JournalPositionIdea(row.identifier);
   return true;
}
bool GuardianReadPending(const ulong ticket,GuardianExposure &row)
{
   ResetLastError();
   if(ticket==0 || !OrderSelect(ticket) || GetLastError()!=0)return false;
   row.ticket=ticket;row.position=false;row.identifier=(ulong)OrderGetInteger(ORDER_POSITION_ID);
   row.magic=(ulong)OrderGetInteger(ORDER_MAGIC);row.symbol=OrderGetString(ORDER_SYMBOL);
   ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);row.buy=JournalBuyOrder(type);
   row.volume=OrderGetDouble(ORDER_VOLUME_CURRENT);row.entry=OrderGetDouble(ORDER_PRICE_OPEN);
   row.stop=OrderGetDouble(ORDER_SL);row.setup=OrderGetInteger(ORDER_TIME_SETUP_MSC);
   double stoplimit=OrderGetDouble(ORDER_PRICE_STOPLIMIT);
   if(GetLastError()!=0 || !GuardianTradeType(type) || type==ORDER_TYPE_BUY || type==ORDER_TYPE_SELL)return false;
   double entry=row.entry;
   if(type==ORDER_TYPE_BUY_STOP_LIMIT || type==ORDER_TYPE_SELL_STOP_LIMIT)
   {
      if(stoplimit<=0)return false;
      entry=row.buy?MathMax(entry,stoplimit):MathMin(entry,stoplimit);
   }
   if(row.buy?row.stop>=entry:row.stop<=entry)return false;
   row.idea=JournalIdeaGet("o",ticket);if(row.idea=="")row.idea=JournalPositionIdea(row.identifier);
   double risk=0;
   return GuardianMoneyRisk(row.symbol,row.buy,row.volume,entry,row.stop,risk) && row.risk.Set(risk,risk);
}
bool GuardianInventory(GuardianExposure &rows[],string &fingerprint)
{
   ArrayResize(rows,0);fingerprint="";
   ResetLastError();
   int positions=PositionsTotal(),orders=OrdersTotal();
   LiveInventory live;
   if(positions<0 || orders<0 || positions>GUARDIAN_MAX_INVENTORY-orders ||
      !live.Start(positions,orders) || ArrayResize(rows,positions+orders)!=positions+orders)return false;
   for(int i=0;i<positions;i++)
   {
      ResetLastError();
      ulong ticket=PositionGetTicket(i);
      if(!ticket || !live.Position(i,ticket,(ulong)PositionGetInteger(POSITION_IDENTIFIER)) ||
         !GuardianReadPosition(ticket,rows[i]) || rows[i].identifier!=live.identifiers[i])return false;
   }
   for(int i=0;i<orders;i++)
   {
      ResetLastError();
      ulong ticket=OrderGetTicket(i);
      if(!live.Order(i,ticket) || !GuardianReadPending(ticket,rows[positions+i]))return false;
   }
   ResetLastError();
   if(!live.Complete(PositionsTotal(),OrdersTotal()))return false;
   for(int i=0;i<positions;i++)
      if(PositionGetTicket(i)!=live.positions[i] ||
         (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=live.identifiers[i])return false;
   for(int i=0;i<orders;i++)if(OrderGetTicket(i)!=live.orders[i])return false;
   if(positions!=PositionsTotal() || orders!=OrdersTotal() || GetLastError()!=0)return false;
   // Stable order is not assumed: a change in ordering conservatively aborts.
   // CryptEncode rejects a zero-byte input. A verified flat account is known.
   string raw=ArraySize(rows)==0?"empty":"";
   for(int i=0;i<ArraySize(rows);i++)
   {
      GuardianExposure r=rows[i];
      raw+=(r.position?"p":"o")+JournalUInt(r.ticket)+":"+JournalUInt(r.identifier)+":"+JournalQuote(r.symbol)+":"+
           JournalUInt(r.magic)+":"+(r.buy?"b":"s")+":"+JournalUInt((ulong)r.setup)+":"+
           JournalDecimal(r.volume)+":"+JournalDecimal(r.entry)+":"+JournalDecimal(r.stop)+":"+JournalQuote(r.idea)+";";
   }
   fingerprint=JournalHash(raw);return fingerprint!="";
}
bool GuardianCandidateIdea(const MqlTradeRequest &request,const GuardianExposure &rows[],const string fresh,const ulong replacement,string &idea)
{
   idea="";bool ambiguous=false;
   if(replacement>0)
   {
      for(int i=0;i<ArraySize(rows);i++)if(!rows[i].position && rows[i].ticket==replacement){idea=rows[i].idea;return idea!="";}
      return false;
   }
   if(request.action==TRADE_ACTION_SLTP)
   {
      for(int i=0;i<ArraySize(rows);i++)if(rows[i].position && rows[i].ticket==request.position){idea=rows[i].idea;return idea!="";}
      return false;
   }
   if(groupMode)
      for(int i=0;i<ArraySize(rows);i++)
      {
         if(rows[i].symbol!=request.symbol || rows[i].magic!=request.magic || rows[i].buy!=JournalBuyOrder(request.type))continue;
         if(rows[i].idea=="")return false;
         JournalConsiderIdea(rows[i].idea,idea,ambiguous);
      }
   if(ambiguous)return false;
   if(idea=="")idea=fresh;
   return idea!="";
}
bool GuardianUtc(const long brokerMillis,ulong &utc)
{
   utc=0;
   if(JournalBrokerOffsetMinutes<-840 || JournalBrokerOffsetMinutes>840 || JournalOffsetFrom>=JournalOffsetTo ||
      brokerMillis<(long)JournalOffsetFrom*1000 || brokerMillis>=(long)JournalOffsetTo*1000)return false;
   long value=brokerMillis/1000-(long)JournalBrokerOffsetMinutes*60;
   if(value<0)return false;utc=(ulong)value;return true;
}
bool GuardianHistoryRange(const ulong start,const ulong end)
{
   long a=(long)start+(long)JournalBrokerOffsetMinutes*60,b=(long)end+(long)JournalBrokerOffsetMinutes*60;
   if(start>=end || end>(ulong)TimeGMT()+10 || JournalBrokerOffsetMinutes<-840 || JournalBrokerOffsetMinutes>840 ||
      a<(long)JournalOffsetFrom || b>(long)JournalOffsetTo || a<=0 || b<=a)return false;
   return HistorySelect((datetime)a,(datetime)b);
}
bool GuardianUnique(string &ids[],const string id)
{
   for(int i=0;i<ArraySize(ids);i++)if(ids[i]==id)return true;
   int n=ArraySize(ids);if(ArrayResize(ids,n+1)!=n+1)return false;ids[n]=id;return true;
}
bool GuardianReviewed(const string rule,const ulong at)
{
   string intervals[];
   if(!GuardianArray(JournalField(rule,"reviewed"),intervals))return false;
   for(int i=0;i<ArraySize(intervals);i++)
   {
      string pair[];ulong a=0,b=0;
      if(!GuardianArray(intervals[i],pair) || ArraySize(pair)!=2 || !JournalParseUInt(JournalPlain(pair[0]),a) ||
         !JournalParseUInt(JournalPlain(pair[1]),b) || a>=b)return false;
      if(a<=at && at<b)return true;
   }
   return false;
}
// Historical running loss/drawdown and entry/SL idea sets. Never count an
// external trade as a guessed group. Unknown grouping only blocks count rules.
struct GuardianHistory
{
   GuardianAmount net,cash,worst,peak,drawdown;
   bool groupsKnown,reviewed,cashMoves;
   string ideas[],stops[];
};
bool GuardianHistoryRead(const ulong start,const ulong end,const string rule,GuardianHistory &h)
{
   ZeroMemory(h);h.groupsKnown=true;h.reviewed=true;
   if(!GuardianHistoryRange(start,end))return false;
   ResetLastError();
   int count=HistoryDealsTotal();
   if(GetLastError()!=0 || count<0 || count>GUARDIAN_MAX_HISTORY)return false;
   BrokerTickets selected;
   long previous=0;
   for(int i=0;i<count;i++)
   {
      ulong ticket=HistoryDealGetTicket(i),utc=0;long stamp=0,type=0,entry=0,reason=0;
      double profit=0,commission=0,fee=0,swap=0;
      if(!selected.Add(ticket) || !HistoryDealGetInteger(ticket,DEAL_TIME_MSC,stamp) || stamp<previous ||
         !GuardianUtc(stamp,utc))return false;
      previous=stamp;
      if(utc<start || utc>=end)continue;
      if(!HistoryDealGetInteger(ticket,DEAL_TYPE,type) || !HistoryDealGetDouble(ticket,DEAL_PROFIT,profit) ||
         !HistoryDealGetDouble(ticket,DEAL_COMMISSION,commission) || !HistoryDealGetDouble(ticket,DEAL_FEE,fee) ||
         !HistoryDealGetDouble(ticket,DEAL_SWAP,swap) || !MathIsValidNumber(profit+commission+fee+swap))return false;
      GuardianAmount change={};
      if(!change.Add(profit) || !change.Add(commission) || !change.Add(fee) || !change.Add(swap))return false;
      if(type==DEAL_TYPE_BALANCE || type==DEAL_TYPE_CREDIT)
      {h.cash.AddAmount(change);h.cashMoves=true;continue;} // external capital is not trading P/L
      h.net.AddAmount(change);
      GuardianAmount loss={};
      loss.Subtract(h.net);h.worst.Raise(loss);h.peak.Raise(h.net);
      loss.AddAmount(h.peak);h.drawdown.Raise(loss);
      if(type==DEAL_TYPE_COMMISSION || type==DEAL_TYPE_COMMISSION_DAILY || type==DEAL_TYPE_COMMISSION_MONTHLY)continue;
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)return false; // unknown classification, not zero
      if(!HistoryDealGetInteger(ticket,DEAL_ENTRY,entry) || !HistoryDealGetInteger(ticket,DEAL_REASON,reason))return false;
      if(entry!=DEAL_ENTRY_IN && entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_OUT_BY)return false;
      long identifier=0,order=0;
      if(!HistoryDealGetInteger(ticket,DEAL_POSITION_ID,identifier) || !HistoryDealGetInteger(ticket,DEAL_ORDER,order))return false;
      string idea=JournalPositionIdea((ulong)identifier);if(idea=="")idea=JournalIdeaGet("o",(ulong)order);if(idea=="")idea=JournalIdeaGet("d",ticket);
      if(entry==DEAL_ENTRY_IN || reason==DEAL_REASON_SL)
      {
         if(idea=="")h.groupsKnown=false;
         else
         {
            if(entry==DEAL_ENTRY_IN && !GuardianUnique(h.ideas,idea))return false;
            if(reason==DEAL_REASON_SL && !GuardianUnique(h.stops,idea))return false;
         }
      }
      if(JournalPlain(JournalField(rule,"code"))=="review")
      {
         if(!GuardianReviewed(rule,utc)){h.reviewed=false;continue;}
         // A reviewed day may still contain a newly arrived deal. Require its
         // exact fact to be ACKed, not merely a matching day on the calendar.
         string data,hash,cache;
         if(!JournalDeal(ticket,data,stamp)){h.reviewed=false;continue;}
         string identity=GuardianIdentity();
         if(identity==""){h.reviewed=false;continue;}
         string origin=JournalHash(identity+"|"+JournalOrigin),device="",state,fields[];
         if(origin==""){h.reviewed=false;continue;}
         string root=JournalSyncFolder(origin);
         if(!JournalReadText(root+"state",state) || StringSplit(state,10,fields)!=8 ||
            fields[0]!=JournalHash(StringSubstr(state,65)) || !JournalUuidValid(fields[1])){h.reviewed=false;continue;}
         device=fields[1];hash=JournalFactHash(data,stamp);
         if(hash=="" || !JournalReadText(root+device+"\\cache\\deal-"+JournalUInt(ticket),cache,128) || cache!=hash)h.reviewed=false;
      }
   }
   ResetLastError();
   return HistoryDealsTotal()==count && GetLastError()==0 && selected.Distinct();
}
// Authorization and observed usage use the same group arithmetic.
struct GuardianGroup
{
   string idea;
   GuardianAmount risk,lots;
   bool Add(const GuardianAmount &exposure,const double volume)
   {
      return risk.AddAmount(exposure) && lots.Add(volume);
   }
};
// Produce the complete facts consumed by the pure evaluator. A missing input
// leaves its known flag false; it is not interpreted as zero.
bool GuardianProject(const GuardianLease &lease,const MqlTradeRequest &request,const GuardianExposure &rows[],
                     const string idea,const ulong replaceOrder,const ulong replacePosition,const GuardianRisk &candidate,
                     GuardianFact &facts[])
{
   string rules[];if(!GuardianArray(lease.rules,rules) || ArrayResize(facts,ArraySize(rules))!=ArraySize(rules))return false;
   GuardianRisk account=candidate;
   GuardianGroup group={};
   if(!group.Add(candidate.total,request.volume))return false;
   bool groupKnown=true;
   for(int i=0;i<ArraySize(rows);i++)
   {
      if((!rows[i].position && rows[i].ticket==replaceOrder) || (rows[i].position && rows[i].ticket==replacePosition))continue;
      if(!account.Include(rows[i].risk))return false;
      if(rows[i].idea==idea && !group.Add(rows[i].risk.total,rows[i].volume))return false;
      if(rows[i].idea=="" && rows[i].symbol==request.symbol && rows[i].magic==request.magic && rows[i].buy==JournalBuyOrder(request.type))groupKnown=false;
   }
   for(int i=0;i<ArraySize(rules);i++)
   {
      ZeroMemory(facts[i]);string rule=rules[i],code=JournalPlain(JournalField(rule,"code"));
      facts[i].id=JournalPlain(JournalField(rule,"id"));
      if(code=="account_risk"){facts[i].projectedKnown=true;facts[i].projected=account.total;}
      if(code=="idea_risk"){facts[i].projectedKnown=groupKnown;facts[i].projected=group.risk;}
      if(code=="lotage"){facts[i].projectedKnown=facts[i].projected.Add(request.volume);}
      if(code=="idea_lots"){facts[i].projectedKnown=groupKnown;facts[i].projected=group.lots;}
      bool history=code=="ideas" || code=="stops" || code=="daily_loss" || code=="total_loss" || code=="review" ||
         JournalPlain(JournalField(rule,"reference"))=="day_balance";
      if(!history)continue;
      ulong start=0,end=(ulong)TimeGMT()+1;
      if(!JournalParseUInt(JournalPlain(JournalField(rule,"start")),start))continue;
      if(code=="review" && !JournalParseUInt(JournalPlain(JournalField(rule,"end")),end))continue;
      GuardianHistory h;
      if(!GuardianHistoryRead(start,end,rule,h))continue;
      double balance=AccountInfoDouble(ACCOUNT_BALANCE),equity=AccountInfoDouble(ACCOUNT_EQUITY);
      if(JournalPlain(JournalField(rule,"reference"))=="day_balance" && facts[i].reference.Add(balance))
      {
         facts[i].reference.Subtract(h.net);
         facts[i].reference.Subtract(h.cash);
         facts[i].referenceKnown=facts[i].reference.Positive();
      }
      if(code=="ideas" || code=="stops")
      {
         if(!h.groupsKnown)continue;
         bool known=true;
         if(code=="ideas")
         {
            // Live pending ideas reserve the current day's capacity, including
            // those placed earlier that may execute today. Executed historical
            // ideas stay consumed; a canceled unexecuted pending is absent.
            for(int j=0;j<ArraySize(rows);j++)if(!rows[j].position)
            {if(rows[j].idea=="")known=false;else if(!GuardianUnique(h.ideas,rows[j].idea))known=false;}
            if(request.action!=TRADE_ACTION_SLTP && !GuardianUnique(h.ideas,idea))known=false;
            facts[i].projectedKnown=known;facts[i].projected.whole=ArraySize(h.ideas);
         }
         else{facts[i].actualKnown=true;facts[i].actual.whole=ArraySize(h.stops);}
      }
      if(code=="review"){facts[i].reviewKnown=true;facts[i].reviewSatisfied=h.reviewed;}
      if(code=="daily_loss" || code=="total_loss")
      {
         // Cash movements cannot manufacture a new peak or reference.
         if(h.cashMoves)continue;
         string basis=JournalPlain(JournalField(rule,"basis"));
         GuardianAmount actual={},projected={};
         if(basis=="realized" || basis=="drawdown")
         {
            actual=h.worst;
            projected=account.realized;
            projected.Subtract(h.net);
            if(basis=="drawdown"){actual=h.drawdown;projected.AddAmount(h.peak);}
         }
         else if(basis=="equity")
         {
            if(!GuardianExact(JournalField(rule,"equity_start"),projected) || !projected.Add(-equity))continue;
            actual.Raise(projected);
            projected.AddAmount(account.equity);
         }
         else continue;
         projected.Raise(actual);
         facts[i].actualKnown=true;facts[i].actual=actual;facts[i].projectedKnown=true;facts[i].projected=projected;
      }
   }
   return true;
}
#endif
