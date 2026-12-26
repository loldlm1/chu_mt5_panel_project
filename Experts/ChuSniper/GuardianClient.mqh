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
string guardianPendingRoot="",guardianPendingDenial="",guardianPreviousDenial="";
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
   return journalLock!=INVALID_HANDLE && root==guardianRoot &&
          (journalRevoked || journalRejected || journalStorageFailed || guardianPendingRoot==root);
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
      if(JournalOriginValid(JournalOrigin))
      {
         string identity=JournalIdentity();
         if(identity=="")return true;
         string scope=JournalHash(identity+"|"+JournalOrigin);
         if(scope=="")return true;
         guardianStatePath="CSJ\\sync-"+scope+"\\state";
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
   string path=guardianPendingRoot+"denied",prior="";
   bool readable=!FileIsExist(path+".tmp") && (!FileIsExist(path) || GuardianReadRecord(path,prior));
   // A previous write may have succeeded but failed its readback. Never
   // overwrite a different or unreadable record when retrying.
   if(!readable || (prior!=guardianPendingDenial &&
      (prior!=guardianPreviousDenial || !GuardianWriteRecord(path,guardianPendingDenial))))
   {
      if(guardianModeGuard==INVALID_HANDLE)
      {
         string record=GuardianHasMode(guardianPendingRoot)?"mode":"lease";
         guardianModeGuard=FileOpen(guardianPendingRoot+record,FILE_READ|FILE_BIN);
      }
      if(!journalStorageFailed)Print("Guardian: no se pudo guardar el bloqueo. Revisa el almacenamiento.");
      journalStorageFailed=true;
      return;
   }
   GuardianReleaseModeGuard();
   guardianPendingRoot="";guardianPendingDenial="";guardianPreviousDenial="";
}
void GuardianPublishDenial(const int status,const bool audit=false)
{
   guardianAuditRecovery="";
   if(status==401)journalRevoked=true;
   if(guardianRoot=="")return;
   if(guardianPendingRoot==guardianRoot){GuardianPersistDenial();return;}
   bool noDevice=!JournalUuidValid(journalDevice);
   if(noDevice && !journalStorageFailed)return;
   string reason=audit && status!=401?"server-"+IntegerToString(status):"denied";
   string path=guardianRoot+"denied",origin=JournalHash(JournalOrigin);
   string scope=origin+"\n"+journalDevice+"\n";
   string prior="";
   if(GuardianDenied(guardianRoot))
   {
      // Only a stronger, same-scope refusal may replace a temporary one.
      if(reason=="denied" || !GuardianReadRecord(path,prior) || prior!=scope+"denied")return;
   }
   guardianPreviousDenial=prior;
   // Unreadable state cannot supply a trusted device. Keep only the account
   // and origin scope until a valid binding is read again.
   guardianPendingRoot=guardianRoot;
   guardianPendingDenial=noDevice?origin+"\nstorage":scope+reason;
   GuardianPersistDenial();
}
int GuardianLock()
{
   string root=GuardianAccountRoot();
   if(root=="")return INVALID_HANDLE;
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
   if(guardianPendingRoot!=guardianRoot)GuardianWriteRecord(guardianRoot+"mode","unknown");
   else if(guardianModeGuard!=INVALID_HANDLE && !GuardianHasMode(guardianRoot))return;
   GuardianInvalidate();
}
void GuardianKnownConnectorFailure()
{
   if(journalLock==INVALID_HANDLE || guardianRoot=="" || (!journalRevoked && !journalRejected && !journalStorageFailed))return;
   GuardianPublishDenial(0);
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return;
   string mode;
   if(!GuardianReadRecord(guardianRoot+"mode",mode) || mode!="unknown")GuardianRejectAuthorization();
   FileClose(lock);
}
void GuardianClientInit()
{
   guardianAuditRecovery="";
   guardianInspectedRoot="";
   guardianScanRoot="";guardianScanNext=1;guardianScanCount=0;
   guardianRoot=GuardianAccountRoot();guardianNextRequest=0;
   if(guardianRoot=="" || journalLock==INVALID_HANDLE)return;
   if(guardianPendingRoot==guardianRoot)GuardianPersistDenial();
   guardianInstance=JournalHash(TerminalInfoString(TERMINAL_DATA_PATH)+"|"+JournalIdentity());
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
   if(guardianPendingRoot!="" && guardianPendingRoot==guardianRoot && journalLock!=INVALID_HANDLE)
      GuardianPersistDenial();
   GuardianReleaseModeGuard();
   if(guardianPendingRoot=="")return;
   // Last resort on unload. Do not retain a handle beyond this instance.
   guardianPendingRoot="";guardianPendingDenial="";guardianPreviousDenial="";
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
      if(n<2 || StringLen(parts[0])!=64 || parts[0]!=JournalHash(JournalOrigin))return false;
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
         string scope=JournalHash(JournalOrigin)+"\n"+current+"\ndenied";
         if(value!=scope && !GuardianWriteRecord(guardianRoot+"denied",scope))legacyReplay=false;
      }
      return false;
   }
   // Durable protected marker precedes authorization. Never remove this marker
   // merely because the connector was disabled or a transport request failed.
   if(!GuardianWriteRecord(guardianRoot+"mode",lease.enabled?"protected":"classic"))return false;
   string record=JournalHash(JournalOrigin)+"\n"+JournalUInt(lease.issuedTick)+"\n"+
      JournalUInt(lease.issuedWall)+"\n"+JournalCompact(response);
   if(!GuardianWriteRecord(guardianRoot+"lease",record))return false;
   return !denied || FileDelete(guardianRoot+"denied");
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
   guardianAuditRecovery="";
   string account=JournalPlain(JournalField(reply,"account_id"));GuardianLease lease;
   bool denied=status==401 || status==409 || status==413 || status==422;
   // The sender is the sole writer of the Journal device state. Check its
   // generation even if the Guardian mutex will not be available below.
   string current;
   if(status==200 && (!GuardianParseLease(reply,account,journalDevice,guardianInstance,sequence,sentTick,sentWall,lease) ||
      !GuardianCurrentDevice(current) || current!=journalDevice))
      denied=true;
   if(denied)GuardianPublishDenial(status);
   lock=GuardianLock();
   if(lock==INVALID_HANDLE)
   {
      // Even a well-formed 200 may supersede classic authority, narrow
      // existing policy or conflict with an account binding. Never keep
      // the older permission while the new response cannot be committed.
      if(status==200 && !denied)
      {
         GuardianPublishDenial(status);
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
   string identity=JournalIdentity();
   if(identity=="")return false;
   if(!JournalEnabled)
   {
      string root=GuardianAccountRoot();
      if(root=="" || !GuardianHasMode(root))return false;
   }
   string origin=JournalHash(identity+"|"+JournalOrigin),record,fields[];
   if(origin=="")return false;
   string path="CSJ\\sync-"+origin+"\\state";
   if(FileIsExist(path+".tmp") || !JournalReadText(path,record) || StringSplit(record,10,fields)!=8 ||
      fields[0]!=JournalHash(StringSubstr(record,65)) || !JournalUuidValid(fields[1]))return false;
   device=fields[1];return true;
}
// Caller holds GuardianLock. 0 classic, 1 protected, -1 blocked.
int GuardianLoad(GuardianLease &lease)
{
   string root=GuardianAccountRoot(),mode,record,fields[];
   if(root=="" || GuardianSenderBlocked(root) || GuardianDenied(root))return -1;
   if(!GuardianHasMode(root))return GuardianUnlinked(root)?0:-1;
   if(!GuardianReadRecord(root+"mode",mode))return -1;
   if(mode=="classic")return 0; // confirmed classic does not depend on network availability
   if(!JournalEnabled)return -1;
   if(!GuardianReadRecord(root+"lease",record) || StringSplit(record,10,fields)!=4 ||
      fields[0]!=JournalHash(JournalOrigin))return -1;
   ulong tick=0,wall=0,seq=0;
   if(!JournalParseUInt(fields[1],tick) || !JournalParseUInt(fields[2],wall) ||
      !JournalParseUInt(JournalField(fields[3],"sequence"),seq))return -1;
   string device=JournalPlain(JournalField(fields[3],"device_id")),account="";
   string currentDevice;
   if(!JournalUuidValid(device) || !GuardianCurrentDevice(currentDevice) || currentDevice!=device ||
      FileIsExist(root+device+"\\audit-error") || FileIsExist(root+device+"\\audit-error.tmp") ||
      !GuardianReadRecord(root+"account-"+device,account))return -1;
   string instance=JournalHash(TerminalInfoString(TERMINAL_DATA_PATH)+"|"+JournalIdentity());
   if(!GuardianParseLease(fields[3],account,device,instance,seq,tick,wall,lease))return -1;
   if(mode!=(lease.enabled?"protected":"classic"))return -1;
   return lease.enabled?1:0;
}
#endif
