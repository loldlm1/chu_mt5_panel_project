#ifndef CSM_GUARDIAN_AUDIT
#define CSM_GUARDIAN_AUDIT
#include "GuardianFacts.mqh"
// Account/device-scoped immutable outbox, independent of MT5 v1 fact packets.
// All writes occur under GuardianLock; network work occurs only in the timer.
#ifndef GUARDIAN_OUTBOX_LIMIT
#define GUARDIAN_OUTBOX_LIMIT 4096
#endif
#define GUARDIAN_OBSERVE_BUDGET 32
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
// A directory cannot contain two identical names. Its n canonical names
// must therefore occupy all n slots ending at the durable sequence.
// Older queues have no ACK cursor. Preserve their contiguous suffix,
// then anchor it before appending. A crash between ACK persistence and
// deletion can leave exactly the acknowledged head for idempotent replay.
bool GuardianAuditPrefix(const string root,const ulong retired,const bool hasHead)
{
   string path=root+"event-ack",value;
   if(!FileIsExist(path) && !FileIsExist(path+".tmp"))return true;
   string fields[];
   if(!GuardianReadRecord(path,value))return false;
   int count=StringSplit(value,10,fields);
   // A bare cursor anchors an older suffix without inventing an ACK.
   if(count==1)return value==JournalUInt(retired);
   if(count!=2 || StringLen(fields[1])!=64)return false;
   if(fields[0]==JournalUInt(retired))return true;
   // The server accepted this head, but deletion may have been interrupted.
   // Replay only the same packet, never another payload under a retired ID.
   string head=root+StringFormat("event-%020I64u.json",retired+1);
   return hasHead && fields[0]==JournalUInt(retired+1) && GuardianReadRecord(head,value) &&
      fields[1]==JournalHash(value);
}
bool GuardianAuditSpan(const string root,const string &names[],const ulong tail)
{
   int n=ArraySize(names);
   if(tail<(ulong)n || tail>(ulong)LONG_MAX)return false;
   ulong retired=tail-(ulong)n;
   for(int i=0;i<n;i++)
   {
      ulong seq=0;
      if(!JournalParseUInt(StringSubstr(names[i],6,20),seq) || seq>tail || seq<=retired)return false;
   }
   return GuardianAuditPrefix(root,retired,n>0);
}
bool GuardianAuditSequence(const string root,const string &names[],ulong &sequence)
{
   string path=root+"event-sequence",value;
   sequence=0;
   if(FileIsExist(path) || FileIsExist(path+".tmp"))
      if(!GuardianReadRecord(path,value) || !JournalParseUInt(value,sequence) ||
         sequence==0 || value!=JournalUInt(sequence))return false;
   return GuardianAuditSpan(root,names,sequence);
}
void GuardianHoldAudit(const string root)
{
   journalAuditIncomplete=true;
   string marker=root+"audit-error";
   if(!FileIsExist(marker) && !FileIsExist(marker+".tmp"))GuardianWriteRecord(marker,"sequence");
}
bool GuardianCommitAuditAck(const string root,const string name,const string record)
{
   ulong sequence=0;
   string digest=JournalHash(record);
   return StringLen(digest)==64 && JournalParseUInt(StringSubstr(name,6,20),sequence) && sequence>0 &&
      GuardianAuditPrefix(root,sequence-1,true) &&
      GuardianWriteRecord(root+"event-ack",JournalUInt(sequence)+"\n"+digest);
}
bool GuardianAuditEventMatches(const string name,const string id,const string body)
{
   ulong sequence=0;
   string items[];
   return JournalParseUInt(StringSubstr(name,6,20),sequence) && sequence>0 &&
      id==JournalQuote("guardian-"+JournalUInt(sequence)) && JournalField(body,"protocol")=="1" &&
      GuardianArray(JournalField(body,"events"),items) && ArraySize(items)==1 &&
      JournalField(items[0],"event_id")==id && JournalField(items[0],"sequence")==JournalUInt(sequence);
}
// A manual position or pending order can disappear before the next timer.
// Stage the evidence and its seen key together before creating the event.
// Field 2 is the prior depth for a single immediate append. At capacity
// it tracks the head ACK for a bounded batch from one observation pass.
bool GuardianReadWaiting(const string root,string &record,string &fields[],ulong &first,int &depth)
{
   if(!GuardianReadRecord(root+"external-waiting",record))return false;
   int n=StringSplit(record,10,fields);
   if(n<6 || n>3+3*GUARDIAN_OBSERVE_BUDGET || n%3!=0 || StringLen(fields[0])!=64 ||
      fields[0]!=JournalHash(root) || !JournalParseUInt(fields[1],first) || first>(ulong)LONG_MAX-(ulong)(n/3-2))return false;
   depth=GUARDIAN_OUTBOX_LIMIT;
   if(fields[2]!="waiting" && fields[2]!="acked")
   {
      ulong prior=0;
      if(n!=6 || !JournalParseUInt(fields[2],prior) || prior>=GUARDIAN_OUTBOX_LIMIT || fields[2]!=JournalUInt(prior))return false;
      depth=(int)prior;
   }
   if(first<=(ulong)depth)return false;
   for(int i=3;i<n;i+=3)
   {
      string name=StringFormat("event-%020I64u.json",first+(ulong)((i-3)/3));
      if(fields[i]=="" || !GuardianAuditEventMatches(name,fields[i+1],fields[i+2]))return false;
   }
   return true;
}
// Save the first lower bound before live inventory, queue pressure or an
// unavailable deal property can interrupt the scan. Retries reuse it.
bool GuardianAnchorHistory(const string root,const ulong now)
{
   string path=root+"external-cursor";
   if(FileIsExist(path))return true;
   return now>900 && !FileIsExist(path+".tmp") && GuardianWriteRecord(path,JournalUInt(now-900));
}
int GuardianResumeExternal(const string root,const string &names[]);
bool GuardianStoreEvent(const string device,const ulong policy,const string kind,const string reason,
                        const string reservation,const string state,const string idea,const ulong ticket,
                        const double risk,const string limit,const string observed,const ulong leaseSequence,
                        const string metrics,const string occurred,const string observationKey,int &budget)
{
   string root=GuardianDeviceRoot(device),names[];
   if(root=="" || FileIsExist(root+"audit-error") || FileIsExist(root+"audit-error.tmp") ||
      (observationKey=="" && GuardianAuditWaiting(root)))return false;
   ulong sequence=0;string path=root+"event-sequence";
   if(!GuardianAuditFiles(root,names) || !GuardianAuditSequence(root,names,sequence))
   {GuardianHoldAudit(root);return false;}
   bool full=ArraySize(names)==GUARDIAN_OUTBOX_LIMIT;
   if(full && observationKey=="")return false;
   string ack=root+"event-ack";
   if(!FileIsExist(ack) && !GuardianWriteRecord(ack,JournalUInt(sequence-(ulong)ArraySize(names))))return false;
   string pending="";
   if(full)
   {
      if(sequence>=(ulong)LONG_MAX)return false;
      if(GuardianAuditWaiting(root))
      {
         string waiting[];ulong first=0;int depth=0;
         if(!GuardianReadWaiting(root,pending,waiting,first,depth) || first!=sequence+1 || waiting[2]!="waiting")return false;
         // Until delivery makes room, the staged key is the only durable
         // evidence of this observation. Preserve its first ID and time.
         for(int i=3;i<ArraySize(waiting);i+=3)
            if(waiting[i]==observationKey)return true;
         int count=ArraySize(waiting)/3-1;
         if(count>=GUARDIAN_OBSERVE_BUDGET)return false;
         sequence+=(ulong)count;
      }
      else
      {
         pending=JournalHash(root);
         if(StringLen(pending)!=64)return false;
         pending+="\n"+JournalUInt(sequence+1)+"\nwaiting";
         if(!GuardianAnchorHistory(root,(ulong)TimeTradeServer()))return false;
      }
   }
   else if(GuardianAuditWaiting(root))return false;
   if(sequence>=(ulong)LONG_MAX)return false;
   sequence++;
   string eventId="guardian-"+JournalUInt(sequence),at=occurred==""?JournalIso((long)TimeGMT()*1000):occurred;
   if(at=="null" || (risk>=0 && JournalDecimal(risk)=="null"))return false;
   string event="{\"event_id\":"+JournalQuote(eventId)+",\"sequence\":"+JournalUInt(sequence)+",\"occurred_at\":"+at+
      ",\"policy_version\":"+(policy>0?JournalUInt(policy):"null")+",\"kind\":"+JournalQuote(kind)+",\"reason\":"+JournalQuote(reason)+
      ",\"reservation_id\":"+(reservation==""?"null":JournalQuote(reservation))+",\"reservation_state\":"+(state==""?"null":JournalQuote(state))+
      ",\"idea_id\":"+(idea==""?"null":JournalQuote(idea))+",\"ticket\":"+JournalTicket(ticket)+",\"risk\":"+(risk<0?"null":JournalDecimal(risk))+
      ",\"limit\":"+limit+",\"observed\":"+observed;
   if(kind=="observation")event+=",\"lease_sequence\":"+JournalUInt(leaseSequence)+",\"metrics\":"+metrics;
   event+="}";
   string body="{\"protocol\":1,\"events\":["+event+"]}";
   string record=JournalQuote(eventId)+"\n"+body;
   if(observationKey!="")
   {
      if(!full)
      {
         pending=JournalHash(root);
         if(StringLen(pending)!=64)return false;
         pending+="\n"+JournalUInt(sequence)+"\n"+IntegerToString(ArraySize(names));
      }
      pending+="\n"+observationKey+"\n"+record;
      // All external fields are ASCII. Include the checksum and newline.
      if(StringLen(pending)+65>128*1024 || !GuardianWriteRecord(root+"external-waiting",pending))return false;
      if(!full && GuardianResumeExternal(root,names)!=1)return false;
      budget--;
      return true;
   }
   string destination=root+StringFormat("event-%020I64u.json",sequence);
   return !FileIsExist(destination) && !FileIsExist(destination+".tmp") &&
          GuardianWriteRecord(path,JournalUInt(sequence)) && GuardianWriteRecord(destination,record);
}
bool GuardianAppend(const string device,const ulong policy,const string kind,const string reason,
                    const string reservation="",const string state="",const string idea="",const ulong ticket=0,const double risk=-1,
                    const string limit="null",const string observed="null",const ulong leaseSequence=0,const string metrics="",const string occurred="")
{
   int unused=0;
   return GuardianStoreEvent(device,policy,kind,reason,reservation,state,idea,ticket,risk,limit,observed,
                             leaseSequence,metrics,occurred,"",unused);
}
// If storage or the mutex is temporarily unavailable, preserve the failure in
// the Experts log and retry a discrepancy on the same account/device. A hard
// crash with unavailable disk cannot guarantee durable evidence.
#define GUARDIAN_DEFERRED_LIMIT 128
struct GuardianDeferredAudit
{
   string device,account,kind,reason,occurred;
   ulong policy;
   double risk;
   string limit,observed;
};
GuardianDeferredAudit guardianDeferred[];
void GuardianDeferAudit(const string reason,const string device,const ulong policy,const string kind="discrepancy",
                        const double risk=-1,const string limit="null",const string observed="null")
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
   if(root!="" && !FileIsExist(root+"audit-error") && !FileIsExist(root+"audit-error.tmp"))
      GuardianWriteRecord(root+"audit-error","external-observation-storage");
   GuardianInvalidate();return false;
}
bool GuardianObserveOnce(const GuardianLease &lease,const string key,const string kind,const string reason,
                         const ulong ticket,int &budget,const string limit="null",const string observed="null")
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
   if(!GuardianStoreEvent(lease.device,lease.policy,kind,reason,"","","",ticket,-1,limit,observed,0,"","",key,budget))
   {
      // Stop this pass. A durable single append can retry under the timer lock.
      string pending,fields[];ulong first=0;int depth=0;
      if(GuardianAuditWaiting(root) && GuardianReadWaiting(root,pending,fields,first,depth) &&
         depth<GUARDIAN_OUTBOX_LIMIT && fields[3]==key)return false;
      return GuardianObservationStorageFailure(lease);
   }
   return true;
}
// Attribute only directly evidenced entry violations during the exact grant
// interval, using a confirmed broker-to-UTC conversion. Historic policy is
// never guessed from today's rule set. Aggregate breaches are separate events.
bool GuardianObserveEntryRules(const GuardianLease &lease,const ulong ticket,const string key,int &budget)
{
   long stamp=0,entry=0;double volume=0,stop=0;ulong utc=0;
   if(!HistoryDealGetInteger(ticket,DEAL_ENTRY,entry))return false;
   if(entry!=DEAL_ENTRY_IN)return true;
   if(!HistoryDealGetInteger(ticket,DEAL_TIME_MSC,stamp) || stamp<=0)return false;
   if(!GuardianUtc(stamp,utc) || utc<lease.issuedServer || utc>=lease.expiresServer)return true;
   // GuardianUtc validates a whole-minute offset, preserving this remainder.
   if(utc==lease.issuedServer && stamp%1000<lease.firstIssueMillis)return true;
   bool complete=HistoryDealGetDouble(ticket,DEAL_SL,stop) && MathIsValidNumber(stop) && stop>=0;
   if(complete && stop==0)
      if(!GuardianObserveOnce(lease,key+"-entry-stop","violation","stop",ticket,budget))return false;
   ResetLastError();
   string symbol=HistoryDealGetString(ticket,DEAL_SYMBOL),rules[];
   if(GetLastError()!=0 || symbol=="" || !GuardianArray(lease.rules,rules))return false;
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
      if(code=="lotage")
      {
         GuardianAmount limit={},lots={};
         if(!volumeKnown || !lots.Add(volume) || !GuardianExact(JournalField(rule,"limit"),limit) || !limit.Positive())
            complete=false;
         else if(lots.Compare(limit)>0 &&
            !GuardianObserveOnce(lease,key+"-"+id,"violation","lotage",ticket,budget,limit.Wire(),lots.Wire()))return false;
      }
   }
   return complete;
}
// A manual entry/exit can open and close between inventory observations. Scan
// broker history in bounded overlapping intervals; never advance the durable
// cursor until the whole interval's evidence is stored. The first observation
// begins at the recent lease horizon, not an invented complete past history.
bool GuardianObserveHistory(const GuardianLease &lease,int &budget,const bool unresolved=false)
{
   string root=GuardianDeviceRoot(lease.device);
   if(root=="")return false;
   string path=root+"external-cursor",record;
   ulong now=(ulong)TimeTradeServer(),cursor=0;
   if(now<=900)return false;
   if(!GuardianAnchorHistory(root,now) || !GuardianReadRecord(path,record) || !JournalParseUInt(record,cursor))
      return GuardianObservationStorageFailure(lease);
   if(budget<=0)return true;
   if(cursor==0 || cursor>now)return false;
   ulong end=now-cursor>3600?cursor+3600:now;
   if(!HistorySelect((datetime)cursor,(datetime)end))return false;
   ResetLastError();
   int count=HistoryDealsTotal();
   if(GetLastError()!=0 || count<0 || count>GUARDIAN_MAX_HISTORY)return false;
   BrokerTickets selected;
   for(int i=0;i<count;i++)
   {
      if(budget<=0)return true;
      ResetLastError();
      ulong t=HistoryDealGetTicket(i);if(GetLastError()!=0 || !selected.Add(t))return false;
      long type=0,reason=0;
      if(!HistoryDealGetInteger(t,DEAL_TYPE,type))return false;
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL)continue;
      if(!HistoryDealGetInteger(t,DEAL_REASON,reason))return false;
      bool manual=reason==DEAL_REASON_CLIENT || reason==DEAL_REASON_MOBILE || reason==DEAL_REASON_WEB;
      string key="deal-"+JournalUInt(t);
      if(manual)
      {if(!GuardianObserveOnce(lease,key+"-external","external","external",t,budget) || !GuardianObserveEntryRules(lease,t,key,budget))return false;}
      else if(!unresolved)
      {
         long entry=0,order=0,position=0;
         if(!HistoryDealGetInteger(t,DEAL_ENTRY,entry))return false;
         if(entry!=DEAL_ENTRY_IN || JournalIdeaGet("d",t)!="")continue;
         if(!HistoryDealGetInteger(t,DEAL_ORDER,order) || !HistoryDealGetInteger(t,DEAL_POSITION_ID,position))return false;
         if(JournalIdeaGet("o",(ulong)order)=="" && JournalPositionIdea((ulong)position)=="" &&
            !GuardianObserveOnce(lease,key+"-unknown","discrepancy","external",t,budget))return false;
      }
   }
   if(budget<=0 || unresolved)return true; // do not lose unclassified evidence
   if(GuardianAuditWaiting(root))return true;
   ResetLastError();
   if(HistoryDealsTotal()!=count || GetLastError()!=0 || !selected.Distinct())return false;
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
   string deviceRoot=GuardianDeviceRoot(lease.device);
   ulong brokerTime=(ulong)TimeTradeServer();
   if(deviceRoot=="" || (brokerTime>900 && !GuardianAnchorHistory(deviceRoot,brokerTime)))
   {GuardianObservationStorageFailure(lease);FileClose(lock);return;}
   bool unresolved=FileIsExist(root+"reservation") || FileIsExist(root+"reservation.tmp");
   ResetLastError();
   int np=PositionsTotal(),no=OrdersTotal(),budget=GUARDIAN_OBSERVE_BUDGET;
   bool ok=GetLastError()==0 && np>=0 && no>=0 && np+no<=GUARDIAN_MAX_INVENTORY;
   bool complete=true;
   for(int i=0;ok && i<np && budget>0;i++)
   {
      ResetLastError();
      ulong t=PositionGetTicket(i);if(t==0 || GetLastError()!=0){ok=false;break;}
      ulong identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      long reason=PositionGetInteger(POSITION_REASON);
      if(GetLastError()!=0 || !identifier){complete=false;continue;}
      double sl=PositionGetDouble(POSITION_SL);
      bool stopKnown=GetLastError()==0 && MathIsValidNumber(sl) && sl>=0;
      bool manual=reason==POSITION_REASON_CLIENT || reason==POSITION_REASON_MOBILE || reason==POSITION_REASON_WEB;
      if(!manual && (unresolved || JournalPositionIdea(identifier)!=""))continue;
      string key="position-"+JournalUInt(identifier);
      if(manual)ok=GuardianObserveOnce(lease,key+"-external","external","external",t,budget);
      else ok=GuardianObserveOnce(lease,key+"-unknown","discrepancy","external",t,budget);
      if(!stopKnown)complete=false;
      else if(ok && sl==0)ok=GuardianObserveOnce(lease,key+"-missing-stop","violation","stop",t,budget);
   }
   for(int i=0;ok && i<no && budget>0;i++)
   {
      ResetLastError();
      ulong t=OrderGetTicket(i);if(t==0 || GetLastError()!=0){ok=false;break;}
      long reason=OrderGetInteger(ORDER_REASON);
      if(GetLastError()!=0){complete=false;continue;}
      double sl=OrderGetDouble(ORDER_SL);
      bool stopKnown=GetLastError()==0 && MathIsValidNumber(sl) && sl>=0;
      bool manual=reason==ORDER_REASON_CLIENT || reason==ORDER_REASON_MOBILE || reason==ORDER_REASON_WEB;
      if(!manual && (unresolved || JournalIdeaGet("o",t)!=""))continue;
      string key="order-"+JournalUInt(t);
      if(manual)ok=GuardianObserveOnce(lease,key+"-external","external","external",t,budget);
      else ok=GuardianObserveOnce(lease,key+"-unknown","discrepancy","external",t,budget);
      if(!stopKnown)complete=false;
      else if(ok && sl==0)ok=GuardianObserveOnce(lease,key+"-missing-stop","violation","stop",t,budget);
   }
   if(ok)ok=GuardianObserveHistory(lease,budget,unresolved);
   if(!ok || !complete)Print("Guardian: external observation incomplete; retrying");
   FileClose(lock);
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
         !GuardianAuditEventMatches(name,fields[0],fields[1]))return -1;
   }
   if(guardianScanNext<=count)return 0;
   guardianScanNext=1;return 1;
}
// A missing head is not evidence of delivery. Persist the exact ACK before
// deletion. After a crash the same immutable head can be sent again.
bool GuardianRememberExternalAck(const string root,const string id)
{
   if(!GuardianAuditWaiting(root))return true;
   string pending,fields[],value;
   ulong first=0;int depth=0;
   if(!GuardianReadWaiting(root,pending,fields,first,depth) || depth!=GUARDIAN_OUTBOX_LIMIT ||
      id!=JournalQuote("guardian-"+JournalUInt(first-GUARDIAN_OUTBOX_LIMIT)))return false;
   if(fields[2]=="acked")return true;
   value=fields[0]+"\n"+fields[1]+"\nacked";
   for(int i=3;i<ArraySize(fields);i++)value+="\n"+fields[i];
   return GuardianWriteRecord(root+"external-waiting",value);
}
// Under the account lock, use at most one freed slot. A crash can leave
// the same event in both records. Never overwrite conflicting evidence.
// -1 damaged evidence, 0 retry a write, 1 safe to continue normal delivery.
int GuardianResumeExternal(const string root,const string &names[])
{
   string pending,fields[],value;
   ulong first=0,last=0;int depth=0;
   if(!GuardianReadWaiting(root,pending,fields,first,depth))return -1;
   string path=root+"event-sequence";
   if(FileIsExist(path) || FileIsExist(path+".tmp"))
      if(!GuardianReadRecord(path,value) || !JournalParseUInt(value,last))return -1;
   if(last!=first-1 && last!=first)return -1;
   string destination=root+StringFormat("event-%020I64u.json",first);
   string record=fields[4]+"\n"+fields[5];
   bool copied=FileIsExist(destination);
   if(FileIsExist(destination+".tmp") || (copied && (!GuardianReadRecord(destination,value) || value!=record)) ||
      (!copied && last==first))return -1;
   int n=ArraySize(names);
   ulong tail=copied?first:first-1;
   bool full=depth==GUARDIAN_OUTBOX_LIMIT;
   // The ACK releases exactly one slot. After the copy every slot must
   // be present again, including the next unacknowledged head.
   if(full)
   {
      if(n<depth-1 || (copied && n!=depth))return -1;
   }
   else if(n!=depth+(copied?1:0))return -1;
   if(!GuardianAuditSpan(root,names,tail))return -1;
   string digest=JournalHash(fields[3]),seen=root+"seen-"+digest;
   if(StringLen(digest)!=64 || FileIsExist(seen+".tmp") ||
      (FileIsExist(seen) && (!copied || !GuardianReadRecord(seen,value) || value!=fields[3])))return -1;
   if(full && !copied && n==depth)return 1;
   if(full && fields[2]!="acked")return -1;
   if(!copied && !GuardianWriteRecord(destination,record))return 0;
   if(last!=first && !GuardianWriteRecord(path,JournalUInt(first)))return 0;
   if(!FileIsExist(seen) && !GuardianWriteRecord(seen,fields[3]))return 0;
   if(ArraySize(fields)==6)return FileDelete(root+"external-waiting")?1:0;
   string remaining=fields[0]+"\n"+JournalUInt(first+1)+"\nwaiting";
   for(int i=6;i<ArraySize(fields);i++)remaining+="\n"+fields[i];
   return GuardianWriteRecord(root+"external-waiting",remaining)?1:0;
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
   if(legacy && GuardianReadRecord(marker,error) && error=="sequence")journalAuditIncomplete=true;
   if(!GuardianCurrentDevice(device) || device!=journalDevice ||
      (legacy && (guardianAuditRecovery!=device || !GuardianReadRecord(marker,error) || error!="server-401")) ||
      (!legacy && GuardianDenied(guardianRoot))){FileClose(lock);return false;}
   if(!GuardianAuditFiles(root,names))
   {
      if(legacy)journalAuditIncomplete=true;
      else GuardianWriteRecord(marker,"inventory");
      GuardianInvalidate();FileClose(lock);return false;
   }
   ulong sequence=0;
   if(legacy)
   {
      int chain=GuardianLegacyChain(root,ArraySize(names));
      if(chain==1 && !GuardianAuditSequence(root,names,sequence))chain=-1;
      if(chain<0){journalAuditIncomplete=true;guardianScanNext=1;}
      if(chain!=1){FileClose(lock);return false;}
   }
   else if(GuardianAuditWaiting(root))
   {
      int resume=GuardianResumeExternal(root,names);
      if(resume<0){GuardianWriteRecord(marker,"external-waiting");GuardianInvalidate();}
      if(resume!=1){FileClose(lock);return false;}
   }
   else if(!GuardianAuditSequence(root,names,sequence))
   {GuardianHoldAudit(root);GuardianInvalidate();FileClose(lock);return false;}
   if(ArraySize(names)==0){FileClose(lock);return false;}
   int oldest=0;for(int i=1;i<ArraySize(names);i++)if(StringCompare(names[i],names[oldest])<0)oldest=i;
   string path=root+names[oldest];
   if(!GuardianReadRecord(path,record) || StringSplit(record,10,fields)!=2 ||
      !GuardianAuditEventMatches(names[oldest],fields[0],fields[1]))
   {if(!legacy)GuardianWriteRecord(marker,"checksum");GuardianInvalidate();FileClose(lock);return false;}
   FileClose(lock);
   string reply;int status=JournalHttp(JournalOrigin,"guardian/events",journalToken,fields[1],reply);
   if(status!=401 && JournalCredentialRefused(status,now,reply))return true;
   if(status==401){JournalWithdraw();journalAccessHint=JournalRefusalHint(status,reply);}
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
      if(!GuardianReadRecord(path,current) || current!=record || !GuardianRememberExternalAck(root,fields[0]) ||
         !GuardianCommitAuditAck(root,names[oldest],record) ||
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
