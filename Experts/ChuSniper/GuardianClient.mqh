#ifndef CSM_GUARDIAN_CLIENT
#define CSM_GUARDIAN_CLIENT
#include "GuardianLease.mqh"
// Only the existing sender may request authorization. Every chart reads the
// same account-scoped, checksummed state while holding the Guardian mutex.
string guardianRoot="",guardianInstance="";
ulong guardianNextRequest=0;
int GuardianLock()
{
   string root=GuardianAccountRoot();
   if(root=="")return INVALID_HANDLE;
   return FileOpen(root+"mutex",FILE_READ|FILE_WRITE|FILE_BIN);
}
bool GuardianInvalidate()
{
   return GuardianWriteRecord(guardianRoot+"lease","invalid");
}
void GuardianRejectAuthorization()
{
   // A negative response can indicate that protection was activated elsewhere.
   // Never leave a stale classic confirmation as an escape hatch.
   GuardianWriteRecord(guardianRoot+"mode","unknown");GuardianInvalidate();
}
void GuardianKnownConnectorFailure()
{
   if(journalLock==INVALID_HANDLE || guardianRoot=="" || (!journalRevoked && !journalRejected && !journalStorageFailed))return;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return;
   string mode;
   if(!GuardianReadRecord(guardianRoot+"mode",mode) || mode!="unknown")GuardianRejectAuthorization();
   FileClose(lock);
}
void GuardianClientInit()
{
   guardianRoot=GuardianAccountRoot();guardianNextRequest=0;
   if(guardianRoot=="" || journalLock==INVALID_HANDLE)return;
   guardianInstance=JournalHash(TerminalInfoString(TERMINAL_DATA_PATH)+"|"+JournalIdentity());
   int lock=GuardianLock();
   if(lock==INVALID_HANDLE)return;
   // Reinitialization cannot restore a previous process's lease as fresh.
   GuardianInvalidate();FileClose(lock);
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
bool GuardianStoreLease(const GuardianLease &lease,const string response)
{
   string binding=guardianRoot+"account-"+lease.device,old;
   if(FileIsExist(binding) || FileIsExist(binding+".tmp"))
   {
      if(!GuardianReadRecord(binding,old) || old!=lease.account)return false;
   }
   else if(!GuardianWriteRecord(binding,lease.account))return false;
   // Durable protected marker precedes authorization. Never remove this marker
   // merely because the connector was disabled or a transport request failed.
   if(!GuardianWriteRecord(guardianRoot+"mode",lease.enabled?"protected":"classic"))return false;
   string record=JournalHash(JournalOrigin)+"\n"+JournalUInt(lease.issuedTick)+"\n"+
      JournalUInt(lease.issuedWall)+"\n"+JournalCompact(response);
   return GuardianWriteRecord(guardianRoot+"lease",record);
}
bool GuardianRefresh(const ulong now)
{
   if(journalLock==INVALID_HANDLE || guardianRoot=="" || guardianInstance=="" || journalIdentity!=JournalIdentity() ||
      !JournalEnabled || journalStorageFailed || journalToken=="" || now<guardianNextRequest)return false;
   guardianNextRequest=now+30000;
   int lock=GuardianLock();if(lock==INVALID_HANDLE)return false;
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
   lock=GuardianLock();if(lock==INVALID_HANDLE)return true;
   if(status==401 || status==409 || status==422)
   {GuardianRejectAuthorization();if(status==401)journalRevoked=true;FileClose(lock);return true;}
   if(status!=200){FileClose(lock);return true;} // TTL continues, never extended by error.
   string account=JournalPlain(JournalField(reply,"account_id"));GuardianLease lease;
   if(!GuardianParseLease(reply,account,journalDevice,guardianInstance,sequence,sentTick,sentWall,lease) ||
      !GuardianStoreLease(lease,reply))GuardianRejectAuthorization();
   FileClose(lock);return true;
}
// Caller holds GuardianLock. Unknown/corrupted cache is never a classic grant.
// 0 classic, 1 protected, -1 blocked. No network, no trading calls.
bool GuardianCurrentDevice(string &device)
{
   device="";if(!JournalOriginValid(JournalOrigin))return false;
   string origin=JournalHash(JournalIdentity()+"|"+JournalOrigin),record,fields[];
   if(!JournalReadText("CSJ\\sync-"+origin+"\\state",record) || StringSplit(record,10,fields)!=8 ||
      fields[0]!=JournalHash(StringSubstr(record,65)) || !JournalUuidValid(fields[1]))return false;
   device=fields[1];return true;
}
int GuardianLoad(GuardianLease &lease)
{
   string root=GuardianAccountRoot(),mode,record,fields[];
   if(root=="")return -1;
   bool marker=FileIsExist(root+"mode") || FileIsExist(root+"mode.tmp");
   if(!marker && !JournalEnabled)return 0;
   if(marker && !GuardianReadRecord(root+"mode",mode))return -1;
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
