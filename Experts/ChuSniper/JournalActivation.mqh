#ifndef CSM_JOURNAL_ACTIVATION
#define CSM_JOURNAL_ACTIVATION
// A saved credential can request activation. Only a fresh server heartbeat
// permits online use. Temporary globals are scoped to this terminal session.
#define JOURNAL_EXPIRED "licencia caducada"
#define JOURNAL_REVOKED "licencia revocada"
#define JOURNAL_ARCHIVED "cuenta archivada"
#define JOURNAL_ARCHIVED_PAIR "cuenta archivada | codigo anulado"
#define JOURNAL_HISTORY_DATE "revisa la fecha inicial"
#define JOURNAL_DEVICE_REVOKED "dispositivo revocado"
#define JOURNAL_FULL "5/5 | desconecta en Journal > MT5"
#define JOURNAL_PAUSED "pausa | reconecta en Journal > MT5"
#define JOURNAL_RECONNECT "reconectando"
#define JOURNAL_UPDATE "actualiza Manager"
#define JOURNAL_IDENTITY "revisa cuenta y moneda"
#define JOURNAL_NEW_CODE "genera otro codigo"
#define JOURNAL_MISSING_CODE "falta codigo"
#define JOURNAL_PAIRING "vinculando"
#define JOURNAL_WAITING "esperando conexion"
#define JOURNAL_LICENSE "revisa licencia"
string journalPending="",journalPendingHash="",journalPendingAccount="";
string journalAccount="",journalAccessHint="";
bool journalResumePending=false,journalActivated=false;

