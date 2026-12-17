#ifndef CSM_GUARDIAN_AUDIT
#define CSM_GUARDIAN_AUDIT
#include "GuardianFacts.mqh"
// Account/device-scoped immutable outbox, independent of MT5 v1 fact packets.
// All writes occur under GuardianLock; network work occurs only in the timer.
#define GUARDIAN_OUTBOX_LIMIT 4096
ulong guardianNextAudit=0;
string GuardianDeviceRoot(const string device)
{return JournalUuidValid(device)?GuardianAccountRoot()+device+"\\":"";}
bool GuardianAuditFiles(const string root,string &names[])
{
   ArrayResize(names,0);string name;
   long tmp=FileFindFirst(root+"event-*.json.tmp",name);
   if(tmp!=INVALID_HANDLE){FileFindClose(tmp);return false;}
   long f=FileFindFirst(root+"event-*.json",name);
   if(f==INVALID_HANDLE)return true;
   bool ok=true;
   do
   {
      ulong seq=0;int n=ArraySize(names);
      if(n>=GUARDIAN_OUTBOX_LIMIT || StringLen(name)!=31 || !JournalParseUInt(StringSubstr(name,6,20),seq) ||
         seq==0 || name!=StringFormat("event-%020I64u.json",seq) || ArrayResize(names,n+1)!=n+1){ok=false;break;}
      names[n]=name;
   }while(FileFindNext(f,name));FileFindClose(f);
   return ok;
}
bool GuardianAppend(const string device,const ulong policy,const string kind,const string reason,
                    const string reservation="",const string state="",const string idea="",const ulong ticket=0,const double risk=-1,
                    const double limit=-1,const double observed=-1)
{
   string root=GuardianDeviceRoot(device),names[],value;
   if(root=="" || FileIsExist(root+"audit-error") || !GuardianAuditFiles(root,names) || ArraySize(names)>=GUARDIAN_OUTBOX_LIMIT)return false;
   ulong sequence=0;string path=root+"event-sequence";
   if(FileIsExist(path) || FileIsExist(path+".tmp"))
      if(!GuardianReadRecord(path,value) || !JournalParseUInt(value,sequence))return false;
   if(sequence>=(ulong)LONG_MAX)return false;
   sequence++;
   if(!GuardianWriteRecord(path,JournalUInt(sequence)))return false;
   string eventId="guardian-"+JournalUInt(sequence),at=JournalIso((long)TimeGMT()*1000);
   if(at=="null" || (risk>=0 && JournalDecimal(risk)=="null"))return false;
   string event="{\"event_id\":"+JournalQuote(eventId)+",\"sequence\":"+JournalUInt(sequence)+",\"occurred_at\":"+at+
      ",\"policy_version\":"+(policy>0?JournalUInt(policy):"null")+",\"kind\":"+JournalQuote(kind)+",\"reason\":"+JournalQuote(reason)+
      ",\"reservation_id\":"+(reservation==""?"null":JournalQuote(reservation))+",\"reservation_state\":"+(state==""?"null":JournalQuote(state))+
      ",\"idea_id\":"+(idea==""?"null":JournalQuote(idea))+",\"ticket\":"+JournalTicket(ticket)+",\"risk\":"+(risk<0?"null":JournalDecimal(risk))+
      ",\"limit\":"+(limit<0?"null":JournalDecimal(limit))+",\"observed\":"+(observed<0?"null":JournalDecimal(observed))+"}";
   string body="{\"protocol\":1,\"events\":["+event+"]}";
   return GuardianWriteRecord(root+StringFormat("event-%020I64u.json",sequence),JournalQuote(eventId)+"\n"+body);
}
// Observational only: activity outside the Manager is never liquidated. Do not
// identify an unrelated EA as manual trading merely because its idea is absent.
// Each live object/reason has a durable per-device marker; bounded work per timer.
ulong guardianObserveAt=0;
bool GuardianObservationStorageFailure(const GuardianLease &lease)
{
   GuardianWriteRecord(GuardianDeviceRoot(lease.device)+"audit-error","external-observation-storage");
   GuardianInvalidate();return false;
}
bool GuardianObserveOnce(const GuardianLease &lease,const string key,const string kind,const string reason,
                         const ulong ticket,int &budget)
{
   string root=GuardianDeviceRoot(lease.device),marker=root+"seen-"+JournalHash(key);
   if(root=="" || StringLen(marker)<65)return GuardianObservationStorageFailure(lease);
   if(FileIsExist(marker) || FileIsExist(marker+".tmp"))
   {
      string old;
      if(!GuardianReadRecord(marker,old) || old!=key)return GuardianObservationStorageFailure(lease);
      return true;
   }
   if(budget<=0)return true;
   if(!GuardianAppend(lease.device,lease.policy,kind,reason,"","","",ticket) || !GuardianWriteRecord(marker,key))return GuardianObservationStorageFailure(lease);
   budget--;return true;
}
// A manual entry/exit can open and close between inventory observations. Scan
// broker history in bounded overlapping intervals; never advance the durable
// cursor until the whole interval's evidence is stored. The first observation
// begins at the recent lease horizon, not an invented complete past history.
bool GuardianObserveHistory(const GuardianLease &lease,int &budget)
{
   if(budget<=0)return true;
   string path=GuardianDeviceRoot(lease.device)+"external-cursor",record;
   ulong now=(ulong)TimeTradeServer(),cursor=0;
   if(now<=900)return false;
   if(FileIsExist(path) || FileIsExist(path+".tmp"))
   {if(!GuardianReadRecord(path,record) || !JournalParseUInt(record,cursor))return GuardianObservationStorageFailure(lease);}
   else cursor=now-900;
   if(cursor==0 || cursor>now)return false;
   ulong end=now-cursor>3600?cursor+3600:now;
   if(!HistorySelect((datetime)cursor,(datetime)end) || HistoryDealsTotal()>GUARDIAN_MAX_HISTORY)return false;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      if(budget<=0)return true;
      ulong t=HistoryDealGetTicket(i);if(t==0)return false;
      long type=HistoryDealGetInteger(t,DEAL_TYPE),reason=HistoryDealGetInteger(t,DEAL_REASON);
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)continue;
      bool manual=reason==DEAL_REASON_CLIENT || reason==DEAL_REASON_MOBILE || reason==DEAL_REASON_WEB;
      string key="deal-"+JournalUInt(t);
      if(manual)
      {if(!GuardianObserveOnce(lease,key+"-external","external","external",t,budget))return false;}
      else if(HistoryDealGetInteger(t,DEAL_ENTRY)==DEAL_ENTRY_IN &&
              JournalIdeaGet("d",t)=="" && JournalIdeaGet("o",(ulong)HistoryDealGetInteger(t,DEAL_ORDER))=="" &&
              JournalPositionIdea((ulong)HistoryDealGetInteger(t,DEAL_POSITION_ID))=="")
      {if(!GuardianObserveOnce(lease,key+"-unknown","discrepancy","external",t,budget))return false;}
   }
   if(!GuardianWriteRecord(path,JournalUInt(end)))return GuardianObservationStorageFailure(lease);
   return true;
}
void GuardianObserveExternal(const ulong now)
{
   if(journalLock==INVALID_HANDLE || now<guardianObserveAt || !TerminalInfoInteger(TERMINAL_CONNECTED))return;
   guardianObserveAt=now+5000;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return;
   GuardianLease lease;
   if(GuardianLoad(lease)!=1 || lease.device!=journalDevice){FileClose(lock);return;}
   // Do not attribute an entry while the durable Manager reservation is unresolved.
   string root=GuardianAccountRoot();
   if(FileIsExist(root+"reservation") || FileIsExist(root+"reservation.tmp")){FileClose(lock);return;}
   int np=PositionsTotal(),no=OrdersTotal(),budget=32;bool ok=np>=0 && no>=0 && np+no<=GUARDIAN_MAX_INVENTORY;
   for(int i=0;ok && i<np && budget>0;i++)
   {
      ulong t=PositionGetTicket(i);if(t==0){ok=false;break;}
      ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(identifier==0){ok=false;break;}
      long reason=PositionGetInteger(POSITION_REASON);double sl=PositionGetDouble(POSITION_SL);
      bool manual=reason==POSITION_REASON_CLIENT || reason==POSITION_REASON_MOBILE || reason==POSITION_REASON_WEB;
      if(!manual && JournalPositionIdea(identifier)!="")continue;
      string key="position-"+JournalUInt(identifier);
      if(manual)ok=GuardianObserveOnce(lease,key+"-external","external","external",t,budget);
      else ok=GuardianObserveOnce(lease,key+"-unknown","discrepancy","external",t,budget);
      if(ok && sl==0)ok=GuardianObserveOnce(lease,key+"-missing-stop","violation","stop",t,budget);
   }
   for(int i=0;ok && i<no && budget>0;i++)
   {
      ulong t=OrderGetTicket(i);if(t==0){ok=false;break;}
      long reason=OrderGetInteger(ORDER_REASON);double sl=OrderGetDouble(ORDER_SL);
      bool manual=reason==ORDER_REASON_CLIENT || reason==ORDER_REASON_MOBILE || reason==ORDER_REASON_WEB;
      if(!manual && JournalIdeaGet("o",t)!="")continue;
      string key="order-"+JournalUInt(t);
      if(manual)ok=GuardianObserveOnce(lease,key+"-external","external","external",t,budget);
      else ok=GuardianObserveOnce(lease,key+"-unknown","discrepancy","external",t,budget);
      if(ok && sl==0)ok=GuardianObserveOnce(lease,key+"-missing-stop","violation","stop",t,budget);
   }
   if(ok)ok=GuardianObserveHistory(lease,budget);
   if(!ok)Print("Guardian: external observation incomplete; retrying");
   FileClose(lock);
}
bool GuardianFlushAudit(const ulong now)
{
   if(journalLock==INVALID_HANDLE || journalToken=="" || journalRevoked || journalRejected || now<guardianNextAudit)return false;
   guardianNextAudit=now+1000;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return false;
   string root=GuardianDeviceRoot(journalDevice),names[],record,fields[];
   if(root=="" || FileIsExist(root+"audit-error")){FileClose(lock);return false;}
   if(!GuardianAuditFiles(root,names))
   {GuardianWriteRecord(root+"audit-error","inventory");GuardianInvalidate();FileClose(lock);return false;}
   if(ArraySize(names)==0){FileClose(lock);return false;}
   int oldest=0;for(int i=1;i<ArraySize(names);i++)if(StringCompare(names[i],names[oldest])<0)oldest=i;
   string path=root+names[oldest];
   if(!GuardianReadRecord(path,record) || StringSplit(record,10,fields)!=2)
   {GuardianWriteRecord(root+"audit-error","checksum");GuardianInvalidate();FileClose(lock);return false;}
   FileClose(lock);
   string reply;int status=JournalHttp(JournalOrigin,"guardian/events",journalToken,fields[1],reply);
   lock=GuardianLock();if(lock==INVALID_HANDLE)return true;
   if(status==401 || status==409 || status==422 || status==413)
   {GuardianWriteRecord(root+"audit-error","server-"+IntegerToString(status));GuardianInvalidate();if(status==401)journalRevoked=true;}
   else if(status==200 && JournalField(reply,"protocol")=="1" && JournalField(reply,"ack")=="["+fields[0]+"]")
   {
      string current;
      if(!GuardianReadRecord(path,current) || current!=record || !FileDelete(path))
      {GuardianWriteRecord(root+"audit-error","ack-persistence");GuardianInvalidate();}
   }
   else guardianNextAudit=GetTickCount64()+5000;
   ulong next=GetTickCount64()+1000;if(guardianNextAudit<next)guardianNextAudit=next;
   FileClose(lock);return true;
}
#endif
