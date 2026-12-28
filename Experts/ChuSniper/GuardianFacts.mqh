#ifndef CSM_GUARDIAN_FACTS
#define CSM_GUARDIAN_FACTS
#include "GuardianClient.mqh"
#include "PositionHistory.mqh"
#include "LiveInventory.mqh"
// Account-wide facts. The Manager's chart/magic filters only determine the
// candidate idea, never which existing exposure consumes the account budget.
#define GUARDIAN_MAX_INVENTORY 2048
#define GUARDIAN_MAX_HISTORY 20000
struct GuardianExposure
{
   ulong ticket,identifier,magic;
   bool position,buy;
   string symbol,idea;
   double volume,entry,stop,risk,realizedRisk,equityRisk;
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
bool GuardianPositionFees(const ulong identifier,const bool buy,const double volume,double &cost)
{
   return OpeningCostForRemainder(identifier,buy,volume,cost,OPENING_CHARGES_ONLY,GUARDIAN_MAX_HISTORY);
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
   double swap=PositionGetDouble(POSITION_SWAP),cost=0,openingRisk=0,currentRisk=0;
   if(GetLastError()!=0 || (type!=POSITION_TYPE_BUY && type!=POSITION_TYPE_SELL) || !MathIsValidNumber(swap) ||
      !GuardianMoneyRisk(row.symbol,row.buy,row.volume,row.entry,row.stop,openingRisk))return false;
   MqlTick quote;
   if(!GuardianQuote(row.symbol,quote) || (row.buy?row.stop>=quote.bid:row.stop<=quote.ask) ||
      !GuardianMoneyRisk(row.symbol,row.buy,row.volume,row.buy?quote.bid:quote.ask,row.stop,currentRisk) ||
      !GuardianPositionFees(row.identifier,row.buy,row.volume,cost))return false;
   row.idea=JournalPositionIdea(row.identifier);
   row.realizedRisk=openingRisk+MathMax(0,-swap);row.equityRisk=currentRisk;
   row.risk=MathMax(row.realizedRisk,row.equityRisk)+cost;
   return MathIsValidNumber(row.risk);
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
   if(!GuardianMoneyRisk(row.symbol,row.buy,row.volume,entry,row.stop,row.risk))return false;
   row.realizedRisk=row.risk;row.equityRisk=row.risk;return true;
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
   double net,cash,worst,peak,drawdown;
   bool groupsKnown,reviewed,cashMoves;
   string ideas[],stops[];
};
bool GuardianHistoryRead(const ulong start,const ulong end,const string rule,GuardianHistory &h)
{
   h.net=0;h.cash=0;h.worst=0;h.peak=0;h.drawdown=0;h.groupsKnown=true;h.reviewed=true;h.cashMoves=false;
   ArrayResize(h.ideas,0);ArrayResize(h.stops,0);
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
      double net=profit+commission+fee+swap;
      if(type==DEAL_TYPE_BALANCE || type==DEAL_TYPE_CREDIT)
      {h.cash+=net;h.cashMoves=true;continue;} // external capital is not trading P/L
      if(type==DEAL_TYPE_COMMISSION || type==DEAL_TYPE_COMMISSION_DAILY || type==DEAL_TYPE_COMMISSION_MONTHLY)
      {h.net+=net;h.worst=MathMax(h.worst,-h.net);h.peak=MathMax(h.peak,h.net);h.drawdown=MathMax(h.drawdown,h.peak-h.net);continue;}
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)return false; // unknown classification, not zero
      if(!HistoryDealGetInteger(ticket,DEAL_ENTRY,entry) || !HistoryDealGetInteger(ticket,DEAL_REASON,reason))return false;
      if(entry!=DEAL_ENTRY_IN && entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_OUT_BY)return false;
      h.net+=net;h.worst=MathMax(h.worst,-h.net);h.peak=MathMax(h.peak,h.net);h.drawdown=MathMax(h.drawdown,h.peak-h.net);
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
         string root="CSJ\\sync-"+origin+"\\";
         if(!JournalReadText(root+"state",state) || StringSplit(state,10,fields)!=8 ||
            fields[0]!=JournalHash(StringSubstr(state,65)) || !JournalUuidValid(fields[1])){h.reviewed=false;continue;}
         device=fields[1];hash=JournalFactHash(data,stamp);
         if(hash=="" || !JournalReadText(root+device+"\\cache\\deal-"+JournalUInt(ticket),cache,128) || cache!=hash)h.reviewed=false;
      }
   }
   ResetLastError();
   return HistoryDealsTotal()==count && GetLastError()==0 && selected.Distinct() &&
      MathIsValidNumber(h.net+h.cash+h.worst+h.drawdown);
}
// Produce the complete facts consumed by the pure evaluator. A missing input
// leaves its known flag false; it is not interpreted as zero.
bool GuardianProject(const GuardianLease &lease,const MqlTradeRequest &request,const GuardianExposure &rows[],
                     const string idea,const ulong replaceOrder,const ulong replacePosition,const double newRisk,
                     const double newRealizedRisk,const double newEquityRisk,GuardianFact &facts[])
{
   string rules[];if(!GuardianArray(lease.rules,rules) || ArrayResize(facts,ArraySize(rules))!=ArraySize(rules))return false;
   double accountRisk=newRisk,realizedRisk=newRealizedRisk,equityRisk=newEquityRisk,ideaRisk=newRisk,ideaLots=request.volume;
   bool groupKnown=true;
   for(int i=0;i<ArraySize(rows);i++)
   {
      if((!rows[i].position && rows[i].ticket==replaceOrder) || (rows[i].position && rows[i].ticket==replacePosition))continue;
      accountRisk+=rows[i].risk;realizedRisk+=rows[i].realizedRisk;equityRisk+=rows[i].equityRisk;
      if(rows[i].idea==idea){ideaRisk+=rows[i].risk;ideaLots+=rows[i].volume;}
      if(rows[i].idea=="" && rows[i].symbol==request.symbol && rows[i].magic==request.magic && rows[i].buy==JournalBuyOrder(request.type))groupKnown=false;
   }
   if(!MathIsValidNumber(accountRisk+realizedRisk+equityRisk+ideaRisk+ideaLots))return false;
   for(int i=0;i<ArraySize(rules);i++)
   {
      ZeroMemory(facts[i]);string rule=rules[i],code=JournalPlain(JournalField(rule,"code"));
      facts[i].id=JournalPlain(JournalField(rule,"id"));
      if(code=="account_risk"){facts[i].projectedKnown=true;facts[i].projected=accountRisk;}
      if(code=="idea_risk"){facts[i].projectedKnown=groupKnown;facts[i].projected=ideaRisk;}
      if(code=="lotage"){facts[i].projectedKnown=true;facts[i].projected=request.volume;}
      if(code=="idea_lots"){facts[i].projectedKnown=groupKnown;facts[i].projected=ideaLots;}
      bool history=code=="ideas" || code=="stops" || code=="daily_loss" || code=="total_loss" || code=="review" ||
         JournalPlain(JournalField(rule,"reference"))=="day_balance";
      if(!history)continue;
      ulong start=0,end=(ulong)TimeGMT()+1;
      if(!JournalParseUInt(JournalPlain(JournalField(rule,"start")),start))continue;
      if(code=="review" && !JournalParseUInt(JournalPlain(JournalField(rule,"end")),end))continue;
      GuardianHistory h;
      if(!GuardianHistoryRead(start,end,rule,h))continue;
      double balance=AccountInfoDouble(ACCOUNT_BALANCE),equity=AccountInfoDouble(ACCOUNT_EQUITY);
      if(JournalPlain(JournalField(rule,"reference"))=="day_balance" && MathIsValidNumber(balance-h.net-h.cash) && balance-h.net-h.cash>0)
      {facts[i].referenceKnown=true;facts[i].reference=balance-h.net-h.cash;}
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
            facts[i].projectedKnown=known;facts[i].projected=ArraySize(h.ideas);
         }
         else{facts[i].actualKnown=true;facts[i].actual=ArraySize(h.stops);}
      }
      if(code=="review"){facts[i].reviewKnown=true;facts[i].reviewSatisfied=h.reviewed;}
      if(code=="daily_loss" || code=="total_loss")
      {
         string basis=JournalPlain(JournalField(rule,"basis"));double actual=0,projected=0;
         if(basis=="realized"){if(h.cashMoves)continue;actual=h.worst;projected=MathMax(actual,MathMax(0,realizedRisk-h.net));}
         else if(basis=="drawdown")
         {
            // A balance drawdown is defined only for the recorded P/L path;
            // cash movements cannot manufacture a new peak or reference.
            if(h.cashMoves)continue;
            actual=h.drawdown;projected=MathMax(actual,h.peak-h.net+realizedRisk);
         }
         else if(basis=="equity")
         {
            double reference=0;
            if(!GuardianDecimal(JournalField(rule,"equity_start"),reference) || !MathIsValidNumber(equity) || h.cashMoves)continue;
            actual=MathMax(0,reference-equity);projected=MathMax(actual,reference-equity+equityRisk);
         }
         else continue;
         if(!MathIsValidNumber(actual+projected))continue;
         facts[i].actualKnown=true;facts[i].actual=actual;facts[i].projectedKnown=true;facts[i].projected=projected;
      }
   }
   return true;
}
#endif
