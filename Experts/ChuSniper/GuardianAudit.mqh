#ifndef CSM_GUARDIAN_AUDIT
#define CSM_GUARDIAN_AUDIT
#include "GuardianFacts.mqh"
// Account/device-scoped immutable outbox, independent of MT5 v1 fact packets.
// All writes occur under GuardianLock; network work occurs only in the timer.
#define GUARDIAN_OUTBOX_LIMIT 4096
ulong guardianNextAudit=0;
string GuardianDeviceRoot(const string device)
{
   string root=GuardianAccountRoot();
   return root!="" && JournalUuidValid(device)?root+device+"\\":"";
}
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
                    const double limit=-1,const double observed=-1,const ulong leaseSequence=0,const string metrics="",const string occurred="")
{
   string root=GuardianDeviceRoot(device),names[],value;
   if(root=="" || FileIsExist(root+"audit-error") || FileIsExist(root+"audit-error.tmp") ||
      !GuardianAuditFiles(root,names) || ArraySize(names)>=GUARDIAN_OUTBOX_LIMIT)return false;
   ulong sequence=0;string path=root+"event-sequence";
   if(FileIsExist(path) || FileIsExist(path+".tmp"))
      if(!GuardianReadRecord(path,value) || !JournalParseUInt(value,sequence))return false;
   if(sequence>=(ulong)LONG_MAX)return false;
   sequence++;
   if(!GuardianWriteRecord(path,JournalUInt(sequence)))return false;
   string eventId="guardian-"+JournalUInt(sequence),at=occurred==""?JournalIso((long)TimeGMT()*1000):occurred;
   if(at=="null" || (risk>=0 && JournalDecimal(risk)=="null"))return false;
   string event="{\"event_id\":"+JournalQuote(eventId)+",\"sequence\":"+JournalUInt(sequence)+",\"occurred_at\":"+at+
      ",\"policy_version\":"+(policy>0?JournalUInt(policy):"null")+",\"kind\":"+JournalQuote(kind)+",\"reason\":"+JournalQuote(reason)+
      ",\"reservation_id\":"+(reservation==""?"null":JournalQuote(reservation))+",\"reservation_state\":"+(state==""?"null":JournalQuote(state))+
      ",\"idea_id\":"+(idea==""?"null":JournalQuote(idea))+",\"ticket\":"+JournalTicket(ticket)+",\"risk\":"+(risk<0?"null":JournalDecimal(risk))+
      ",\"limit\":"+(limit<0?"null":JournalDecimal(limit))+",\"observed\":"+(observed<0?"null":JournalDecimal(observed));
   if(kind=="observation")event+=",\"lease_sequence\":"+JournalUInt(leaseSequence)+",\"metrics\":"+metrics;
   event+="}";
   string body="{\"protocol\":1,\"events\":["+event+"]}";
   return GuardianWriteRecord(root+StringFormat("event-%020I64u.json",sequence),JournalQuote(eventId)+"\n"+body);
}
// If storage or the mutex is temporarily unavailable, preserve the failure in
// the Experts log and retry a discrepancy on the same account/device. A hard
// crash with unavailable disk cannot guarantee durable evidence.
#define GUARDIAN_DEFERRED_LIMIT 128
struct GuardianDeferredAudit
{
   string device,account,kind,reason,occurred;
   ulong policy;
   double risk,limit,observed;
};
GuardianDeferredAudit guardianDeferred[];
void GuardianDeferAudit(const string reason,const string device,const ulong policy,const string kind="discrepancy",
                        const double risk=-1,const double limit=-1,const double observed=-1)
{
   Print("Guardian: audit pending: ",kind," / ",reason);
   string identity=GuardianIdentity(),occurred=JournalIso((long)TimeGMT()*1000);
   if(!JournalUuidValid(device) || identity=="" || occurred=="null")return;
   int n=ArraySize(guardianDeferred);
   if(n>=GUARDIAN_DEFERRED_LIMIT || ArrayResize(guardianDeferred,n+1)!=n+1)
   {Print("Guardian: deferred audit capacity exceeded; inspect Experts log");return;}
   guardianDeferred[n].device=device;guardianDeferred[n].account=identity;guardianDeferred[n].policy=policy;
   guardianDeferred[n].kind=kind;guardianDeferred[n].reason=reason;guardianDeferred[n].occurred=occurred;
   guardianDeferred[n].risk=risk;guardianDeferred[n].limit=limit;guardianDeferred[n].observed=observed;
}
void GuardianFlushDeferredAudit()
{
   if(ArraySize(guardianDeferred)==0)return;
   string device,identity=GuardianIdentity();if(identity=="" || !GuardianCurrentDevice(device))return;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return;
   // Keep each blocked attempt and its original timestamp, never relabel it
   // to another account/device. Drain at most one per timer.
   for(int i=0;i<ArraySize(guardianDeferred);i++)
   {
      if(guardianDeferred[i].device!=device || guardianDeferred[i].account!=identity)continue;
      if(GuardianAppend(device,guardianDeferred[i].policy,guardianDeferred[i].kind,guardianDeferred[i].reason,
         "","","",0,guardianDeferred[i].risk,guardianDeferred[i].limit,guardianDeferred[i].observed,0,"",guardianDeferred[i].occurred))
      {
         int n=ArraySize(guardianDeferred);for(int j=i+1;j<n;j++)guardianDeferred[j-1]=guardianDeferred[j];
         ArrayResize(guardianDeferred,n-1);
      }
      break;
   }
   FileClose(lock);
}
// Observational only: activity outside the Manager is never liquidated. Do not
// identify an unrelated EA as manual trading merely because its idea is absent.
// Each live object/reason has a durable per-device marker; bounded work per timer.
ulong guardianObserveAt=0;
bool GuardianObservationStorageFailure(const GuardianLease &lease)
{
   GuardianDeferAudit("storage",lease.device,lease.policy);
   string root=GuardianDeviceRoot(lease.device);
   if(root!="")GuardianWriteRecord(root+"audit-error","external-observation-storage");
   GuardianInvalidate();return false;
}
bool GuardianObserveOnce(const GuardianLease &lease,const string key,const string kind,const string reason,
                         const ulong ticket,int &budget,const double limit=-1,const double observed=-1)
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
   if(!GuardianAppend(lease.device,lease.policy,kind,reason,"","","",ticket,-1,limit,observed) || !GuardianWriteRecord(marker,key))return GuardianObservationStorageFailure(lease);
   budget--;return true;
}
// Attribute only directly evidenced entry violations during the exact grant
// interval, using a confirmed broker-to-UTC conversion. Historic policy is
// never guessed from today's rule set. Aggregate breaches are separate events.
bool GuardianObserveEntryRules(const GuardianLease &lease,const ulong ticket,const string key,int &budget)
{
   long stamp=0,entry=0;double volume=0,stop=0;ulong utc=0;
   if(!HistoryDealGetInteger(ticket,DEAL_ENTRY,entry) || entry!=DEAL_ENTRY_IN)return true;
   if(!HistoryDealGetInteger(ticket,DEAL_TIME_MSC,stamp) || !GuardianUtc(stamp,utc) ||
      utc<lease.issuedServer || utc>=lease.expiresServer)return true;
   if(HistoryDealGetDouble(ticket,DEAL_SL,stop) && stop==0)
      if(!GuardianObserveOnce(lease,key+"-entry-stop","violation","stop",ticket,budget))return false;
   string symbol=HistoryDealGetString(ticket,DEAL_SYMBOL),rules[];
   if(symbol=="" || !GuardianArray(lease.rules,rules))return false;
   bool volumeKnown=HistoryDealGetDouble(ticket,DEAL_VOLUME,volume) && MathIsValidNumber(volume) && volume>0;
   for(int i=0;i<ArraySize(rules);i++)
   {
      if(budget<=0)return true;
      string rule=rules[i],code=JournalPlain(JournalField(rule,"code")),id=JournalPlain(JournalField(rule,"id"));
      if(code=="symbol")
      {
         string symbols[];if(!GuardianArray(JournalField(rule,"symbols"),symbols) || ArraySize(symbols)==0)return false;
         bool allowed=false;for(int j=0;j<ArraySize(symbols);j++)if(symbols[j]==JournalQuote(symbol))allowed=true;
         if(!allowed && !GuardianObserveOnce(lease,key+"-"+id,"violation","symbol",ticket,budget))return false;
      }
      if(code=="window" && JournalField(rule,"satisfied")=="false")
         if(!GuardianObserveOnce(lease,key+"-"+id,"violation","window",ticket,budget))return false;
      double limit=0;
      if(code=="lotage" && volumeKnown && GuardianDecimal(JournalField(rule,"limit"),limit) && limit>0 && volume>limit)
         if(!GuardianObserveOnce(lease,key+"-"+id,"violation","lotage",ticket,budget,limit,volume))return false;
   }
   return true;
}
// A manual entry/exit can open and close between inventory observations. Scan
// broker history in bounded overlapping intervals; never advance the durable
// cursor until the whole interval's evidence is stored. The first observation
// begins at the recent lease horizon, not an invented complete past history.
bool GuardianObserveHistory(const GuardianLease &lease,int &budget,const bool unresolved=false)
{
   if(budget<=0)return true;
   string root=GuardianDeviceRoot(lease.device);
   if(root=="")return false;
   string path=root+"external-cursor",record;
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
      {if(!GuardianObserveOnce(lease,key+"-external","external","external",t,budget) || !GuardianObserveEntryRules(lease,t,key,budget))return false;}
      else if(!unresolved && HistoryDealGetInteger(t,DEAL_ENTRY)==DEAL_ENTRY_IN &&
              JournalIdeaGet("d",t)=="" && JournalIdeaGet("o",(ulong)HistoryDealGetInteger(t,DEAL_ORDER))=="" &&
              JournalPositionIdea((ulong)HistoryDealGetInteger(t,DEAL_POSITION_ID))=="")
      {if(!GuardianObserveOnce(lease,key+"-unknown","discrepancy","external",t,budget))return false;}
   }
   if(budget<=0 || unresolved)return true; // do not lose unclassified evidence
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
   if(root==""){FileClose(lock);return;}
   bool unresolved=FileIsExist(root+"reservation") || FileIsExist(root+"reservation.tmp");
   int np=PositionsTotal(),no=OrdersTotal(),budget=32;bool ok=np>=0 && no>=0 && np+no<=GUARDIAN_MAX_INVENTORY;
   for(int i=0;ok && i<np && budget>0;i++)
   {
      ulong t=PositionGetTicket(i);if(t==0){ok=false;break;}
      ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(identifier==0){ok=false;break;}
      long reason=PositionGetInteger(POSITION_REASON);double sl=PositionGetDouble(POSITION_SL);
      bool manual=reason==POSITION_REASON_CLIENT || reason==POSITION_REASON_MOBILE || reason==POSITION_REASON_WEB;
      if(!manual && (unresolved || JournalPositionIdea(identifier)!=""))continue;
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
      if(!manual && (unresolved || JournalIdeaGet("o",t)!=""))continue;
      string key="order-"+JournalUInt(t);
      if(manual)ok=GuardianObserveOnce(lease,key+"-external","external","external",t,budget);
      else ok=GuardianObserveOnce(lease,key+"-unknown","discrepancy","external",t,budget);
      if(ok && sl==0)ok=GuardianObserveOnce(lease,key+"-missing-stop","violation","stop",t,budget);
   }
   if(ok)ok=GuardianObserveHistory(lease,budget,unresolved);
   if(!ok)Print("Guardian: external observation incomplete; retrying");
   FileClose(lock);
}
bool GuardianLegacyEvent(const string name,const string id,const string body)
{
   ulong sequence=0;
   string items[];
   return JournalParseUInt(StringSubstr(name,6,20),sequence) && sequence>0 &&
      id==JournalQuote("guardian-"+JournalUInt(sequence)) && JournalField(body,"protocol")=="1" &&
      GuardianArray(JournalField(body,"events"),items) && ArraySize(items)==1 &&
      JournalField(items[0],"event_id")==id && JournalField(items[0],"sequence")==JournalUInt(sequence);
}
// A legacy server-401 marker did not retain the denied event ID. There is
// no local ACK cursor. Require every immutable event starting at 1 before
// replaying the head. Validate at most one page per timer under the mutex.
// -1 incomplete evidence, 0 more pages, 1 complete chain.
int GuardianLegacyChain(const string root,const int count)
{
   string record;ulong last=0;
   if(count<1 || !GuardianReadRecord(root+"event-sequence",record) ||
      !JournalParseUInt(record,last) || last!=(ulong)count)return -1;
   if(guardianScanRoot!=root || guardianScanCount!=count)
   {
      guardianScanRoot=root;guardianScanCount=count;guardianScanNext=1;
   }
   for(int i=0;i<JOURNAL_PAGE && guardianScanNext<=count;i++,guardianScanNext++)
   {
      string name=StringFormat("event-%020I64u.json",(ulong)guardianScanNext),fields[];
      if(!GuardianReadRecord(root+name,record) || StringSplit(record,10,fields)!=2 ||
         !GuardianLegacyEvent(name,fields[0],fields[1]))return -1;
   }
   if(guardianScanNext<=count)return 0;
   guardianScanNext=1;return 1;
}
bool GuardianFlushAudit(const ulong now)
{
   if(journalLock==INVALID_HANDLE || journalToken=="" || journalRevoked || journalRejected || journalStorageFailed ||
      now<guardianNextAudit || journalIdentity!=JournalIdentity() || guardianRoot!=GuardianAccountRoot())return false;
   guardianNextAudit=now+1000;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return false;
   string root=GuardianDeviceRoot(journalDevice),names[],record,fields[];
   if(root==""){FileClose(lock);return false;}
   string marker=root+"audit-error",error,device;
   bool legacy=FileIsExist(marker) || FileIsExist(marker+".tmp");
   if(!GuardianCurrentDevice(device) || device!=journalDevice ||
      (legacy && (guardianAuditRecovery!=device || !GuardianReadRecord(marker,error) || error!="server-401")) ||
      (!legacy && GuardianDenied(guardianRoot))){FileClose(lock);return false;}
   if(!GuardianAuditFiles(root,names))
   {
      if(legacy)journalAuditIncomplete=true;
      else GuardianWriteRecord(marker,"inventory");
      GuardianInvalidate();FileClose(lock);return false;
   }
   if(legacy)
   {
      int chain=GuardianLegacyChain(root,ArraySize(names));
      if(chain<0){journalAuditIncomplete=true;guardianScanNext=1;}
      if(chain!=1){FileClose(lock);return false;}
   }
   if(ArraySize(names)==0){FileClose(lock);return false;}
   int oldest=0;for(int i=1;i<ArraySize(names);i++)if(StringCompare(names[i],names[oldest])<0)oldest=i;
   string path=root+names[oldest];
   if(!GuardianReadRecord(path,record) || StringSplit(record,10,fields)!=2)
   {if(!legacy)GuardianWriteRecord(marker,"checksum");GuardianInvalidate();FileClose(lock);return false;}
   if(legacy && !GuardianLegacyEvent(names[oldest],fields[0],fields[1])){FileClose(lock);return false;}
   FileClose(lock);
   string reply;int status=JournalHttp(JournalOrigin,"guardian/events",journalToken,fields[1],reply);
   bool denied=status==401 || status==409 || status==422 || status==413;
   if(denied)GuardianPublishDenial(status,true);
   lock=GuardianLock();if(lock==INVALID_HANDLE)return true;
   string active;
   if(root!=GuardianDeviceRoot(journalDevice) || !GuardianCurrentDevice(active) || active!=device)
   {GuardianRejectAuthorization();FileClose(lock);return true;}
   if(denied)
   {
      if(status!=401 && !FileIsExist(marker) && !FileIsExist(marker+".tmp"))
         GuardianWriteRecord(marker,"server-"+IntegerToString(status));
      GuardianRejectAuthorization();
   }
   else if(status==200 && JournalField(reply,"protocol")=="1" && JournalField(reply,"ack")=="["+fields[0]+"]")
   {
      string current;
      if(!GuardianReadRecord(path,current) || current!=record ||
         (legacy && (!GuardianReadRecord(marker,error) || error!="server-401" || !FileDelete(marker))) ||
         !FileDelete(path))
      {
         if(!FileIsExist(marker) && !FileIsExist(marker+".tmp"))GuardianWriteRecord(marker,"ack-persistence");
         GuardianInvalidate();
      }
      else if(legacy)journalAuditIncomplete=false;
      if(legacy){guardianAuditRecovery="";guardianNextRequest=0;}
   }
   else guardianNextAudit=GetTickCount64()+5000;
   ulong next=GetTickCount64()+1000;if(guardianNextAudit<next)guardianNextAudit=next;
   FileClose(lock);return true;
}
#endif
