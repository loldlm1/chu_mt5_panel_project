#ifndef CSM_GUARDIAN_ORDERS
#define CSM_GUARDIAN_ORDERS
#include "GuardianAudit.mqh"
// The only local risk-increasing gate. One durable unresolved reservation per
// account is conservative: no second chart can consume its budget until the
// broker evidence is reconciled. The caller retains the file mutex through send.
struct GuardianReservation
{
   string id,idea,device,symbol,state;
   ulong policy,magic,order,position,resultOrder,resultDeal,brokerStart,positionIdentifier;
   uint retcode;
   int action,type;
   double risk,volume,price,stop,tp,reportedVolume;
   bool missingVolume;
};
struct GuardianAttempt
{
   int lock;
   bool protectedMode,linked;
   GuardianLease lease;
   GuardianReservation reservation;
   // Final checks use the exact reserved amount in this attempt. Persisted
   // records are for reconciliation only and never authorize another send.
   GuardianAmount reservedRisk;
};
string GuardianReservationPath()
{
   string root=GuardianAccountRoot();
   return root==""?"":root+"reservation";
}
// Zero is an absent deal-volume signal. Never round a malformed report
// to zero or to a different lot step and then treat it as broker proof.
string EntryVolumeRecord(const double volume)
{
   string record=JournalDecimal(volume);
   double saved=0;
   return GuardianDecimal(record,saved) && SameBrokerVolume(saved,volume)?record:"invalid";
}
bool GuardianSaveReservation(const GuardianReservation &r)
{
   string record=r.id+"\n"+r.idea+"\n"+r.device+"\n"+JournalQuote(r.symbol)+"\n"+r.state+"\n"+JournalUInt(r.policy)+"\n"+
      JournalUInt(r.magic)+"\n"+JournalUInt(r.order)+"\n"+JournalUInt(r.position)+"\n"+JournalUInt(r.resultOrder)+"\n"+
      JournalUInt(r.resultDeal)+"\n"+JournalUInt(r.retcode)+"\n"+IntegerToString(r.action)+"\n"+IntegerToString(r.type)+"\n"+
      JournalDecimal(r.risk)+"\n"+JournalDecimal(r.volume)+"\n"+JournalDecimal(r.price)+"\n"+JournalDecimal(r.stop)+"\n"+JournalDecimal(r.tp)+"\n"+JournalUInt(r.brokerStart)+"\n"+JournalUInt(r.positionIdentifier);
   record+="\n"+(r.missingVolume?"unknown":EntryVolumeRecord(r.reportedVolume));
   string path=GuardianReservationPath();
   return path!="" && GuardianWriteRecord(path,record);
}
bool GuardianReadReservation(GuardianReservation &r,bool &exists)
{
   string path=GuardianReservationPath(),record,f[];
   exists=false;
   if(path=="")return false;
   exists=FileIsExist(path) || FileIsExist(path+".tmp");
   if(!exists)return true;
   ulong ret=0,action=0,type=0;
   if(!GuardianReadRecord(path,record))return false;
   int count=StringSplit(record,10,f);
   if((count<19 || count>22) || f[0]=="" || f[1]=="" || !JournalUuidValid(f[2]) ||
      !JournalParseUInt(f[5],r.policy) || r.policy==0 || !JournalParseUInt(f[6],r.magic) || !JournalParseUInt(f[7],r.order) ||
      !JournalParseUInt(f[8],r.position) || !JournalParseUInt(f[9],r.resultOrder) || !JournalParseUInt(f[10],r.resultDeal) ||
      !JournalParseUInt(f[11],ret) || ret>4294967295 || !JournalParseUInt(f[12],action) || action>TRADE_ACTION_CLOSE_BY ||
      !JournalParseUInt(f[13],type) || type>ORDER_TYPE_CLOSE_BY || !GuardianDecimal(f[14],r.risk) || !GuardianDecimal(f[15],r.volume) ||
      !GuardianDecimal(f[16],r.price) || !GuardianDecimal(f[17],r.stop) || !GuardianDecimal(f[18],r.tp))return false;
   r.brokerStart=0;r.positionIdentifier=0;r.reportedVolume=0;r.missingVolume=count<22;
   if(count>=20 && !JournalParseUInt(f[19],r.brokerStart))return false;
   if(count>=21 && !JournalParseUInt(f[20],r.positionIdentifier))return false;
   if(count==22)
   {
      if(f[21]=="unknown")r.missingVolume=true;
      else if(f[21]=="invalid")r.reportedVolume=-1;
      else if(!GuardianDecimal(f[21],r.reportedVolume) || f[21]!=JournalDecimal(r.reportedVolume))return false;
   }
   r.id=f[0];r.idea=f[1];r.device=f[2];r.symbol=JournalPlain(f[3]);r.state=f[4];r.retcode=(uint)ret;r.action=(int)action;r.type=(int)type;
   return r.symbol!="" && r.volume>0 && r.stop>0;
}
bool GuardianReservationEvent(const GuardianReservation &r,const string state,const string reason)
{return GuardianAppend(r.device,r.policy,"reservation",reason,r.id,state,r.idea,r.resultOrder>0?r.resultOrder:r.order,r.risk);}
bool GuardianFinalizeReservation(GuardianReservation &r,const string state,const string reason)
{
   r.state=state;
   // Persist terminal evidence before deleting the reservation. A crash can
   // repeat the evidence, but cannot restore consumed risk or lose uncertainty.
   if(!GuardianSaveReservation(r) || !GuardianReservationEvent(r,state,reason))
   {GuardianDeferAudit("storage",r.device,r.policy);return false;}
   string path=GuardianReservationPath();
   return path!="" && FileDelete(path);
}
bool GuardianDefiniteReject(const MqlTradeResult &result)
{
   if(result.order!=0 || result.deal!=0 || result.volume!=0)return false;
   uint code=result.retcode;
   return code==TRADE_RETCODE_REJECT || code==TRADE_RETCODE_INVALID || code==TRADE_RETCODE_INVALID_VOLUME ||
      code==TRADE_RETCODE_INVALID_PRICE || code==TRADE_RETCODE_INVALID_STOPS || code==TRADE_RETCODE_TRADE_DISABLED ||
      code==TRADE_RETCODE_MARKET_CLOSED || code==TRADE_RETCODE_NO_MONEY || code==TRADE_RETCODE_PRICE_CHANGED ||
      code==TRADE_RETCODE_PRICE_OFF || code==TRADE_RETCODE_INVALID_EXPIRATION || code==TRADE_RETCODE_INVALID_FILL ||
      code==TRADE_RETCODE_LIMIT_ORDERS || code==TRADE_RETCODE_LIMIT_VOLUME || code==TRADE_RETCODE_INVALID_ORDER;
}
bool EntryAccepted(const uint code)
{
   return code==TRADE_RETCODE_DONE || code==TRADE_RETCODE_DONE_PARTIAL || code==TRADE_RETCODE_PLACED;
}
bool EntryReportsPartial(const MqlTradeResult &result,const double requested)
{
   return result.retcode==TRADE_RETCODE_DONE_PARTIAL ||
      (result.volume>0 && result.volume<requested && !SameBrokerVolume(result.volume,requested));
}
// Only an individual entry deal can substantiate a reported deal volume.
// A later complete order can include that deal and additional split fills.
bool EntryDealMatches(const double volume,const double reported,const double requested,const bool partial)
{
   if(!MathIsValidNumber(volume) || volume<=0 || (reported!=0 && !SameBrokerVolume(volume,reported)))return false;
   if(SameBrokerVolume(volume,requested))return !partial;
   return volume<requested;
}
bool GuardianSameLevel(const string symbol,const double a,const double b)
{
   double step=SymbolInfoDouble(symbol,SYMBOL_TRADE_TICK_SIZE);
   return MathIsValidNumber(a) && MathIsValidNumber(b) && step>0 && MathAbs(a-b)<step/2;
}
bool GuardianStopAtLeastAsProtective(const string symbol,const bool buy,const double observed,const double expected)
{
   if(!MathIsValidNumber(observed) || observed<=0 || expected<=0)return false;
   return GuardianSameLevel(symbol,observed,expected) || (buy?observed>expected:observed<expected);
}
// Compensate for lost low bits when summing many small broker fills. Do not
// widen the final volume comparison to hide a missing step.
void AddBrokerVolume(const double value,double &total,double &correction)
{
   double adjusted=value-correction;
   double next=total+adjusted;
   correction=(next-total)-adjusted;
   total=next;
}
// A broker can omit the order's position reference. When present it
// must agree with the position identified by the entry deal.
bool BrokerPositionLink(const ulong linked,const ulong identifier)
{
   return identifier!=0 && (linked==0 || linked==identifier);
}
// Read the selected ticket without conflating a matching order with
// evidence of its fills. Both immediate receipts and recovery recheck
// this snapshot after inspecting the position and deal history.
struct BrokerEntryOrder
{
   ulong linked;
   long state,setup,setupMillis;
   double initial,remaining;
};
bool SelectedEntryMatches(const string symbol,const ulong magic,const int type)
{
   ResetLastError();
   return OrderGetString(ORDER_SYMBOL)==symbol && (ulong)OrderGetInteger(ORDER_MAGIC)==magic &&
      OrderGetInteger(ORDER_TYPE)==type && GetLastError()==0;
}
bool ReadEntryOrder(const ulong order,const bool active,const string symbol,const ulong magic,
                    const int type,BrokerEntryOrder &out)
{
   // BUY, zero magic, no position link and a fully consumed volume can
   // all be zero. Publish the snapshot only after every read succeeded.
   BrokerEntryOrder row;
   ResetLastError();
   if(active)
   {
      if(!SelectedEntryMatches(symbol,magic,type))return false;
      row.linked=(ulong)OrderGetInteger(ORDER_POSITION_ID);
      row.state=OrderGetInteger(ORDER_STATE);row.setup=OrderGetInteger(ORDER_TIME_SETUP);
      row.setupMillis=OrderGetInteger(ORDER_TIME_SETUP_MSC);
      row.initial=OrderGetDouble(ORDER_VOLUME_INITIAL);row.remaining=OrderGetDouble(ORDER_VOLUME_CURRENT);
   }
   else
   {
      if(HistoryOrderGetString(order,ORDER_SYMBOL)!=symbol || (ulong)HistoryOrderGetInteger(order,ORDER_MAGIC)!=magic ||
         HistoryOrderGetInteger(order,ORDER_TYPE)!=type)return false;
      row.linked=(ulong)HistoryOrderGetInteger(order,ORDER_POSITION_ID);
      row.state=HistoryOrderGetInteger(order,ORDER_STATE);row.setup=HistoryOrderGetInteger(order,ORDER_TIME_SETUP);
      row.setupMillis=HistoryOrderGetInteger(order,ORDER_TIME_SETUP_MSC);
      row.initial=HistoryOrderGetDouble(order,ORDER_VOLUME_INITIAL);row.remaining=HistoryOrderGetDouble(order,ORDER_VOLUME_CURRENT);
   }
   if(GetLastError()!=0 || row.setup<=0 || row.setupMillis/1000!=row.setup)return false;
   out=row;
   return true;
}
bool SameEntryOrder(const BrokerEntryOrder &a,const BrokerEntryOrder &b)
{
   return a.linked==b.linked && a.state==b.state && a.setup==b.setup && a.setupMillis==b.setupMillis &&
      SameBrokerVolume(a.initial,b.initial) && SameBrokerVolume(a.remaining,b.remaining);
}
// A failed integer getter can look like BUY or IN because both are
// zero-valued. Never infer a trade direction from the default value.
bool BrokerEntrySide(const ulong deal,const bool buy)
{
   long type=0,kind=0;
   return HistoryDealGetInteger(deal,DEAL_TYPE,type) && type==(buy?DEAL_TYPE_BUY:DEAL_TYPE_SELL) &&
          HistoryDealGetInteger(deal,DEAL_ENTRY,kind) && kind==DEAL_ENTRY_IN;
}
struct EntryFill
{
   ulong ticket,order,identifier;
   long timeMillis;
   double volume;
};
// The order and position views can change independently. Index the expected
// entries once, then consume each ticket exactly once across all positions.
// Equal-time deals need not be returned in the same order.
struct BrokerEntries
{
   // One ticket cannot belong to two positions, even as an exit.
   BrokerTickets observed;
   EntryFill fills[];
   ulong tickets[];
   int slots[];
   string symbol;
   ulong magic;
   bool Index(const string expectedSymbol,const ulong expectedMagic)
   {
      symbol=expectedSymbol;magic=expectedMagic;
      int n=ArraySize(fills);
      if(!n)return true;
      if(ArrayResize(tickets,n)!=n || ArrayResize(slots,n)!=n)return false;
      for(int i=0;i<n;i++){tickets[i]=fills[i].ticket;slots[i]=-1;}
      if(!ArraySort(tickets))return false;
      for(int i=0;i<n;i++)
      {
         int key=ArrayBsearch(tickets,fills[i].ticket);
         if(key<0 || tickets[key]!=fills[i].ticket || slots[key]>=0)return false;
         slots[key]=i;
      }
      return true;
   }
   bool Match(const ulong ticket,const ulong identifier,const long timeMillis,const double volume)
   {
      if(!ArraySize(tickets))return false;
      int key=ArrayBsearch(tickets,ticket);
      if(key<0 || tickets[key]!=ticket || slots[key]<0)return false;
      int i=slots[key];
      slots[key]=-1;
      return fills[i].identifier==identifier && fills[i].timeMillis==timeMillis &&
         SameBrokerVolume(fills[i].volume,volume) && HistoryDealGetString(ticket,DEAL_SYMBOL)==symbol &&
         (ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)==magic && GetLastError()==0;
   }
   bool Complete()
   {
      for(int i=0;i<ArraySize(slots);i++)if(slots[i]>=0)return false;
      return observed.Distinct();
   }
};
// A smaller live volume can reflect a genuine reduction. Verify the
// difference from this position's exits before accepting it or a closure.
bool BrokerPositionBalance(const ulong order,const ulong identifier,const double expected,const double live,
                           const bool buy,BrokerEntries &entries)
{
   ResetLastError();
   if(!identifier || !HistorySelectByPosition(identifier) || GetLastError()!=0)return false;
   int count=HistoryDealsTotal();
   if(GetLastError()!=0 || count<=0 || count>GUARDIAN_MAX_HISTORY)return false;
   PositionVolumeBalance balance={};
   double peak=0;long previous=0;
   for(int i=0;i<count;i++)
   {
      ulong deal=HistoryDealGetTicket(i);
      long type=0,kind=0;
      if(!entries.observed.Add(deal) || !HistoryDealGetInteger(deal,DEAL_TYPE,type))return false;
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)continue;
      long at=HistoryDealGetInteger(deal,DEAL_TIME_MSC);
      if(at<=0 || at<previous || HistoryDealGetString(deal,DEAL_SYMBOL)!=entries.symbol)return false;
      previous=at;
      double volume=HistoryDealGetDouble(deal,DEAL_VOLUME);
      if(!HistoryDealGetInteger(deal,DEAL_ENTRY,kind) ||
         (ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID)!=identifier ||
         !balance.Add(type,kind,buy,volume))return false;
      peak=MathMax(peak,balance.entered.Value()-balance.exited.Value());
      if(order!=0 && kind==DEAL_ENTRY_IN &&
         ((ulong)HistoryDealGetInteger(deal,DEAL_ORDER)!=order ||
          !entries.Match(deal,identifier,at,volume)))return false;
   }
   return HistoryDealsTotal()==count && GetLastError()==0 && balance.Matches(live) &&
      // For a stop change the saved amount may follow an earlier reduction.
      // Even a balanced history must be able to explain that open amount.
      (order==0?(peak>=expected || SameBrokerVolume(peak,expected)):
                  SameBrokerVolume(balance.entered.Value(),expected));
}
bool BrokerPositionVolume(const ulong order,const ulong identifier,const double entered,const double live,
                          const bool buy,BrokerEntries &entries)
{
   // An apparently exact live size can still contradict a visible exit.
   return MathIsValidNumber(live) && live>0 && BrokerPositionBalance(order,identifier,entered,live,buy,entries);
}
// A matched row is evidence for its own levels. Accept its identity or
// absence only after verifying the whole membership again after history I/O.
bool ConfirmBrokerPositions(LiveInventory &live)
{
   ResetLastError();
   int count=PositionsTotal();
   if(!live.Complete(count,0))return false;
   for(int i=0;i<count;i++)
      if(PositionGetTicket(i)!=live.positions[i] ||
         (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=live.identifiers[i])return false;
   return PositionsTotal()==count && GetLastError()==0;
}
bool GuardianPositionObserved(const ulong identifier,const GuardianReservation &r,
                              BrokerEntries &entries,const ulong order=0,const double entered=0)
{
   if(identifier==0)return false;
   bool buy=JournalBuyOrder((ENUM_ORDER_TYPE)r.type);
   ResetLastError();
   int count=PositionsTotal(),match=-1;
   LiveInventory live;
   if(!live.Start(count,0))return false;
   double volume=0;
   for(int i=0;i<count;i++)
   {
      ulong ticket=PositionGetTicket(i);
      if(!ticket || !live.Position(i,ticket,(ulong)PositionGetInteger(POSITION_IDENTIFIER)))return false;
      if(live.identifiers[i]!=identifier)continue;
      match=i;
      volume=PositionGetDouble(POSITION_VOLUME);
      if(GetLastError()!=0 || !MathIsValidNumber(volume) || volume<=0)return false;
   }
   if(match<0)return BrokerPositionBalance(order,identifier,order==0?r.volume:entered,0,buy,entries) &&
      ConfirmBrokerPositions(live);
   if(order!=0 && !BrokerPositionVolume(order,identifier,entered,volume,buy,entries))return false;
   if(!ConfirmBrokerPositions(live) || PositionGetTicket(match)!=live.positions[match] ||
      (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=identifier ||
      PositionGetString(POSITION_SYMBOL)!=r.symbol || (ulong)PositionGetInteger(POSITION_MAGIC)!=r.magic ||
      PositionGetInteger(POSITION_TYPE)!=(buy?POSITION_TYPE_BUY:POSITION_TYPE_SELL) ||
      !SameBrokerVolume(PositionGetDouble(POSITION_VOLUME),volume))return false;
   double sl=PositionGetDouble(POSITION_SL);
   if(GetLastError()!=0)return false;
   // For a retreat the old, stronger SL is not evidence that the
   // requested change ever took effect. Entries may tighten meanwhile.
   return r.action==TRADE_ACTION_SLTP?GuardianSameLevel(r.symbol,sl,r.stop):
      GuardianStopAtLeastAsProtective(r.symbol,buy,sl,r.stop);
}
struct GuardianEntryPosition
{
   ulong identifier;
   double entered,correction;
};
// Confirm every fill and remaining order volume before attributing the idea.
// A PLACED response may already have filled by the next timer.
bool GuardianEntryObserved(const GuardianReservation &r,const bool inferred=false)
{
   ulong order=r.resultOrder;
   if(order==0 && r.resultDeal>0)
   {
      long parent=0;
      if(!HistoryDealSelect(r.resultDeal) || !HistoryDealGetInteger(r.resultDeal,DEAL_ORDER,parent))return false;
      order=(ulong)parent;
   }
   if(order==0)return false;
   bool active=OrderSelect(order);
   BrokerEntryOrder row;
   if((!active && !HistoryOrderSelect(order)) || !ReadEntryOrder(order,active,r.symbol,r.magic,r.type,row))return false;
   ulong linked=row.linked;
   long state=row.state,setup=row.setup;
   double initial=row.initial,remaining=row.remaining;
   if(active)
   {
      if(state!=ORDER_STATE_PLACED && state!=ORDER_STATE_PARTIAL)return false;
   }
   else
   {
      if(state!=ORDER_STATE_FILLED && state!=ORDER_STATE_CANCELED && state!=ORDER_STATE_EXPIRED && state!=ORDER_STATE_REJECTED)return false;
      if(state==ORDER_STATE_FILLED && remaining!=0)return false;
   }
   if(setup<=0 || !MathIsValidNumber(initial) || !MathIsValidNumber(remaining) || remaining<0 || remaining>initial)return false;
   // An edit reserves the remaining volume of a possibly older, partly filled ticket.
   if(r.action==TRADE_ACTION_MODIFY)
   {
      if(initial<r.volume || remaining>r.volume)return false;
   }
   else if(!SameBrokerVolume(initial,r.volume))return false;
   // A response ID identifies a ticket, not when it was created. Only a
   // modification can legitimately target a ticket older than the attempt.
   if(r.action!=TRADE_ACTION_MODIFY && (r.brokerStart==0 || (ulong)setup<r.brokerStart))return false;
   double filled=0,correction=0;
   datetime end=TimeTradeServer();
   if(end<setup || !HistorySelect((datetime)setup,end))return false;
   ResetLastError();
   int count=HistoryDealsTotal();
   if(GetLastError()!=0 || count<0 || count>GUARDIAN_MAX_HISTORY)return false;
   BrokerTickets window;
   BrokerEntries entries;GuardianEntryPosition positions[];
   // A positive reported volume describes a deal, never just a placement.
   // Match the exact response deal when known. Other fills may arrive later.
   bool partial=r.state=="partial" || r.retcode==TRADE_RETCODE_DONE_PARTIAL;
   // With a lost reply or legacy record an active unfilled order cannot
   // rule out a delayed deal. A terminal cancellation can establish that
   // nothing executed, unless a known fill claim still needs proof.
   bool responseSeen=(!r.missingVolume || !active) && !partial && r.resultDeal==0 && r.reportedVolume==0;
   bool reachedRemainder=r.action!=TRADE_ACTION_MODIFY || SameBrokerVolume(r.volume,initial);
   for(int i=0;i<count;i++)
   {
      ulong t=HistoryDealGetTicket(i);
      long parent=0;
      if(!window.Add(t) || !HistoryDealGetInteger(t,DEAL_ORDER,parent) || GetLastError()!=0)return false;
      if((ulong)parent!=order)continue;
      // HistorySelect bounds use whole seconds. A fill in that first
      // second still has to follow the actual order setup.
      long timeMillis=0;
      if(!HistoryDealGetInteger(t,DEAL_TIME_MSC,timeMillis) || timeMillis<row.setupMillis ||
         !BrokerEntrySide(t,JournalBuyOrder((ENUM_ORDER_TYPE)r.type)) ||
         (ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=r.magic || HistoryDealGetString(t,DEAL_SYMBOL)!=r.symbol)return false;
      double v=HistoryDealGetDouble(t,DEAL_VOLUME);ulong identifier=(ulong)HistoryDealGetInteger(t,DEAL_POSITION_ID);
      if(GetLastError()!=0 || !MathIsValidNumber(v) || v<=0 || !BrokerPositionLink(linked,identifier))return false;
      int n=ArraySize(entries.fills);if(ArrayResize(entries.fills,n+1)!=n+1)return false;
      // A modify reserves the remaining volume. Fills that already
      // account for the difference cannot corroborate a new reply.
      if(reachedRemainder && (!r.resultDeal || t==r.resultDeal) && EntryDealMatches(v,r.reportedVolume,r.volume,partial))
         responseSeen=true;
      entries.fills[n].ticket=t;entries.fills[n].order=order;entries.fills[n].identifier=identifier;
      entries.fills[n].timeMillis=timeMillis;entries.fills[n].volume=v;
      AddBrokerVolume(v,filled,correction);
      if(!reachedRemainder && SameBrokerVolume(filled+r.volume,initial))reachedRemainder=true;
      // Split fills can share one position. Verify each total once
      // before mapping the order or its deals.
      int slot=ArraySize(positions)-1;
      while(slot>=0 && positions[slot].identifier!=identifier)slot--;
      if(slot<0)
      {
         slot=ArraySize(positions);
         if(slot>=GUARDIAN_MAX_INVENTORY || ArrayResize(positions,slot+1)!=slot+1)return false;
         positions[slot].identifier=identifier;positions[slot].entered=0;positions[slot].correction=0;
      }
      AddBrokerVolume(v,positions[slot].entered,positions[slot].correction);
   }
   if(HistoryDealsTotal()!=count || GetLastError()!=0 || !window.Distinct())return false;
   // A nonzero link implies a fill even on a seemingly untouched ticket.
   // Without its entry deal there is no position or closure to reconcile.
   if(linked!=0 && ArraySize(entries.fills)==0)return false;
   if(!reachedRemainder || !responseSeen || !SameBrokerVolume(filled+remaining,initial))return false;
   if(r.action==TRADE_ACTION_DEAL && filled<=0 && state!=ORDER_STATE_REJECTED && state!=ORDER_STATE_CANCELED && state!=ORDER_STATE_EXPIRED)return false;
   // Order state and response can synchronize separately. Neither can
   // substitute for a proved fill and a consistent remaining volume.
   if(state==ORDER_STATE_REJECTED && filled>0)return false;
   if(active && (remaining<=0 || (state==ORDER_STATE_PARTIAL)!=(filled>0)))return false;
   if(!entries.Index(r.symbol,r.magic))return false;
   for(int i=0;i<ArraySize(positions);i++)
      if(!GuardianPositionObserved(positions[i].identifier,r,entries,order,positions[i].entered))return false;
   if(!entries.Complete())return false;
   if(inferred)
   {
      GuardianReservation current=r;
      if(!GuardianFindTaggedOrder(current) || current.resultOrder!=order)return false;
   }
   BrokerEntryOrder latest;
   if(!(active?OrderSelect(order):HistoryOrderSelect(order)) ||
      !ReadEntryOrder(order,active,r.symbol,r.magic,r.type,latest) || !SameEntryOrder(row,latest))return false;
   if(active)
   {
      ResetLastError();
      double sl=OrderGetDouble(ORDER_SL),price=r.action==TRADE_ACTION_MODIFY?OrderGetDouble(ORDER_PRICE_OPEN):0;
      if(GetLastError()!=0 || !GuardianStopAtLeastAsProtective(r.symbol,JournalBuyOrder((ENUM_ORDER_TYPE)r.type),sl,r.stop))return false;
      if(r.action==TRADE_ACTION_MODIFY && !GuardianSameLevel(r.symbol,price,r.price))return false;
   }
   if(!JournalIdeaPut("o",order,r.idea))return false;
   for(int i=0;i<ArraySize(entries.fills);i++)
      if(!JournalIdeaPut("d",entries.fills[i].ticket,r.idea))return false;
   for(int i=0;i<ArraySize(positions);i++)
      if(!JournalIdeaPut("p",positions[i].identifier,r.idea))return false;
   return true;
}
// A protected entry carries a unique reservation tag. A broker may strip it;
// absence, truncation or multiple matches never proves rejection.
string GuardianReservationTag(const GuardianReservation &r)
{return StringLen(r.id)==66?"CSG-"+StringSubstr(r.id,2,26):"";}
void GuardianTagRequest(MqlTradeRequest &request,const GuardianAttempt &a)
{
   if(a.protectedMode && (request.action==TRADE_ACTION_DEAL || request.action==TRADE_ACTION_PENDING))
      request.comment=GuardianReservationTag(a.reservation);
}
bool GuardianFindTaggedOrder(GuardianReservation &r)
{
   string tag=GuardianReservationTag(r);ulong candidate=0;
   if(tag=="" || r.brokerStart==0 || !TerminalInfoInteger(TERMINAL_CONNECTED))return false;
   datetime end=TimeTradeServer();if(end<(datetime)r.brokerStart)return false;
   ResetLastError();
   int count=OrdersTotal();if(GetLastError()!=0 || count<0 || count>GUARDIAN_MAX_INVENTORY)return false;
   // One order can move from live to history during the two scans.
   // Within either selection a repeated ticket makes the set uncertain.
   BrokerTickets activeOrders,priorOrders;
   for(int i=0;i<count;i++)
   {
      ulong t=OrderGetTicket(i);if(!activeOrders.Add(t))return false;
      string comment=OrderGetString(ORDER_COMMENT);if(GetLastError()!=0)return false;
      if(comment!=tag)continue;
      if(OrderGetString(ORDER_SYMBOL)!=r.symbol || (ulong)OrderGetInteger(ORDER_MAGIC)!=r.magic ||
         OrderGetInteger(ORDER_TYPE)!=r.type || !SameBrokerVolume(OrderGetDouble(ORDER_VOLUME_INITIAL),r.volume) ||
         (ulong)OrderGetInteger(ORDER_TIME_SETUP)<r.brokerStart || GetLastError()!=0 || (candidate!=0 && candidate!=t))return false;
      candidate=t;
   }
   if(OrdersTotal()!=count || GetLastError()!=0 || !activeOrders.Distinct() || !HistorySelect((datetime)r.brokerStart,end))return false;
   ResetLastError();
   int past=HistoryOrdersTotal();
   if(GetLastError()!=0 || past<0 || past>GUARDIAN_MAX_HISTORY)return false;
   for(int i=0;i<past;i++)
   {
      ulong t=HistoryOrderGetTicket(i);if(!priorOrders.Add(t))return false;
      string comment=HistoryOrderGetString(t,ORDER_COMMENT);if(GetLastError()!=0)return false;
      if(comment!=tag)continue;
      if(HistoryOrderGetString(t,ORDER_SYMBOL)!=r.symbol || (ulong)HistoryOrderGetInteger(t,ORDER_MAGIC)!=r.magic ||
         HistoryOrderGetInteger(t,ORDER_TYPE)!=r.type || !SameBrokerVolume(HistoryOrderGetDouble(t,ORDER_VOLUME_INITIAL),r.volume) ||
         (ulong)HistoryOrderGetInteger(t,ORDER_TIME_SETUP)<r.brokerStart || GetLastError()!=0 || (candidate!=0 && candidate!=t))return false;
      candidate=t;
   }
   if(HistoryOrdersTotal()!=past || GetLastError()!=0 || !priorOrders.Distinct())return false;
   if(candidate==0)return false;
   // This is an inferred candidate, never a response ID. If proof is
   // incomplete the next pass must check tag uniqueness again.
   r.resultOrder=candidate;return true;
}
bool GuardianRecoverReservation(const string device)
{
   GuardianReservation r;bool exists=false;
   if(!GuardianReadReservation(r,exists))return false;
   if(!exists)return true;
   if(r.device!=device)return false; // never relabel another device's reservation
   if(r.state=="rejected" || r.state=="cancelled" || r.state=="reconciled")return GuardianFinalizeReservation(r,r.state,r.state=="rejected"?"broker":"reconciliation");
   if(r.state=="prepared" && r.brokerStart>0)return GuardianFinalizeReservation(r,"cancelled","reconciliation");
   if(!(r.state=="uncertain" || r.state=="accepted" || r.state=="partial"))return false;
   // Even a positive acknowledgment can lack both identifiers. Never
   // substitute a tagged candidate for an actual response identifier.
   // Older versions also saved inferred order IDs in uncertain records.
   // Without a deal, require fresh unique proof of that same ticket.
   bool inferred=(r.action==TRADE_ACTION_DEAL || r.action==TRADE_ACTION_PENDING) &&
      (r.resultOrder==0 || r.state=="uncertain") && r.resultDeal==0;
   ulong savedOrder=r.resultOrder;
   if(inferred && (!GuardianFindTaggedOrder(r) || (savedOrder && savedOrder!=r.resultOrder)))return false;
   bool observed=false;
   if(r.action==TRADE_ACTION_MODIFY)
   {
      if(r.resultOrder!=0 && r.resultOrder!=r.order)return false;
      GuardianReservation original=r;original.resultOrder=r.order;
      observed=GuardianEntryObserved(original);
   }
   else if(r.action==TRADE_ACTION_SLTP)
   {
      if(r.reportedVolume!=0 || r.resultDeal!=0 || r.retcode==TRADE_RETCODE_DONE_PARTIAL)return false;
      BrokerEntries none;none.symbol=r.symbol;
      if(r.positionIdentifier>0)observed=GuardianPositionObserved(r.positionIdentifier,r,none) && none.Complete();
      else if(PositionSelectByTicket(r.position))
      {
         ResetLastError();
         double sl=PositionGetDouble(POSITION_SL);
         observed=PositionGetString(POSITION_SYMBOL)==r.symbol && (ulong)PositionGetInteger(POSITION_MAGIC)==r.magic &&
            (PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY)==JournalBuyOrder((ENUM_ORDER_TYPE)r.type) &&
            GetLastError()==0 && GuardianSameLevel(r.symbol,sl,r.stop);
      }
   }
   else observed=GuardianEntryObserved(r,inferred);
   if(!observed)return false;
   GuardianExposure rows[];string fingerprint;
   if(!GuardianInventory(rows,fingerprint))return false;
   return GuardianFinalizeReservation(r,"reconciled","reconciliation");
}
void GuardianRelease(GuardianAttempt &a)
{
   if(a.lock!=INVALID_HANDLE){FileClose(a.lock);a.lock=INVALID_HANDLE;}
}
bool GuardianBlock(GuardianAttempt &a,const string reason,const double risk=-1,const string limit="null",const string observed="null")
{
   string device=a.lease.device;
   // A refusal can precede lease loading, leaving a zeroed device member.
   if(StringLen(device)==0)GuardianCurrentDevice(device);
   if(StringLen(device)>0 && !GuardianAppend(device,a.lease.policy,"blocked",reason,"","","",0,risk,limit,observed))
      GuardianDeferAudit(reason,device,a.lease.policy,"blocked",risk,limit,observed);
   csmPanelStatus="Guardian: "+reason;panelDirty=true;GuardianRelease(a);return false;
}
bool GuardianNewRisk(const MqlTradeRequest &request,GuardianRisk &candidate)
{
   double realized=0,equity=0;
   if(request.action==TRADE_ACTION_SLTP)
   {
      ResetLastError();
      if(!PositionSelectByTicket(request.position) || GetLastError()!=0)return false;
      // This projection replaces the inventory row, including its charges.
      // Verify the live basis and swap before any helper resets the read error.
      ResetLastError();
      bool buy=request.type==ORDER_TYPE_BUY;
      ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      double swap=PositionGetDouble(POSITION_SWAP);
      if(!identifier || PositionGetString(POSITION_SYMBOL)!=request.symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC)!=request.magic ||
         PositionGetInteger(POSITION_TYPE)!=(buy?POSITION_TYPE_BUY:POSITION_TYPE_SELL) ||
         !SameBrokerVolume(PositionGetDouble(POSITION_VOLUME),request.volume) ||
         PositionGetDouble(POSITION_PRICE_OPEN)!=request.price || GetLastError()!=0 ||
         !MathIsValidNumber(swap))return false;
      MqlTick quote;
      if(!GuardianQuote(request.symbol,quote) || (buy?request.sl>=quote.bid:request.sl<=quote.ask) ||
         !GuardianMoneyRisk(request.symbol,buy,request.volume,request.price,request.sl,realized) ||
         !GuardianMoneyRisk(request.symbol,buy,request.volume,buy?quote.bid:quote.ask,request.sl,equity))return false;
      return candidate.Set(realized,equity,swap) && GuardianPositionFees(identifier,buy,request.volume,candidate);
   }
   return GuardianEntryRisk(request,realized) && candidate.Set(realized,realized);
}
string GuardianRequestKey(const MqlTradeRequest &r)
{
   return JournalHash(IntegerToString((int)r.action)+"|"+r.symbol+"|"+JournalUInt(r.magic)+"|"+IntegerToString((int)r.type)+"|"+
      JournalDecimal(r.volume)+"|"+JournalDecimal(r.price)+"|"+JournalDecimal(r.sl)+"|"+JournalDecimal(r.tp)+"|"+JournalUInt(r.order)+"|"+JournalUInt(r.position));
}
// Only broker quote seconds provide an entry lower bound. The server
// estimate checks freshness but can be ahead of an actual execution.
bool GuardianEntryClock(datetime &quote)
{
   quote=TimeCurrent();
   datetime estimate=TimeTradeServer();
   return quote>0 && estimate>=quote && estimate-quote<=10;
}
bool GuardianBegin(const MqlTradeRequest &request,GuardianAttempt &a,const ulong replacement=0)
{
   ZeroMemory(a);a.lock=INVALID_HANDLE;
   // Unlinked classic Manager remains independent. Once a durable protected
   // marker exists, disabling Journal in a chart cannot bypass it.
   string root=GuardianAccountRoot();
   if(root==""){csmPanelStatus="Guardian: bloqueado";panelDirty=true;return false;}
   if(GuardianUnlinked(root))return true;
   a.linked=true;
   a.lock=GuardianLock();
   if(a.lock==INVALID_HANDLE){csmPanelStatus="Guardian: concurrent";string device;GuardianCurrentDevice(device);GuardianDeferAudit("concurrent",device,0,"blocked");return false;}
   int mode=GuardianLoad(a.lease);
   if(mode==0 && !FileIsExist(root+"reservation") && !FileIsExist(root+"reservation.tmp")){GuardianRelease(a);return true;}
   a.protectedMode=true;
   if(mode<0)return GuardianBlock(a,"configuration");
   if(mode==0)return GuardianBlock(a,"reconciliation");
   if(!GuardianRecoverReservation(a.lease.device))return GuardianBlock(a,"reconciliation");
   if(!TerminalInfoInteger(TERMINAL_CONNECTED))return GuardianBlock(a,"unknown");
   if(request.sl<=0)return GuardianBlock(a,"stop");
   string key=GuardianRequestKey(request),last,parts[];ulong old=0,now=GetTickCount64();
   if(key=="")return GuardianBlock(a,"unknown");
   if(GuardianReadRecord(root+"last-request",last) && StringSplit(last,10,parts)==2 && parts[0]==key &&
      JournalParseUInt(parts[1],old) && now>=old && now-old<750)return GuardianBlock(a,"concurrent");
   GuardianExposure rows[],checkRows[];string first,second,idea;
   GuardianRisk candidate={};
   if(!GuardianNewRisk(request,candidate))return GuardianBlock(a,"unknown");
   double risk=candidate.total.Value();
   if(!GuardianInventory(rows,first))return GuardianBlock(a,"unknown",risk);
   string id="g-"+JournalHash(a.lease.device+"|"+JournalUInt(a.lease.sequence)+"|"+JournalUInt(now)+"|"+key);
   if(StringLen(id)!=66 || !GuardianCandidateIdea(request,rows,id,replacement,idea))return GuardianBlock(a,"unknown",risk);
   ulong replaceOrder=request.action==TRADE_ACTION_MODIFY?request.order:replacement,replacePosition=request.action==TRADE_ACTION_SLTP?request.position:0;
   GuardianFact facts[];
   if(!GuardianProject(a.lease,request,rows,idea,replaceOrder,replacePosition,candidate,facts))return GuardianBlock(a,"unknown",risk);
   string limit="null",observed="null";
   string decision=GuardianEvaluateDetailed(a.lease.rules,facts,true,true,request.symbol,limit,observed);
   if(decision!="allowed")return GuardianBlock(a,decision,risk,limit,observed);
   // Fresh broker inventory and quote projection immediately before reserving.
   // A concurrent external broker action is not covered by the local mutex.
   GuardianRisk fresh={};
   if(!GuardianInventory(checkRows,second) || first!=second || !GuardianNewRisk(request,fresh) ||
      !GuardianProject(a.lease,request,checkRows,idea,replaceOrder,replacePosition,fresh,facts) ||
      !GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()))return GuardianBlock(a,"unknown",risk);
   double freshRisk=fresh.total.Value();
   decision=GuardianEvaluateDetailed(a.lease.rules,facts,true,true,request.symbol,limit,observed);
   if(decision!="allowed")return GuardianBlock(a,decision,freshRisk,limit,observed);
   if(JournalDecimal(freshRisk)=="null" || JournalDecimal(request.volume)=="null" || JournalDecimal(request.price)=="null" ||
      JournalDecimal(request.sl)=="null" || JournalDecimal(request.tp)=="null")return GuardianBlock(a,"unknown");
   a.reservedRisk=fresh.total;
   a.reservation.id=id;a.reservation.idea=idea;a.reservation.device=a.lease.device;a.reservation.policy=a.lease.policy;
   a.reservation.symbol=request.symbol;a.reservation.magic=request.magic;a.reservation.order=request.order;a.reservation.position=request.position;
   a.reservation.action=(int)request.action;a.reservation.type=(int)request.type;a.reservation.volume=request.volume;
   a.reservation.price=request.price;a.reservation.stop=request.sl;a.reservation.tp=request.tp;a.reservation.risk=freshRisk;a.reservation.state="prepared";
   bool entry=request.action==TRADE_ACTION_DEAL || request.action==TRADE_ACTION_PENDING;
   datetime start=0;
   if(entry)
   {
      if(!GuardianEntryClock(start))return GuardianBlock(a,"unknown");
   }
   else
   {
      start=TimeTradeServer();
      if(start<=0)return GuardianBlock(a,"unknown");
   }
   a.reservation.brokerStart=(ulong)start;
   if(request.action==TRADE_ACTION_SLTP)
   {
      ResetLastError();
      if(!PositionSelectByTicket(request.position) || GetLastError()!=0)return GuardianBlock(a,"unknown");
      a.reservation.positionIdentifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(GetLastError()!=0 || a.reservation.positionIdentifier==0)return GuardianBlock(a,"unknown");
   }
   if(!GuardianSaveReservation(a.reservation) || !GuardianReservationEvent(a.reservation,"reserved","allowed") ||
      !GuardianAppend(a.lease.device,a.lease.policy,"allowed","allowed",id,"",idea,0,freshRisk) ||
      !GuardianWriteRecord(root+"last-request",key+"\n"+JournalUInt(now)))return GuardianBlock(a,"storage",freshRisk);
   // Do not allow the disk writes to extend the lease or silently send on an
   // expired boundary. This reservation has not been sent, so cancellation is known.
   if(!GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()))
   {GuardianFinalizeReservation(a.reservation,"cancelled","expired");return GuardianBlock(a,"expired",freshRisk);}
   return true;
}
// A crash before this durable transition is provably pre-send (new format).
// A crash afterwards is uncertain until broker evidence reconciles the result.
bool GuardianMarkSending(GuardianAttempt &a)
{
   a.reservation.state="uncertain";a.reservation.missingVolume=true;
   Print("Guardian: broker reconciliation reference ",GuardianReservationTag(a.reservation));
   if(GuardianSaveReservation(a.reservation) && GuardianReservationEvent(a.reservation,"uncertain","reconciliation"))return true;
   csmPanelStatus="Guardian: storage";panelDirty=true;return false;
}
bool GuardianAccessCurrent(const bool protectedMode,const bool linked=true)
{
   string root=GuardianAccountRoot();
   if(!GuardianSenderBlocked(root) && !GuardianDenied(root))
   {
      if(!linked && GuardianUnlinked(root))return true;
      string mode;
      if(root!="" && GuardianReadRecord(root+"mode",mode) && mode==(protectedMode?"protected":"classic"))
      {
         if(protectedMode || !JournalEnabled)return true;
         GuardianLease confirmed;
         if(GuardianLoad(confirmed)==0)return true;
      }
   }
   csmPanelStatus="Guardian: bloqueado";return false;
}
// Read the denial marker before the final clock checks. A rollover between
// independent reads must not authorize one check using an older second.
bool GuardianSubmissionCurrent(const GuardianLease &lease,string &failure)
{
   bool access=GuardianAccessCurrent(true);
   if(access && !JournalPolicyCurrent(lease.device,lease.sequence))
   {access=false;csmPanelStatus="Guardian: bloqueado";}
   long now=(long)TimeGMT();
   if(!ChuRequireEntryLicenseAt(now) || !access){failure="configuration";return false;}
   if(GuardianLeaseFresh(lease,GetTickCount64(),(ulong)now))return true;
   failure="expired";csmPanelStatus="Guardian: expired";panelDirty=true;return false;
}
bool GuardianSubmissionCurrent(const GuardianLease &lease)
{
   string failure;
   return GuardianSubmissionCurrent(lease,failure);
}
// Preparation, cancellation and writing intent can span broker seconds.
// Persist the last sample used by both the receipt and crash recovery.
// If that write crosses another boundary, leave this attempt unsent.
bool GuardianConfirmEntryClock(GuardianAttempt &a,string &reason)
{
   datetime quote=0;
   if(GuardianEntryClock(quote) && (ulong)quote>=a.reservation.brokerStart)
   {
      if((ulong)quote==a.reservation.brokerStart)return true;
      a.reservation.brokerStart=(ulong)quote;
      if(!GuardianSaveReservation(a.reservation))
      {reason="storage";csmPanelStatus="Guardian: storage";panelDirty=true;return false;}
      if(!GuardianSubmissionCurrent(a.lease,reason))return false;
      datetime verified=0;
      if(GuardianEntryClock(verified) && verified==quote)return true;
   }
   reason="unknown";csmPanelStatus="Guardian: unknown";panelDirty=true;
   return false;
}
// Final revalidation after the reservation/audit disk writes, immediately before send.
// A larger projection requires a new deliberate attempt; no silent risk increase.
bool GuardianReadyToSend(const MqlTradeRequest &request,GuardianAttempt &a,const ulong replacement=0,const bool afterCancellation=false)
{
   if(!a.protectedMode)
   {
      bool access=GuardianAccessCurrent(false,a.linked);
      return ChuRequireEntryLicense() && access;
   }
   // Do not project a prepared request against another account's inventory.
   // Leave the original record for recovery under the original identity.
   if(GuardianAccountRoot()=="")
   {csmPanelStatus="Guardian: bloqueado";panelDirty=true;GuardianRelease(a);return false;}
   GuardianExposure rows[];string fingerprint;GuardianFact facts[];GuardianRisk candidate={};
   bool valid=GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()) &&
      TerminalInfoInteger(TERMINAL_CONNECTED) && GuardianInventory(rows,fingerprint) &&
      GuardianNewRisk(request,candidate) && candidate.total.Compare(a.reservedRisk)<=0;
   ulong replaceOrder=request.action==TRADE_ACTION_MODIFY?request.order:(afterCancellation?0:replacement),replacePosition=request.action==TRADE_ACTION_SLTP?request.position:0;
   if(valid && replacement==0 && (request.action==TRADE_ACTION_DEAL || request.action==TRADE_ACTION_PENDING))
   {
      string current;
      valid=GuardianCandidateIdea(request,rows,a.reservation.id,0,current) && current==a.reservation.idea;
   }
   if(valid && afterCancellation && replacement>0 && OrderSelect(replacement))valid=false;
   if(valid && (replaceOrder>0 || replacePosition>0))
   {
      bool found=false;
      for(int i=0;i<ArraySize(rows);i++)if((!rows[i].position && rows[i].ticket==replaceOrder)||(rows[i].position && rows[i].ticket==replacePosition))
      {found=rows[i].symbol==request.symbol && rows[i].magic==request.magic &&
          rows[i].buy==JournalBuyOrder(request.type) && SameBrokerVolume(rows[i].volume,request.volume) &&
          (!rows[i].position || rows[i].identifier==a.reservation.positionIdentifier) && rows[i].idea==a.reservation.idea;break;}
      valid=found;
   }
   string reason="unknown",limit="null",observed="null";
   if(valid && GuardianProject(a.lease,request,rows,a.reservation.idea,replaceOrder,replacePosition,candidate,facts))
      reason=GuardianEvaluateDetailed(a.lease.rules,facts,true,true,request.symbol,limit,observed);
   if(reason=="allowed" && GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()))
   {
      // Recheck after history reads and again after persisting send intent.
      // Before deleting the original pending order there is no send intent yet.
      bool beforeDelete=replacement>0 && !afterCancellation && request.action!=TRADE_ACTION_MODIFY;
      if(GuardianSubmissionCurrent(a.lease,reason))
      {
         if(beforeDelete)return true;
         if(!GuardianMarkSending(a))reason="storage";
         else if(GuardianSubmissionCurrent(a.lease,reason))
         {
            if(request.action!=TRADE_ACTION_PENDING && request.action!=TRADE_ACTION_DEAL)return true;
            if(GuardianConfirmEntryClock(a,reason))return true;
         }
      }
      GuardianFinalizeReservation(a.reservation,"cancelled",reason);GuardianRelease(a);return false;
   }
   GuardianFinalizeReservation(a.reservation,"cancelled","reconciliation");
   return GuardianBlock(a,reason=="allowed"?"expired":reason,candidate.total.Value(),limit,observed);
}
bool GuardianPendingReduces(const string symbol,const bool buy,const double volume,const double oldEntry,const double oldSL,
                            const double newEntry,const double newSL)
{
   double oldRisk=0,newRisk=0;
   if(newSL<=0 || (buy?newSL>=newEntry:newSL<=newEntry) || !GuardianMoneyRisk(symbol,buy,volume,newEntry,newSL,newRisk))return false;
   if(oldSL==0)return true;
   return oldSL>0 && GuardianMoneyRisk(symbol,buy,volume,oldEntry,oldSL,oldRisk) && newRisk<=oldRisk;
}
void GuardianFinish(GuardianAttempt &a,const bool sent,const MqlTradeResult &result)
{
   if(!a.protectedMode){GuardianRelease(a);return;}
   a.reservation.reportedVolume=result.volume;
   a.reservation.retcode=result.retcode;a.reservation.resultOrder=result.order;a.reservation.resultDeal=result.deal;
   bool accepted=sent && (EntryAccepted(result.retcode) ||
      (a.reservation.action==TRADE_ACTION_MODIFY && result.retcode==TRADE_RETCODE_NO_CHANGES));
   a.reservation.missingVolume=!accepted && result.volume==0;
   if(accepted)
   {
      a.reservation.state=EntryReportsPartial(result,a.reservation.volume)?"partial":"accepted";
      if(GuardianSaveReservation(a.reservation) && GuardianReservationEvent(a.reservation,a.reservation.state,"allowed"))
         GuardianRecoverReservation(a.lease.device);
      else GuardianDeferAudit("storage",a.lease.device,a.lease.policy);
   }
   else if(GuardianDefiniteReject(result))
   {
      GuardianAppend(a.lease.device,a.lease.policy,"broker_rejected","broker",a.reservation.id,"",a.reservation.idea,0,a.reservation.risk);
      GuardianFinalizeReservation(a.reservation,"rejected","broker");
   }
   else
   {
      a.reservation.state="uncertain";
      if(!GuardianSaveReservation(a.reservation) || !GuardianReservationEvent(a.reservation,"uncertain","reconciliation"))
         GuardianDeferAudit("storage",a.lease.device,a.lease.policy);
   }
   GuardianRelease(a);
}
bool GuardianReplacementCancelled(const ulong ticket,const double volume)
{
   return !OrderSelect(ticket) && HistoryOrderSelect(ticket) && HistoryOrderGetInteger(ticket,ORDER_STATE)==ORDER_STATE_CANCELED &&
      SameBrokerVolume(HistoryOrderGetDouble(ticket,ORDER_VOLUME_CURRENT),volume);
}
void GuardianCancelUnsent(GuardianAttempt &a)
{
   if(a.protectedMode)GuardianFinalizeReservation(a.reservation,"cancelled","reconciliation");
   GuardianRelease(a);
}
// Reduction is always available regardless of configuration, storage or lease.
bool GuardianStopReduces(const int direction,const double oldStop,const double newStop)
{return MathIsValidNumber(newStop) && newStop>0 && (oldStop==0 || direction*(newStop-oldStop)>=0);}
ulong guardianRecoverAt=0;
void GuardianRecoverOnTimer(const ulong now)
{
   if(journalLock==INVALID_HANDLE || now<guardianRecoverAt || journalDevice=="" || !TerminalInfoInteger(TERMINAL_CONNECTED))return;
   guardianRecoverAt=now+2000;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return;
   GuardianRecoverReservation(journalDevice);FileClose(lock);
}
// Periodic, account-wide observations are distinct from projected entry facts.
// A pending/uncertain reservation makes aggregate consumption unknown rather
// than counting the same exposure twice. No trading or HTTP is performed here.
string GuardianMetric(const string id,const string code,const string unit,const string value,const string limit)
{
   return "{\"id\":"+JournalQuote(id)+",\"code\":"+JournalQuote(code)+",\"unit\":"+JournalQuote(unit)+
      ",\"observed\":"+value+",\"limit\":"+limit+"}";
}
ulong guardianConsumptionAt=0;
void GuardianPublishConsumption(const ulong now)
{
   if(journalLock==INVALID_HANDLE || now<guardianConsumptionAt || !TerminalInfoInteger(TERMINAL_CONNECTED))return;
   guardianConsumptionAt=now+60000;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return;
   GuardianLease lease;
   if(GuardianLoad(lease)!=1 || lease.device!=journalDevice){FileClose(lock);return;}
   // Observations carry whole UTC seconds, grants retain subsecond precision.
   // Sample again after the issue second instead of publishing a pre-grant time.
   if((ulong)TimeGMT()<=lease.issuedServer)
   {
      guardianConsumptionAt=now+1000;
      FileClose(lock);
      return;
   }
   // Compare membership first, then project and report from the same
   // latest read. Charges, swaps and quotes can change without a new ticket.
   GuardianExposure first[];string fingerprint;
   GuardianExposure rows[];string confirm;GuardianFact facts[];string rules[];
   MqlTradeRequest probe={};probe.action=TRADE_ACTION_SLTP;
   GuardianRisk unchanged={};
   string path=GuardianReservationPath();
   bool reliable=path!="" && !FileIsExist(path) && !FileIsExist(path+".tmp") &&
      GuardianInventory(first,fingerprint) && GuardianArray(lease.rules,rules) &&
      GuardianInventory(rows,confirm) && fingerprint==confirm &&
      GuardianProject(lease,probe,rows,"",0,0,unchanged,facts);
   GuardianAmount exposure={},largestRisk={},largestLots={};
   GuardianGroup groups[];
   bool groupsKnown=reliable;
   for(int i=0;reliable && i<ArraySize(rows);i++)
   {
      if(!exposure.AddAmount(rows[i].risk.total)){reliable=false;break;}
      if(rows[i].idea==""){groupsKnown=false;continue;}
      int j=0;
      while(j<ArraySize(groups) && groups[j].idea!=rows[i].idea)j++;
      if(j==ArraySize(groups))
      {
         if(ArrayResize(groups,j+1,32)!=j+1){reliable=false;break;}
         ZeroMemory(groups[j]);groups[j].idea=rows[i].idea;
      }
      if(!groups[j].Add(rows[i].risk.total,rows[i].volume)){reliable=false;break;}
      largestRisk.Raise(groups[j].risk);largestLots.Raise(groups[j].lots);
   }
   string total=reliable?exposure.Wire():"null";
   bool unknown=total=="null";
   string metrics="["+GuardianMetric("account-exposure","account_risk","account_currency",total,"null");
   if(reliable && ArraySize(rules)<=127)
   {
      for(int i=0;i<ArraySize(rules);i++)
      {
         string rule=rules[i],code=JournalPlain(JournalField(rule,"code")),id=facts[i].id;
         bool counts=code=="ideas" || code=="stops",lots=code=="idea_lots";
         if(code!="idea_risk" && code!="account_risk" && code!="daily_loss" && code!="total_loss" && !counts && !lots)continue;
         GuardianAmount value={},limit={};
         bool known=true;
         if(code=="account_risk")value=exposure;
         else if(code=="idea_risk" && groupsKnown)value=largestRisk;
         else if(lots && groupsKnown)value=largestLots;
         else if(code=="ideas" && facts[i].projectedKnown)value=facts[i].projected;
         else if(facts[i].actualKnown)value=facts[i].actual;
         else known=false;
         string measured=known?value.Wire():"null";
         string cap=GuardianLimit(rule,facts[i],limit)?limit.Wire():"null";
         if(measured=="null" || cap=="null")unknown=true;
         metrics+=","+GuardianMetric(id,code,counts?"count":lots?"lots":"account_currency",measured,cap);
         // Report observed aggregate excess, not an attribution to a specific external trade.
         if(measured!="null" && cap!="null" && value.Compare(limit)>0)
            if(!GuardianAppend(lease.device,lease.policy,"violation",code,"","","",0,-1,cap,measured))
            {GuardianDeferAudit("storage",lease.device,lease.policy);FileClose(lock);return;}
      }
   }
   else unknown=true;
   metrics+="]";
   if(GuardianLeaseFresh(lease,GetTickCount64(),(ulong)TimeGMT()) &&
      !GuardianAppend(lease.device,lease.policy,"observation",unknown?"unknown":"allowed","","","",0,-1,"null","null",lease.sequence,metrics))
      GuardianDeferAudit("storage",lease.device,lease.policy);
   FileClose(lock);
}
string GuardianStatusCaption()
{
   string root=GuardianAccountRoot();
   if(root=="")return "Guardian: bloqueado";
   if(GuardianUnlinked(root))return "";
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return "Guardian: ocupado";
   GuardianLease lease;int mode=GuardianLoad(lease);
   bool reservation=FileIsExist(root+"reservation") || FileIsExist(root+"reservation.tmp");
   GuardianReservation r;bool exists=false;string reference="";
   if(reservation && GuardianReadReservation(r,exists) && exists)reference=GuardianReservationTag(r);
   FileClose(lock);
   if(mode==0 && !reservation)return "";
   if(reservation)return "Guardian: reserva pendiente"+(reference==""?"":" "+reference);
   if(mode<0)return "Guardian: bloqueado";
   return "Guardian: v"+JournalUInt(lease.policy)+" vigente";
}
#endif
