#ifndef CSM_GUARDIAN_CLIENT
#define CSM_GUARDIAN_CLIENT
#include "GuardianLease.mqh"
// Only the existing sender may request authorization. Every chart reads the
// same account-scoped, checksummed state while holding the Guardian mutex.
string guardianRoot="",guardianInstance="";
string guardianAuditRecovery="";
string guardianScanRoot="";
int guardianScanNext=1,guardianScanCount=0;
int guardianModeGuard=INVALID_HANDLE;
struct GuardianPendingDenial
{
   string root,origin,device,reason,prior;
};
GuardianPendingDenial guardianPending;
ulong guardianNextRequest=0;
// Only the account sender writes this negative signal. Publish it before
// reacquiring the mutex so a busy chart cannot discard a server denial.
bool GuardianDenied(const string root)
{
   // The writer renames temporary to final. Probe in that same order so
   // the rename cannot move a continuous denial behind the reader.
   return root!="" && (FileIsExist(root+"denied.tmp") || FileIsExist(root+"denied"));
}
bool GuardianSenderBlocked(const string root)
{
   return journalLock!=INVALID_HANDLE && (root!=guardianRoot || guardianRoot=="" ||
          journalRevoked || journalRejected || journalStorageFailed || guardianPending.root==root);
}
bool GuardianHasMode(const string root)
{
   return FileIsExist(root+"mode.tmp") || FileIsExist(root+"mode");
}
// A partial restore may leave only prior device bindings. Probe these
// account-local legacy names once per initialization, never per repaint.
string guardianInspectedRoot="",guardianInspectedOrigin="",guardianStatePath="";
bool guardianPriorBinding=false;
bool GuardianHasEvidence(const string root)
{
   if(FileIsExist(root+"lease.tmp") || FileIsExist(root+"reservation.tmp") ||
      FileIsExist(root+"reservation") || FileIsExist(root+"last-request"))return true;
   string value;
   if(FileIsExist(root+"lease") && (!GuardianReadRecord(root+"lease",value) || value!="invalid"))return true;
   if(root!=guardianInspectedRoot || JournalOrigin!=guardianInspectedOrigin)
   {
      // Old installations may have paired before any Guardian exchange.
      // Cache the exact path only. Never read credentials to classify a peer.
      guardianStatePath="";
      if(JournalLegacyOrigin(JournalOrigin))
      {
         string identity=GuardianIdentity();
         if(identity=="")return true;
         string scope=JournalHash(identity+"|"+JournalOrigin);
         if(scope=="")return true;
         guardianStatePath=JournalSyncFolder(scope)+"state";
      }
      guardianInspectedRoot=root;guardianInspectedOrigin=JournalOrigin;
      long find=FileFindFirst(root+"account-*",value);
      if(find==INVALID_HANDLE)find=FileFindFirst(root+"sequence-*",value);
      guardianPriorBinding=find!=INVALID_HANDLE;
      if(guardianPriorBinding)FileFindClose(find);
   }
   return guardianPriorBinding || (guardianStatePath!="" &&
      (FileIsExist(guardianStatePath+".tmp") || FileIsExist(guardianStatePath)));
}
bool GuardianUnlinked(const string root)
{
   // An unavailable identity cannot establish that this account is unused.
   return !JournalEnabled && root!="" && !GuardianDenied(root) && !GuardianHasMode(root) && !GuardianHasEvidence(root);
}
void GuardianReleaseModeGuard()
{
   if(guardianModeGuard!=INVALID_HANDLE){FileClose(guardianModeGuard);guardianModeGuard=INVALID_HANDLE;}
}
// Fallback for an unwritable directory. Deny peers a new read of a cached
// mode, or of the unused startup lease before the first policy arrives.
void GuardianPersistDenial()
{
   string path=guardianPending.root+"denied",prior="";
   // Never commit a denial that a verified restoration cannot attribute.
   string origin=JournalHash(guardianPending.origin);
   if(origin=="")origin=JournalHash(guardianPending.origin);
   string scope=origin+"\n"+guardianPending.device+"\n";
   string denial=guardianPending.device==""?origin+"\nstorage":scope+guardianPending.reason;
   // Only a stronger refusal for this exact device and origin may replace
   // a temporary one. Recheck the origin even if the first lookup failed.
   bool sameScope=guardianPending.prior=="" || guardianPending.prior==scope+"denied";
   bool readable=!FileIsExist(path+".tmp") && (!FileIsExist(path) || GuardianReadRecord(path,prior));
   // A previous write may have succeeded but failed its readback. Never
   // overwrite a different or unreadable record when retrying.
   if(origin=="" || !sameScope || !readable || (prior!=denial &&
      (prior!=guardianPending.prior || !GuardianWriteRecord(path,denial))))
   {
      if(guardianModeGuard==INVALID_HANDLE)
      {
         string record=GuardianHasMode(guardianPending.root)?"mode":"lease";
         guardianModeGuard=FileOpen(guardianPending.root+record,FILE_READ|FILE_BIN);
      }
      if(!journalStorageFailed)Print("Guardian: no se pudo guardar el bloqueo. Revisa el almacenamiento.");
      journalStorageFailed=true;
      return;
   }
   GuardianReleaseModeGuard();
   ZeroMemory(guardianPending);
}
void GuardianPublishDenial(const int status,const bool audit=false)
{
   guardianAuditRecovery="";
   if(status==401)journalRevoked=true;
   if(guardianRoot=="")return;
   if(guardianPending.root==guardianRoot){GuardianPersistDenial();return;}
   bool noDevice=!JournalUuidValid(journalDevice);
   if(noDevice && !journalStorageFailed)return;
   string reason=audit && status!=401?"server-"+IntegerToString(status):"denied";
   string prior="";
   if(GuardianDenied(guardianRoot))
   {
      if(reason=="denied" || noDevice || !GuardianReadRecord(guardianRoot+"denied",prior) || prior=="")return;
   }
   guardianPending.prior=prior;
   // Unreadable state cannot supply a trusted device. Keep only the account
   // and origin scope until a valid binding is read again.
   guardianPending.root=guardianRoot;
   guardianPending.origin=JournalOrigin;
   guardianPending.device=noDevice?"":journalDevice;
   guardianPending.reason=reason;
   GuardianPersistDenial();
}
int GuardianLock()
{
   string root=GuardianAccountRoot();
   if(root=="" || (journalLock!=INVALID_HANDLE && root!=guardianRoot))return INVALID_HANDLE;
   return FileOpen(root+"mutex",FILE_READ|FILE_WRITE|FILE_BIN);
}
bool GuardianInvalidate()
{
   return guardianRoot!="" && GuardianWriteRecord(guardianRoot+"lease","invalid");
}
void GuardianRejectAuthorization()
{
   // A negative response can indicate that protection was activated elsewhere.
   // Never leave a stale classic confirmation as an escape hatch.
   if(guardianPending.root!=guardianRoot)GuardianWriteRecord(guardianRoot+"mode","unknown");
   else if(guardianModeGuard!=INVALID_HANDLE && !GuardianHasMode(guardianRoot))return;
   GuardianInvalidate();
}
void GuardianKnownConnectorFailure()
{
   if(journalLock==INVALID_HANDLE)return;
   // A sender can acquire its Journal lock before a transient identity
   // failure. Retry Guardian setup on the timer, never from an order.
   if(guardianRoot=="" || guardianInstance=="")GuardianClientInit();
   if(guardianRoot=="" || (!journalRevoked && !journalRejected && !journalStorageFailed))return;
   GuardianPublishDenial(0);
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return;
   string mode;
   if(!GuardianReadRecord(guardianRoot+"mode",mode) || mode!="unknown")GuardianRejectAuthorization();
   FileClose(lock);
}
void GuardianClientInit()
{
   guardianChartIdentity=JournalEnabled?journalIdentity:"";
   guardianAuditRecovery="";
   guardianInspectedRoot="";
   guardianScanRoot="";guardianScanNext=1;guardianScanCount=0;
   guardianRoot=GuardianAccountRoot();guardianInstance="";guardianNextRequest=0;
   if(guardianRoot=="" || journalLock==INVALID_HANDLE)return;
   if(guardianPending.root==guardianRoot)GuardianPersistDenial();
   guardianInstance=JournalHash(TerminalInfoString(TERMINAL_DATA_PATH)+"|"+journalIdentity);
   if(!GuardianHasMode(guardianRoot) && (journalDevice!="" || GuardianHasEvidence(guardianRoot)))
   {
      // Do not replace the only surviving grant with the startup placeholder.
      GuardianPublishDenial(0);
      return;
   }
   // Reinitialization cannot restore a previous process's lease as fresh.
   int lock=GuardianLock();
   bool invalidated=lock!=INVALID_HANDLE && GuardianInvalidate();
   string mode;
   if(journalStorageFailed || (!invalidated &&
      (!GuardianReadRecord(guardianRoot+"mode",mode) || mode!="classic")))
      GuardianPublishDenial(0);
   if(lock!=INVALID_HANDLE)FileClose(lock);
}
void GuardianClientShutdown()
{
   // Fresh and zeroed MQL5 string members can be NULL with length zero.
   if(StringLen(guardianPending.root)>0 && guardianPending.root==guardianRoot && journalLock!=INVALID_HANDLE)
      GuardianPersistDenial();
   GuardianReleaseModeGuard();
   if(StringLen(guardianPending.root)==0)return;
   // Last resort on unload. Do not retain a handle beyond this instance.
   ZeroMemory(guardianPending);
   Print("Guardian: bloqueo sin persistir. Revisa el almacenamiento antes de operar.");
   if(guardianRoot=="" || guardianRoot!=GuardianAccountRoot() || journalLock==INVALID_HANDLE)return;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return;
   GuardianRejectAuthorization();FileClose(lock);
}
bool GuardianNextSequence(const string device,ulong &seq)
{
   string path=guardianRoot+"sequence-"+device,value;
   seq=0;
   if(FileIsExist(path) || FileIsExist(path+".tmp"))
      if(!GuardianReadRecord(path,value) || !JournalParseUInt(value,seq))return false;
   if(seq>=(ulong)LONG_MAX)return false;
   seq++;
   return GuardianWriteRecord(path,JournalUInt(seq));
}
bool GuardianStoreLease(const GuardianLease &lease,const string response,bool &legacyReplay)
{
   legacyReplay=false;
   string current;
   if(guardianRoot!=GuardianAccountRoot() || journalIdentity!=JournalIdentity() ||
      !GuardianCurrentDevice(current) || current!=lease.device || current!=journalDevice)return false;
   string origin=JournalHash(JournalOrigin);
   if(origin=="")return false;
   string binding=guardianRoot+"account-"+lease.device,old;
   bool bound=FileIsExist(binding) || FileIsExist(binding+".tmp");
   if(bound && (!GuardianReadRecord(binding,old) || old!=lease.account))return false;
   bool denied=GuardianDenied(guardianRoot);
   string value;
   if(denied)
   {
      string parts[];
      if(!GuardianReadRecord(guardianRoot+"denied",value))return false;
      int n=StringSplit(value,10,parts);
      if(n<2 || StringLen(parts[0])!=64 || parts[0]!=origin)return false;
      if(!(n==2 && parts[1]=="storage") && !(n==3 && JournalUuidValid(parts[1])))return false;
      // A refused event stays with its original device, even if the device
      // has since been replaced. Never overwrite another error.
      if(n==3 && parts[2]!="denied")
      {
         if(parts[2]!="server-409" && parts[2]!="server-413" && parts[2]!="server-422")return false;
         string error=guardianRoot+parts[1]+"\\audit-error",prior;
         if(FileIsExist(error) || FileIsExist(error+".tmp"))
         {
            if(!GuardianReadRecord(error,prior))return false;
            // A replay of a legacy 401 can itself return a permanent error.
            // Preserve both observations with the refused device.
            if(prior=="server-401")
            {
               if(!GuardianWriteRecord(error,prior+"\n"+parts[2]))return false;
            }
            else if(prior!=parts[2] && prior!="server-401\n"+parts[2])return false;
         }
         else if(!GuardianWriteRecord(error,parts[2]))return false;
         if(parts[1]==lease.device)return false;
      }
   }
   if(!bound && !GuardianWriteRecord(binding,lease.account))return false;
   // Older versions classified a temporary access denial as a corrupt
   // outbox. Only a fresh, identity-checked response can enable one replay.
   // Keep exposure blocked until the ACK and another valid authorization.
   string marker=guardianRoot+current+"\\audit-error",error;
   if(FileIsExist(marker) || FileIsExist(marker+".tmp"))
   {
      legacyReplay=GuardianReadRecord(marker,error) && error=="server-401";
      if(legacyReplay && denied)
      {
         // Storage-only and previous-device holds have been validated above.
         // Bind this replay to the current authenticated device so a new
         // permanent refusal can supersede its temporary hold.
         string scope=origin+"\n"+current+"\ndenied";
         if(value!=scope && !GuardianWriteRecord(guardianRoot+"denied",scope))legacyReplay=false;
      }
      return false;
   }
   // Durable protected marker precedes authorization. Never remove this marker
   // merely because the connector was disabled or a transport request failed.
   if(!GuardianWriteRecord(guardianRoot+"mode",lease.enabled?"protected":"classic"))return false;
   string record=origin+"\n"+JournalUInt(lease.issuedTick)+"\n"+
      JournalUInt(lease.issuedWall)+"\n"+JournalCompact(response);
   if(!GuardianWriteRecord(guardianRoot+"lease",record) || !JournalConfirmPolicy(lease.device,lease.sequence))return false;
   return !denied || FileDelete(guardianRoot+"denied");
}
// Only a connector-level refusal ends processing here. Guardian must
// persist its own denial on a 401, including the audit-specific evidence.
bool GuardianHandleRefusal(const int status,const ulong now,const string reply,bool &denied)
{
   if(status==401){JournalWithdraw();journalAccessHint=JournalRefusalHint(status,reply);}
   else if(JournalCredentialRefused(status,now,reply))return true;
   denied=status==401 || status==409 || status==413 || status==422;
   return false;
}
bool GuardianRefresh(const ulong now)
{
   if(journalLock==INVALID_HANDLE || guardianRoot=="" || guardianInstance=="" || journalIdentity!=JournalIdentity() ||
      !JournalEnabled || journalStorageFailed || journalToken=="" || now<guardianNextRequest)return false;
   int lock=GuardianLock();
   if(lock==INVALID_HANDLE){guardianNextRequest=now+1000;return false;}
   guardianNextRequest=now+30000;
   if(journalRevoked || journalRejected)
   {GuardianRejectAuthorization();FileClose(lock);return false;}
   ulong sequence=0;
   if(!JournalUuidValid(journalDevice) || !GuardianNextSequence(journalDevice,sequence))
   {GuardianInvalidate();FileClose(lock);return false;}
   // Release the mutex before synchronous network I/O; no order waits for HTTP.
   FileClose(lock);
   string body="{\"protocol\":1,\"instance_id\":"+JournalQuote(guardianInstance)+",\"sequence\":"+JournalUInt(sequence)+"}";
   string reply;ulong sentTick=GetTickCount64(),sentWall=(ulong)TimeGMT();
   int status=JournalHttp(JournalOrigin,"guardian/lease",journalToken,body,reply);
   bool denied=false;
   if(GuardianHandleRefusal(status,now,reply,denied))return true;
   guardianAuditRecovery="";
   GuardianLease lease;
   // The sender is the sole writer of the Journal device state. Check its
   // generation even if the Guardian mutex will not be available below.
   string current;
   if(status==200 && (!JournalPolicyMatches(reply,journalDevice,journalSession) ||
      !GuardianParseLease(reply,journalAccount,journalDevice,guardianInstance,sequence,sentTick,sentWall,lease) ||
      !GuardianCurrentDevice(current) || current!=journalDevice))
      denied=true;
   if(denied)GuardianPublishDenial(status);
   lock=GuardianLock();
   if(lock==INVALID_HANDLE)
   {
      // Even a well-formed 200 may supersede classic authority, narrow
      // existing policy or conflict with an account binding. Never keep
      // the older permission while the new response cannot be committed.
      if(status==200)
      {
         if(!denied)GuardianPublishDenial(status);
         guardianNextRequest=GetTickCount64()+1000;
      }
      return true;
   }
   if(denied){GuardianRejectAuthorization();FileClose(lock);return true;}
   if(status!=200){FileClose(lock);return true;} // TTL continues, never extended by error.
   bool legacyReplay=false;
   if(!GuardianStoreLease(lease,reply,legacyReplay))
   {
      // The old classic marker could survive a failed protected write.
      // Deny independently of that file, even during legacy reconciliation.
      GuardianPublishDenial(0);
      GuardianRejectAuthorization();
      if(legacyReplay && !journalStorageFailed)guardianAuditRecovery=lease.device;
   }
   FileClose(lock);return true;
}
// The account sender owns writes. Readers never infer a device on bad state.
bool GuardianCurrentDevice(string &device)
{
   device="";if(!JournalOriginValid(JournalOrigin))return false;
   string identity=GuardianIdentity();
   if(identity=="")return false;
   if(!JournalEnabled)
   {
      string root=GuardianAccountRoot();
      if(root=="" || !GuardianHasMode(root))return false;
   }
   string origin=JournalHash(identity+"|"+JournalOrigin),record,fields[];
   if(origin=="")return false;
   string path=JournalSyncFolder(origin)+"state";
   if(FileIsExist(path+".tmp") || !JournalReadText(path,record) || StringSplit(record,10,fields)!=8 ||
      fields[0]!=JournalHash(StringSubstr(record,65)) || !JournalUuidValid(fields[1]))return false;
   device=fields[1];return true;
}
bool GuardianAuditWaiting(const string root)
{
   return root!="" && (FileIsExist(root+"external-waiting.tmp") || FileIsExist(root+"external-waiting"));
}
// Caller holds GuardianLock. 0 classic, 1 protected, -1 blocked.
int GuardianLoad(GuardianLease &lease)
{
   string root=GuardianAccountRoot(),mode,record,fields[];
   if(root=="" || GuardianSenderBlocked(root) || GuardianDenied(root))return -1;
   if(!GuardianHasMode(root))return GuardianUnlinked(root)?0:-1;
   if(!GuardianReadRecord(root+"mode",mode))return -1;
   // A standalone chart can keep a confirmed classic configuration. An
   // online chart needs the current sender's policy, even when it is off.
   if(!JournalEnabled)return mode=="classic"?0:-1;
   if(!GuardianReadRecord(root+"lease",record) || StringSplit(record,10,fields)!=4 ||
      fields[0]=="" || fields[0]!=JournalHash(JournalOrigin))return -1;
   ulong tick=0,wall=0,seq=0;
   if(!JournalParseUInt(fields[1],tick) || !JournalParseUInt(fields[2],wall) ||
      !JournalParseUInt(JournalField(fields[3],"sequence"),seq))return -1;
   string device=JournalPlain(JournalField(fields[3],"device_id")),account="";
   string currentDevice;
   if(!JournalUuidValid(device) || !GuardianCurrentDevice(currentDevice) || currentDevice!=device ||
      FileIsExist(root+device+"\\audit-error") || FileIsExist(root+device+"\\audit-error.tmp") ||
      GuardianAuditWaiting(root+device+"\\") || !GuardianReadRecord(root+"account-"+device,account))return -1;
   string instance=JournalHash(TerminalInfoString(TERMINAL_DATA_PATH)+"|"+JournalIdentity());
   if(!GuardianParseLease(fields[3],account,device,instance,seq,tick,wall,lease))return -1;
   if(mode!=(lease.enabled?"protected":"classic") || !JournalPolicyCurrent(lease.device,lease.sequence))return -1;
   return lease.enabled?1:0;
}
#endif
