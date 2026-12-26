#ifndef CSM_GUARDIAN_LEASE
#define CSM_GUARDIAN_LEASE
#include "GuardianRules.mqh"
// Include after JournalConnector. Cached data is bound to the exact account,
// origin and terminal instance; callers must hold the account mutex to write.
struct GuardianLease
{
   bool enabled;
   string account,device,instance,rules;
   ulong sequence,policy,ttl,issuedTick,issuedWall,issuedServer,expiresServer;
   int firstIssueMillis;
};
bool GuardianLeaseFresh(const GuardianLease &lease,const ulong tick,const ulong wall)
{
   ulong ttl=lease.ttl,issuedTick=lease.issuedTick,issuedWall=lease.issuedWall;
   if(ttl==0 || ttl>900 || tick<issuedTick || wall<issuedWall)return false;
   if(tick-issuedTick>=ttl*1000 || wall-issuedWall>=ttl)return false;
   return true;
}
// Journal folds the server name and accepts case variants of the broker at
// pairing. Match ASCII case only. Other characters must still agree exactly.
bool GuardianLabelMatches(const string wire,const string terminal)
{
   if(StringLen(terminal)==0 || StringLen(wire)==0)return false;
   string expected=JournalQuote(terminal);
   if(expected=="null" || StringLen(wire)!=StringLen(expected))return false;
   for(int i=0;i<StringLen(expected);i++)
   {
      ushort a=StringGetCharacter(expected,i),b=StringGetCharacter(wire,i);
      if(a>='A' && a<='Z')a+=32;
      if(b>='A' && b<='Z')b+=32;
      if(a!=b)return false;
   }
   return true;
}
// The issuer writes UTC seconds, adding exactly six digits for nonzero
// microseconds. A broker deal has only millisecond precision. Round the
// lower bound up. Without a matching timestamp skip the issue second.
int GuardianFirstIssueMillis(const ulong epoch,const string instant)
{
   if(epoch>(ulong)LONG_MAX/1000 || StringLen(instant)<20)return 1000;
   string second=StringSubstr(JournalPlain(JournalIso((long)epoch*1000)),0,19);
   if(StringLen(second)!=19)return 1000;
   if(instant==second+"Z")return 0;
   ulong micros=0;
   if(StringLen(instant)!=27 || StringSubstr(instant,0,20)!=second+"." || StringSubstr(instant,26)!="Z" ||
      !JournalParseUInt(StringSubstr(instant,20,6),micros) || micros==0)return 1000;
   return (int)((micros+999)/1000);
}
bool GuardianParseLease(const string json,const string account,const string device,const string instance,
                       const ulong sequence,const ulong requestTick,const ulong requestWall,GuardianLease &out)
{
   if(JournalField(json,"protocol")!="1" || !JournalUuidValid(account) || !JournalUuidValid(device) ||
      JournalPlain(JournalField(json,"account_id"))!=account || JournalPlain(JournalField(json,"device_id"))!=device ||
      JournalPlain(JournalField(json,"instance_id"))!=instance || instance=="")return false;
   string broker=JournalField(json,"broker_account");
   if(!GuardianLabelMatches(JournalField(broker,"broker"),AccountInfoString(ACCOUNT_COMPANY)) ||
      !GuardianLabelMatches(JournalField(broker,"server"),AccountInfoString(ACCOUNT_SERVER)) ||
      JournalField(broker,"login")!=JournalQuote(JournalUInt((ulong)AccountInfoInteger(ACCOUNT_LOGIN))) ||
      JournalField(broker,"currency")!=JournalQuote(AccountInfoString(ACCOUNT_CURRENCY)))return false;
   ulong seq=0,policy=0,ttl=0,issued=0,expires=0;
   if(!JournalParseUInt(JournalField(json,"sequence"),seq) || seq!=sequence || seq==0 ||
      !JournalParseUInt(JournalField(json,"policy_version"),policy) || policy>2147483647 ||
      !JournalParseUInt(JournalField(json,"ttl_seconds"),ttl) ||
      !JournalParseUInt(JournalPlain(JournalField(json,"issued_epoch")),issued) ||
      MathAbs((double)requestWall-(double)issued)>5.0)return false; // unknown UTC clock
   string enabled=JournalField(json,"enabled"),rules=JournalField(json,"rules");
   string items[];
   if(!GuardianArray(rules,items))return false;
   if(enabled=="true")
   {
      if(policy==0 || ttl==0 || ttl>900 || !JournalParseUInt(JournalPlain(JournalField(json,"expires_epoch")),expires) ||
         expires<=issued || expires-issued>900 || ttl>expires-issued)return false;
   }
   else if(enabled=="false")
   {
      if(ttl!=0 || JournalField(json,"expires_epoch")!="null" || ArraySize(items)!=0)return false;
      // A classic confirmation also requires periodic refresh on linked charts.
      ttl=900;
   }
   else return false;
   out.enabled=enabled=="true";out.account=account;out.device=device;out.instance=instance;
   out.rules=rules;out.sequence=seq;out.policy=policy;out.ttl=ttl;
   // Start at request transmission, never receipt (network delay cannot extend lease).
   out.issuedTick=requestTick;out.issuedWall=requestWall;out.issuedServer=issued;out.expiresServer=expires;
   out.firstIssueMillis=GuardianFirstIssueMillis(issued,JournalPlain(JournalField(json,"issued_at")));
   return GuardianLeaseFresh(out,GetTickCount64(),(ulong)TimeGMT());
}
// A chart, including a non-sender, keeps one identity until account
// reinitialization. An interruption must not redirect an in-flight attempt.
string guardianChartIdentity="";
string GuardianIdentity()
{
   // An enabled peer may use a shared grant only after its own Journal
   // startup established where to record the account's order mappings.
   if(JournalEnabled && (journalIdentity=="" || journalIdeaRoot==""))return "";
   string identity=JournalIdentity();
   if(identity=="" || (journalLock!=INVALID_HANDLE && identity!=journalIdentity))return "";
   if(guardianChartIdentity=="")guardianChartIdentity=identity;
   return guardianChartIdentity==identity?identity:"";
}
string GuardianAccountRoot()
{
   string identity=GuardianIdentity();
   if(identity=="")return "";
   return "CSJ\\acct-"+identity+"\\guardian\\";
}
// Checksum detects interrupted/corrupted local data, not malicious tampering.
bool GuardianWriteRecord(const string path,const string value)
{
   string digest=JournalHash(value);return digest!="" && JournalWriteText(path,digest+"\n"+value);
}
bool GuardianReadRecord(const string path,string &value)
{
   string data;value="";
   if(FileIsExist(path+".tmp") || !JournalReadText(path,data,128*1024) || StringLen(data)<65 || StringGetCharacter(data,64)!=10)return false;
   value=StringSubstr(data,65);return StringSubstr(data,0,64)==JournalHash(value);
}
#endif
