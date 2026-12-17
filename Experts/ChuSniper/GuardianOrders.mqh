#ifndef CSM_GUARDIAN_ORDERS
#define CSM_GUARDIAN_ORDERS
#include "GuardianAudit.mqh"
// The only local risk-increasing gate. One durable unresolved reservation per
// account is conservative: no second chart can consume its budget until the
// broker evidence is reconciled. The caller retains the file mutex through send.
struct GuardianReservation
{
   string id,idea,device,symbol,state;
   ulong policy,magic,order,position,resultOrder,resultDeal;
   uint retcode;
   int action,type;
   double risk,volume,price,stop,tp;
};
struct GuardianAttempt
{
   int lock;
   bool protectedMode;
   GuardianLease lease;
   GuardianReservation reservation;
};
string GuardianReservationPath(){return GuardianAccountRoot()+"reservation";}
bool GuardianSaveReservation(const GuardianReservation &r)
{
   string record=r.id+"\n"+r.idea+"\n"+r.device+"\n"+JournalQuote(r.symbol)+"\n"+r.state+"\n"+JournalUInt(r.policy)+"\n"+
      JournalUInt(r.magic)+"\n"+JournalUInt(r.order)+"\n"+JournalUInt(r.position)+"\n"+JournalUInt(r.resultOrder)+"\n"+
      JournalUInt(r.resultDeal)+"\n"+JournalUInt(r.retcode)+"\n"+IntegerToString(r.action)+"\n"+IntegerToString(r.type)+"\n"+
      JournalDecimal(r.risk)+"\n"+JournalDecimal(r.volume)+"\n"+JournalDecimal(r.price)+"\n"+JournalDecimal(r.stop)+"\n"+JournalDecimal(r.tp);
   return GuardianWriteRecord(GuardianReservationPath(),record);
}
bool GuardianReadReservation(GuardianReservation &r,bool &exists)
{
   string path=GuardianReservationPath(),record,f[];exists=FileIsExist(path) || FileIsExist(path+".tmp");
   if(!exists)return true;
   ulong ret=0,action=0,type=0;
   if(!GuardianReadRecord(path,record) || StringSplit(record,10,f)!=19 || f[0]=="" || f[1]=="" || !JournalUuidValid(f[2]) ||
      !JournalParseUInt(f[5],r.policy) || r.policy==0 || !JournalParseUInt(f[6],r.magic) || !JournalParseUInt(f[7],r.order) ||
      !JournalParseUInt(f[8],r.position) || !JournalParseUInt(f[9],r.resultOrder) || !JournalParseUInt(f[10],r.resultDeal) ||
      !JournalParseUInt(f[11],ret) || ret>4294967295 || !JournalParseUInt(f[12],action) || action>TRADE_ACTION_CLOSE_BY ||
      !JournalParseUInt(f[13],type) || type>ORDER_TYPE_CLOSE_BY || !GuardianDecimal(f[14],r.risk) || !GuardianDecimal(f[15],r.volume) ||
      !GuardianDecimal(f[16],r.price) || !GuardianDecimal(f[17],r.stop) || !GuardianDecimal(f[18],r.tp))return false;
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
   if(!GuardianSaveReservation(r) || !GuardianReservationEvent(r,state,reason))return false;
   return FileDelete(GuardianReservationPath());
}
bool GuardianDefiniteReject(const uint code)
{
   return code==TRADE_RETCODE_REJECT || code==TRADE_RETCODE_INVALID || code==TRADE_RETCODE_INVALID_VOLUME ||
      code==TRADE_RETCODE_INVALID_PRICE || code==TRADE_RETCODE_INVALID_STOPS || code==TRADE_RETCODE_TRADE_DISABLED ||
      code==TRADE_RETCODE_MARKET_CLOSED || code==TRADE_RETCODE_NO_MONEY || code==TRADE_RETCODE_PRICE_CHANGED ||
      code==TRADE_RETCODE_PRICE_OFF || code==TRADE_RETCODE_INVALID_EXPIRATION || code==TRADE_RETCODE_INVALID_FILL ||
      code==TRADE_RETCODE_LIMIT_ORDERS || code==TRADE_RETCODE_LIMIT_VOLUME || code==TRADE_RETCODE_INVALID_ORDER;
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
// A closed position is proven by its complete entry/exit history, not absence.
bool GuardianPositionObserved(const ulong identifier,const GuardianReservation &r)
{
   if(identifier==0)return false;
   for(int i=0;i<PositionsTotal();i++)
   {
      if(PositionGetTicket(i)==0 || (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=identifier)continue;
      bool buy=JournalBuyOrder((ENUM_ORDER_TYPE)r.type);
      return PositionGetString(POSITION_SYMBOL)==r.symbol && (ulong)PositionGetInteger(POSITION_MAGIC)==r.magic &&
         (PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY)==buy &&
         GuardianStopAtLeastAsProtective(r.symbol,buy,PositionGetDouble(POSITION_SL),r.stop);
   }
   if(!HistorySelectByPosition(identifier) || HistoryDealsTotal()>GUARDIAN_MAX_HISTORY)return false;
   double balance=0,entered=0;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong t=HistoryDealGetTicket(i);long entry=HistoryDealGetInteger(t,DEAL_ENTRY),type=HistoryDealGetInteger(t,DEAL_TYPE);
      if(t==0)return false;
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)continue;
      double volume=HistoryDealGetDouble(t,DEAL_VOLUME);
      if(!MathIsValidNumber(volume) || volume<=0)return false;
      if(entry==DEAL_ENTRY_IN){balance+=volume;entered+=volume;}
      else if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY)balance-=volume;
      else return false;
      if(balance<-1e-8)return false;
   }
   return entered>0 && MathAbs(balance)<=1e-8;
}
// Confirm every fill and remaining order volume before attributing the idea.
// A PLACED response may already have filled by the next timer.
bool GuardianEntryObserved(const GuardianReservation &r)
{
   ulong order=r.resultOrder;
   if(order==0 && r.resultDeal>0 && HistoryDealSelect(r.resultDeal))order=(ulong)HistoryDealGetInteger(r.resultDeal,DEAL_ORDER);
   if(order==0)return false;
   bool active=OrderSelect(order);long state=0,setup=0;double initial=0,remaining=0;
   if(active)
   {
      if(OrderGetString(ORDER_SYMBOL)!=r.symbol || (ulong)OrderGetInteger(ORDER_MAGIC)!=r.magic ||
         !GuardianSameLevel(r.symbol,OrderGetDouble(ORDER_SL),r.stop))return false;
      state=OrderGetInteger(ORDER_STATE);setup=OrderGetInteger(ORDER_TIME_SETUP);
      initial=OrderGetDouble(ORDER_VOLUME_INITIAL);remaining=OrderGetDouble(ORDER_VOLUME_CURRENT);
      if(state!=ORDER_STATE_PLACED && state!=ORDER_STATE_PARTIAL)return false;
   }
   else
   {
      if(!HistoryOrderSelect(order) || HistoryOrderGetString(order,ORDER_SYMBOL)!=r.symbol ||
         (ulong)HistoryOrderGetInteger(order,ORDER_MAGIC)!=r.magic)return false;
      state=HistoryOrderGetInteger(order,ORDER_STATE);setup=HistoryOrderGetInteger(order,ORDER_TIME_SETUP);
      initial=HistoryOrderGetDouble(order,ORDER_VOLUME_INITIAL);remaining=HistoryOrderGetDouble(order,ORDER_VOLUME_CURRENT);
      if(state!=ORDER_STATE_FILLED && state!=ORDER_STATE_CANCELED && state!=ORDER_STATE_EXPIRED && state!=ORDER_STATE_REJECTED)return false;
      if(state==ORDER_STATE_FILLED && MathAbs(remaining)>1e-8)return false;
   }
   if(setup<=0 || !MathIsValidNumber(initial) || !MathIsValidNumber(remaining) || MathAbs(initial-r.volume)>1e-8 || remaining<0 || remaining>initial)return false;
   double expectedFilled=initial-remaining,filled=0;
   datetime end=TimeTradeServer();
   if(end<setup || !HistorySelect((datetime)setup,end) || HistoryDealsTotal()>GUARDIAN_MAX_HISTORY)return false;
   ulong deals[],positions[];bool responseSeen=r.resultDeal==0;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong t=HistoryDealGetTicket(i);if(t==0)return false;
      if((ulong)HistoryDealGetInteger(t,DEAL_ORDER)!=order)continue;
      if(HistoryDealGetInteger(t,DEAL_ENTRY)!=DEAL_ENTRY_IN || (ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=r.magic ||
         HistoryDealGetString(t,DEAL_SYMBOL)!=r.symbol)return false;
      double v=HistoryDealGetDouble(t,DEAL_VOLUME);ulong identifier=(ulong)HistoryDealGetInteger(t,DEAL_POSITION_ID);
      if(!MathIsValidNumber(v) || v<=0 || identifier==0)return false;
      int n=ArraySize(deals);if(ArrayResize(deals,n+1)!=n+1 || ArrayResize(positions,n+1)!=n+1)return false;
      deals[n]=t;positions[n]=identifier;filled+=v;if(t==r.resultDeal)responseSeen=true;
   }
   if(!responseSeen || MathAbs(filled-expectedFilled)>1e-8 || (r.action==TRADE_ACTION_DEAL && filled<=0))return false;
   for(int i=0;i<ArraySize(positions);i++)if(!GuardianPositionObserved(positions[i],r))return false;
   if(!JournalIdeaPut("o",order,r.idea))return false;
   for(int i=0;i<ArraySize(deals);i++)
      if(!JournalIdeaPut("d",deals[i],r.idea) || !JournalIdeaPut("p",positions[i],r.idea))return false;
   return true;
}
bool GuardianRecoverReservation(const string device)
{
   GuardianReservation r;bool exists=false;
   if(!GuardianReadReservation(r,exists))return false;
   if(!exists)return true;
   if(r.device!=device)return false; // never relabel another device's reservation
   if(r.state=="rejected" || r.state=="cancelled" || r.state=="reconciled")return GuardianFinalizeReservation(r,r.state,r.state=="rejected"?"broker":"reconciliation");
   if(r.state=="uncertain")
   {
      // A timeout with broker references can subsequently be proven. Without
      // references, a similar-looking order is not reliable evidence.
      if(r.resultOrder==0 && r.resultDeal==0)return false;
      if(r.action!=TRADE_ACTION_DEAL && r.action!=TRADE_ACTION_PENDING)return false;
   }
   else if(r.state!="accepted" && r.state!="partial")return false;
   bool observed=false;
   if(r.action==TRADE_ACTION_MODIFY)
      observed=OrderSelect(r.order) && OrderGetString(ORDER_SYMBOL)==r.symbol && (ulong)OrderGetInteger(ORDER_MAGIC)==r.magic &&
         GuardianSameLevel(r.symbol,OrderGetDouble(ORDER_PRICE_OPEN),r.price) && GuardianSameLevel(r.symbol,OrderGetDouble(ORDER_SL),r.stop);
   else if(r.action==TRADE_ACTION_SLTP)
      observed=PositionSelectByTicket(r.position) && PositionGetString(POSITION_SYMBOL)==r.symbol && GuardianSameLevel(r.symbol,PositionGetDouble(POSITION_SL),r.stop);
   else observed=GuardianEntryObserved(r);
   if(!observed)return false;
   GuardianExposure rows[];string fingerprint;
   if(!GuardianInventory(rows,fingerprint))return false;
   return GuardianFinalizeReservation(r,"reconciled","reconciliation");
}
void GuardianRelease(GuardianAttempt &a)
{
   if(a.lock!=INVALID_HANDLE){FileClose(a.lock);a.lock=INVALID_HANDLE;}
}
bool GuardianBlock(GuardianAttempt &a,const string reason,const double risk=-1,const double limit=-1,const double observed=-1)
{
   string device=a.lease.device;
   if(device=="")GuardianCurrentDevice(device);
   if(device!="" && !GuardianAppend(device,a.lease.policy,"blocked",reason,"","","",0,risk,limit,observed))
      Print("Guardian: blocked; audit storage unavailable");
   csmPanelStatus="Guardian: "+reason;panelDirty=true;GuardianRelease(a);return false;
}
bool GuardianNewRisk(const MqlTradeRequest &request,double &risk,double &realized,double &equity)
{
   risk=0;realized=0;equity=0;
   if(request.action==TRADE_ACTION_SLTP)
   {
      if(!PositionSelectByTicket(request.position))return false;
      MqlTick quote;bool buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
      double swap=PositionGetDouble(POSITION_SWAP),cost=0;
      if(!GuardianQuote(request.symbol,quote) || (buy?request.sl>=quote.bid:request.sl<=quote.ask) ||
         !GuardianMoneyRisk(request.symbol,buy,request.volume,request.price,request.sl,realized) ||
         !GuardianMoneyRisk(request.symbol,buy,request.volume,buy?quote.bid:quote.ask,request.sl,equity) ||
         !GuardianPositionFees((ulong)PositionGetInteger(POSITION_IDENTIFIER),request.volume,cost) || !MathIsValidNumber(swap))return false;
      realized+=MathMax(0,-swap);risk=MathMax(realized,equity)+cost;return MathIsValidNumber(risk);
   }
   if(!GuardianEntryRisk(request,risk))return false;
   realized=risk;equity=risk;return true;
}
string GuardianRequestKey(const MqlTradeRequest &r)
{
   return JournalHash(IntegerToString((int)r.action)+"|"+r.symbol+"|"+JournalUInt(r.magic)+"|"+IntegerToString((int)r.type)+"|"+
      JournalDecimal(r.volume)+"|"+JournalDecimal(r.price)+"|"+JournalDecimal(r.sl)+"|"+JournalDecimal(r.tp)+"|"+JournalUInt(r.order)+"|"+JournalUInt(r.position));
}
bool GuardianBegin(const MqlTradeRequest &request,GuardianAttempt &a,const ulong replacement=0)
{
   ZeroMemory(a);a.lock=INVALID_HANDLE;
   // Unlinked classic Manager remains independent. Once a durable protected
   // marker exists, disabling Journal in a chart cannot bypass it.
   string root=GuardianAccountRoot();
   if(!JournalEnabled && (root=="" || (!FileIsExist(root+"mode") && !FileIsExist(root+"mode.tmp") && !FileIsExist(root+"reservation") && !FileIsExist(root+"reservation.tmp"))))return true;
   a.lock=GuardianLock();
   if(a.lock==INVALID_HANDLE){csmPanelStatus="Guardian: concurrent";Print("Guardian: blocked concurrent attempt; mutex unavailable");return false;}
   int mode=GuardianLoad(a.lease);
   if(mode==0 && !FileIsExist(GuardianReservationPath()) && !FileIsExist(GuardianReservationPath()+".tmp")){GuardianRelease(a);return true;}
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
   double risk=0,realized=0,equity=0;
   if(!GuardianNewRisk(request,risk,realized,equity))return GuardianBlock(a,"unknown");
   if(!GuardianInventory(rows,first))return GuardianBlock(a,"unknown",risk);
   string id="g-"+JournalHash(a.lease.device+"|"+JournalUInt(a.lease.sequence)+"|"+JournalUInt(now)+"|"+key);
   if(StringLen(id)!=66 || !GuardianCandidateIdea(request,rows,id,replacement,idea))return GuardianBlock(a,"unknown",risk);
   ulong replaceOrder=request.action==TRADE_ACTION_MODIFY?request.order:replacement,replacePosition=request.action==TRADE_ACTION_SLTP?request.position:0;
   GuardianFact facts[];
   if(!GuardianProject(a.lease,request,rows,idea,replaceOrder,replacePosition,risk,realized,equity,facts))return GuardianBlock(a,"unknown",risk);
   double limit=-1,observed=-1;
   string decision=GuardianEvaluateDetailed(a.lease.rules,facts,true,true,request.symbol,limit,observed);
   if(decision!="allowed")return GuardianBlock(a,decision,risk,limit,observed);
   // Fresh broker inventory and quote projection immediately before reserving.
   // A concurrent external broker action is not covered by the local mutex.
   double freshRisk=0,freshRealized=0,freshEquity=0;
   if(!GuardianInventory(checkRows,second) || first!=second || !GuardianNewRisk(request,freshRisk,freshRealized,freshEquity) ||
      !GuardianProject(a.lease,request,checkRows,idea,replaceOrder,replacePosition,freshRisk,freshRealized,freshEquity,facts) ||
      !GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()))return GuardianBlock(a,"unknown",risk);
   decision=GuardianEvaluateDetailed(a.lease.rules,facts,true,true,request.symbol,limit,observed);
   if(decision!="allowed")return GuardianBlock(a,decision,freshRisk,limit,observed);
   if(JournalDecimal(freshRisk)=="null" || JournalDecimal(request.volume)=="null" || JournalDecimal(request.price)=="null" ||
      JournalDecimal(request.sl)=="null" || JournalDecimal(request.tp)=="null")return GuardianBlock(a,"unknown");
   a.reservation.id=id;a.reservation.idea=idea;a.reservation.device=a.lease.device;a.reservation.policy=a.lease.policy;
   a.reservation.symbol=request.symbol;a.reservation.magic=request.magic;a.reservation.order=request.order;a.reservation.position=request.position;
   a.reservation.action=(int)request.action;a.reservation.type=(int)request.type;a.reservation.volume=request.volume;
   a.reservation.price=request.price;a.reservation.stop=request.sl;a.reservation.tp=request.tp;a.reservation.risk=freshRisk;a.reservation.state="reserved";
   if(!GuardianSaveReservation(a.reservation) || !GuardianReservationEvent(a.reservation,"reserved","allowed") ||
      !GuardianAppend(a.lease.device,a.lease.policy,"allowed","allowed",id,"",idea,0,freshRisk) ||
      !GuardianWriteRecord(root+"last-request",key+"\n"+JournalUInt(now)))return GuardianBlock(a,"storage",freshRisk);
   // Do not allow the disk writes to extend the lease or silently send on an
   // expired boundary. This reservation has not been sent, so cancellation is known.
   if(!GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()))
   {GuardianFinalizeReservation(a.reservation,"cancelled","expired");return GuardianBlock(a,"expired",freshRisk);}
   return true;
}
// Final revalidation after the reservation/audit disk writes, immediately before send.
// A larger projection requires a new deliberate attempt; no silent risk increase.
bool GuardianReadyToSend(const MqlTradeRequest &request,GuardianAttempt &a,const ulong replacement=0,const bool afterCancellation=false)
{
   if(!a.protectedMode)return true;
   GuardianExposure rows[];string fingerprint;GuardianFact facts[];double risk=0,realized=0,equity=0;
   bool valid=GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()) &&
      TerminalInfoInteger(TERMINAL_CONNECTED) && GuardianInventory(rows,fingerprint) &&
      GuardianNewRisk(request,risk,realized,equity) && risk<=a.reservation.risk;
   ulong replaceOrder=request.action==TRADE_ACTION_MODIFY?request.order:(afterCancellation?0:replacement),replacePosition=request.action==TRADE_ACTION_SLTP?request.position:0;
   if(valid && afterCancellation && replacement>0 && OrderSelect(replacement))valid=false;
   if(valid && (replaceOrder>0 || replacePosition>0))
   {
      bool found=false;
      for(int i=0;i<ArraySize(rows);i++)if((!rows[i].position && rows[i].ticket==replaceOrder)||(rows[i].position && rows[i].ticket==replacePosition))
      {found=rows[i].symbol==request.symbol && rows[i].magic==request.magic && MathAbs(rows[i].volume-request.volume)<=1e-8 && rows[i].idea==a.reservation.idea;break;}
      valid=found;
   }
   string reason="unknown";double limit=-1,observed=-1;
   if(valid && GuardianProject(a.lease,request,rows,a.reservation.idea,replaceOrder,replacePosition,risk,realized,equity,facts))
      reason=GuardianEvaluateDetailed(a.lease.rules,facts,true,true,request.symbol,limit,observed);
   if(reason=="allowed" && GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()))
   {
      // A lengthy local history read must not extend the existing license gate.
      if(ChuRequireEntryLicense() && GuardianLeaseFresh(a.lease,GetTickCount64(),(ulong)TimeGMT()))return true;
      GuardianFinalizeReservation(a.reservation,"cancelled","configuration");GuardianRelease(a);return false;
   }
   GuardianFinalizeReservation(a.reservation,"cancelled","reconciliation");
   return GuardianBlock(a,reason=="allowed"?"expired":reason,risk,limit,observed);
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
   a.reservation.retcode=result.retcode;a.reservation.resultOrder=result.order;a.reservation.resultDeal=result.deal;
   bool accepted=sent && (result.retcode==TRADE_RETCODE_DONE || result.retcode==TRADE_RETCODE_DONE_PARTIAL || result.retcode==TRADE_RETCODE_PLACED ||
      (a.reservation.action==TRADE_ACTION_MODIFY && result.retcode==TRADE_RETCODE_NO_CHANGES));
   if(accepted)
   {
      a.reservation.state=result.retcode==TRADE_RETCODE_DONE_PARTIAL?"partial":"accepted";
      if(GuardianSaveReservation(a.reservation) && GuardianReservationEvent(a.reservation,a.reservation.state,"allowed"))
         GuardianRecoverReservation(a.lease.device);
   }
   else if(result.order==0 && result.deal==0 && GuardianDefiniteReject(result.retcode))
   {
      GuardianAppend(a.lease.device,a.lease.policy,"broker_rejected","broker",a.reservation.id,"",a.reservation.idea,0,a.reservation.risk);
      GuardianFinalizeReservation(a.reservation,"rejected","broker");
   }
   else
   {
      a.reservation.state="uncertain";GuardianSaveReservation(a.reservation);GuardianReservationEvent(a.reservation,"uncertain","reconciliation");
   }
   GuardianRelease(a);
}
bool GuardianReplacementCancelled(const ulong ticket,const double volume)
{
   return !OrderSelect(ticket) && HistoryOrderSelect(ticket) && HistoryOrderGetInteger(ticket,ORDER_STATE)==ORDER_STATE_CANCELED &&
      MathAbs(HistoryOrderGetDouble(ticket,ORDER_VOLUME_CURRENT)-volume)<=1e-8;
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
string GuardianStatusCaption()
{
   string root=GuardianAccountRoot();
   if(!JournalEnabled && (root=="" || (!FileIsExist(root+"mode") && !FileIsExist(root+"mode.tmp") && !FileIsExist(root+"reservation") && !FileIsExist(root+"reservation.tmp"))))return "";
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return "Guardian: ocupado";
   GuardianLease lease;int mode=GuardianLoad(lease);
   bool reservation=FileIsExist(GuardianReservationPath()) || FileIsExist(GuardianReservationPath()+".tmp");
   FileClose(lock);
   if(mode==0 && !reservation)return "";
   if(reservation)return "Guardian: reserva pendiente";
   if(mode<0)return "Guardian: bloqueado";
   return "Guardian: v"+JournalUInt(lease.policy)+" vigente";
}
#endif