void JournalResetActivation()
{
   journalPending=journalPendingHash=journalPendingAccount="";
   journalSession=journalAccount=journalAccessHint="";
   journalResumePending=journalActivated=false;
}
string JournalPermissionKey(const string device)
{
   if(journalRoot=="" || !JournalUuidValid(device) || StringLen(journalInstance)!=64 ||
      !JournalOriginValid(JournalOrigin))return "";
   string hash=JournalHash(journalRoot+"|"+journalInstance+"|"+JOURNAL_MANAGER_VERSION+"|"+device);
   return hash==""?"":CSM_PERMISSION+StringSubstr(hash,0,54);
}
void JournalWithdraw(const bool renewing=false)
{
   if(journalLock==INVALID_HANDLE)return;
   string key=JournalPermissionKey(journalDevice);
   if(key=="")return;
   if(!renewing)GlobalVariableDel(key+".rule");
   GlobalVariableDel(key+".ttl");GlobalVariableDel(key+".tick");GlobalVariableDel(key+".utc");
}
bool JournalPublish(const ulong ttl,const ulong tick,const ulong wall)
{
   string key=JournalPermissionKey(journalDevice);
   if(key=="" || journalLock==INVALID_HANDLE || !journalActivated || journalIdentity!=JournalIdentity() ||
      !JournalPermissionFresh(ttl,tick,wall,GetTickCount64(),(ulong)TimeGMT()))return false;
   // Publish lifetime last. An interrupted update cannot refresh a prior grant.
   // A continuous heartbeat can retain its separate Guardian confirmation.
   // Admission after a gap must first obtain a fresh policy, even for classic.
   JournalWithdraw(JournalOnlineFresh());
   return GlobalVariableTemp(key+".tick") && GlobalVariableTemp(key+".utc") && GlobalVariableTemp(key+".ttl") &&
      GlobalVariableSetOnCondition(key+".tick",(double)tick,0) &&
      GlobalVariableSetOnCondition(key+".utc",(double)wall,0) &&
      GlobalVariableSetOnCondition(key+".ttl",(double)ttl,0);
}
bool JournalOnlineFresh(const string expectedDevice="")
{
   if(!JournalEnabled || journalIdentity=="" || journalStorageFailed || journalRejected || journalRevoked ||
      journalIdentity!=JournalIdentity())return false;
   string device;
   if(!GuardianCurrentDevice(device) || (expectedDevice!="" && device!=expectedDevice))return false;
   if(journalLock!=INVALID_HANDLE && (!journalActivated || journalDevice!=device))return false;
   string key=JournalPermissionKey(device);
   double ttl=0,tick=0,utc=0,check=0;
   return key!="" && GlobalVariableGet(key+".ttl",ttl) && ttl>0 && GlobalVariableGet(key+".tick",tick) &&
      GlobalVariableGet(key+".utc",utc) && GlobalVariableGet(key+".ttl",check) && check==ttl &&
      JournalPermissionFresh((ulong)ttl,(ulong)tick,(ulong)utc,GetTickCount64(),(ulong)TimeGMT());
}
// Scoped to the same sender and device as the heartbeat. A sequence must be
// exactly representable in a terminal global. Never round a grant into another.
bool JournalConfirmPolicy(const string device,const ulong sequence)
{
   string key=JournalPermissionKey(device);
   if(key=="" || journalLock==INVALID_HANDLE || device!=journalDevice || !JournalOnlineFresh() ||
      sequence==0 || sequence>9007199254740991)return false;
   GlobalVariableDel(key+".rule");
   return GlobalVariableTemp(key+".rule") && GlobalVariableSetOnCondition(key+".rule",(double)sequence,0);
}
bool JournalPolicyCurrent(const string device,const ulong sequence)
{
   string key=JournalPermissionKey(device);
   double confirmed=0;
   return key!="" && sequence>0 && sequence<=9007199254740991 && JournalOnlineFresh(device) &&
      GlobalVariableGet(key+".rule",confirmed) && confirmed==(double)sequence;
}
bool JournalLoadPending()
{
   string path=journalRoot+"activation";
   if(FileIsExist(path+".tmp"))return false;
   if(!FileIsExist(path))return true;
   string value,fields[];
   if(!JournalReadText(path,value,512) || StringSplit(value,10,fields)!=4 ||
      fields[0]!=JournalHash(StringSubstr(value,65)) || !JournalTokenValid(fields[1]) ||
      StringLen(fields[2])!=64 || !JournalUuidValid(fields[3]))return false;
   // A crash after saving the active device and before removing the pending
   // file must never reset the cursor or the generation.
   if(journalToken==fields[1])return FileDelete(path);
   journalPending=fields[1];journalPendingHash=fields[2];journalPendingAccount=fields[3];
   return true;
}
// Only display recognized reasons. Never echo server text or credentials.
string JournalRefusalHint(const int code,const string reply)
{
   string detail=JournalPlain(JournalField(reply,"detail"));
   if(code==403 && detail=="license_expired")return JOURNAL_EXPIRED;
   if(code==403 && detail=="license_revoked")return JOURNAL_REVOKED;
   if(code==401 && detail=="account_archived")return JOURNAL_ARCHIVED;
   if(code==401 && detail=="device_revoked")return JOURNAL_DEVICE_REVOKED;
   if(code==409 && detail=="invalid_history_start")return JOURNAL_HISTORY_DATE;
   return code==403?JOURNAL_LICENSE:"";
}
bool JournalCredentialRefused(const int code,const ulong now,const string reply)
{
   if(code!=401 && code!=403 && code!=426 && code!=412 && code!=423 && code!=429)return false;
   JournalWithdraw();journalActivated=false;journalSession="";
   GuardianPublishDenial(code);
   if(code==412 || code==423 || code==429)
   {
      // Keep immutable sync and audit packets. Resume via the existing bearer.
      journalAccessHint=code==429?JOURNAL_FULL:code==423?JOURNAL_PAUSED:JOURNAL_RECONNECT;
      journalNextHttp=now+(code==412?1000:15000);
      return true;
   }
   journalAccessHint=code==426?JOURNAL_UPDATE:JournalRefusalHint(code,reply);
   JournalFailure(now,"transport");
   return true;
}
string JournalTerminalBody(const string code="")
{
   return JournalActivationBody(AccountInfoString(ACCOUNT_COMPANY),AccountInfoString(ACCOUNT_SERVER),
      JournalUInt((ulong)AccountInfoInteger(ACCOUNT_LOGIN)),AccountInfoString(ACCOUNT_CURRENCY),code);
}
bool JournalActivationFailure(const int status,const ulong now,const string reply="",const bool pairing=false)
{
   string hint=JournalRefusalHint(status,reply);
   if(pairing && hint==JOURNAL_ARCHIVED)hint=JOURNAL_ARCHIVED_PAIR;
   journalAccessHint=hint!=""?hint:status==426?JOURNAL_UPDATE:
      status==409?JOURNAL_IDENTITY:status==401 || status==422?JOURNAL_NEW_CODE:"revisa WebRequest";
   JournalFailure(now,"transport");return false;
}
bool JournalStartActivation(const ulong now)
{
   if(!JournalTokenValid(JournalPairingCode))
   {if(!journalRevoked)journalAccessHint=JOURNAL_MISSING_CODE;return false;}
   string hash=JournalHash(JournalPairingCode);
   if(hash=="" || hash==journalCodeHash)return false;
   string body=JournalTerminalBody(JournalPairingCode),reply;
   int status=JournalHttp(JournalOrigin,"activate","",body,reply);
   if(status!=200 || !JournalActivationMatches(reply,journalInstance,body) || JournalField(reply,"device_id")!="null")
      return JournalActivationFailure(status,now,reply,true);
   string token=JournalPlain(JournalField(reply,"token")),account=JournalPlain(JournalField(reply,"account_id"));
   if(!JournalTokenValid(token))return JournalActivationFailure(0,now);
   // Save the bearer *before* consuming the code. A restart can finish with
   // this file alone, whether the server already promoted the bearer or not.
   string record=token+"\n"+hash+"\n"+account,digest=JournalHash(record);
   if(digest=="" || !JournalWriteText(journalRoot+"activation",digest+"\n"+record))
   {journalStorageFailed=true;return false;}
   journalPending=token;journalPendingHash=hash;journalPendingAccount=account;
   journalResumePending=false;journalAccessHint=JOURNAL_PAIRING;JournalSuccess(now);return true;
}
bool JournalPair(const ulong now)
{
   string body=JournalTerminalBody(),reply;
   bool recover=journalResumePending;
   int status=JournalHttp(JournalOrigin,recover?"activate":"pair",journalPending,body,reply);
   if(status==401 && !recover && JournalRefusalHint(status,reply)!=JOURNAL_ARCHIVED)
   {
      // The reply may have been lost after commit. Check the same bearer on
      // the active-device route before ever requesting a replacement code.
      journalResumePending=true;JournalSuccess(now);return false;
   }
   if(recover && status==423){JournalCredentialRefused(status,now,reply);return false;}
   if(status!=(recover?200:201))return JournalActivationFailure(status,now,reply,!recover);
   string device=JournalPlain(JournalField(reply,"device_id")),start=JournalPlain(JournalField(reply,"history_start"));
   string session=JournalPlain(JournalField(reply,"session_id"));
   if(!JournalActivationMatches(reply,journalInstance,body) || !JournalUuidValid(device) || !JournalUuidValid(session) ||
      JournalPlain(JournalField(reply,"account_id"))!=journalPendingAccount || StringLen(start)!=10)
      return JournalActivationFailure(0,now);
   StringReplace(start,"-",".");long basis=(long)StringToTime(start+" 00:00:00");
   if(basis<=86400)return JournalActivationFailure(0,now);
   JournalWithdraw();
   journalAccount=journalPendingAccount;journalDevice=device;journalToken=journalPending;
   journalCodeHash=journalPendingHash;journalVersion=0;
   // Neither a new link nor a new device inherits a classic confirmation.
   GuardianPublishDenial(0);
   journalHistoryStart=basis-86400;journalCursor=journalHistoryStart;journalAuditCursor=journalHistoryStart;
   if(!JournalSaveState() || !JournalLoadQueue() || !FileDelete(journalRoot+"activation"))
   {journalStorageFailed=true;return false;}
   journalPending=journalPendingHash=journalPendingAccount="";
   journalRevoked=false;journalRejected=false;journalAuditIncomplete=false;journalError="";journalWindowStart=0;journalLivePhase=0;
   journalHeartbeatAt=0;journalSnapshotAt=0;journalLiveAt=0;journalAuditAt=0;
   journalSession=session;journalActivated=true;journalAccessHint=JOURNAL_WAITING;
   JournalSuccess(now);Print("Journal: device paired; clear pairing code from EA inputs");return true;
}
bool JournalResume(const ulong now)
{
   string body=JournalTerminalBody(),reply;
   int status=JournalHttp(JournalOrigin,"activate",journalToken,body,reply);
   if(JournalCredentialRefused(status,now,reply))return false;
   string session=JournalPlain(JournalField(reply,"session_id"));
   if(status!=200 || !JournalActivationMatches(reply,journalInstance,body) || !JournalUuidValid(session) ||
      JournalPlain(JournalField(reply,"device_id"))!=journalDevice)
      return JournalActivationFailure(status,now,reply);
   journalAccount=JournalPlain(JournalField(reply,"account_id"));
   journalSession=session;journalActivated=true;journalHeartbeatAt=0;journalAccessHint=JOURNAL_WAITING;
   JournalSuccess(now);return true;
}
#endif
