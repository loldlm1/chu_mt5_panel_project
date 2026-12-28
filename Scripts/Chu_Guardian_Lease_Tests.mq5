#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianClient.mqh"

// No WebRequest, file writes or trades. Demo identity stays in memory.
bool AcceptsIdentity(const string broker,const string server,const string login,const string currency,
                     const string suffix="",const int expectedMillis=1000)
{
   string account="11111111-1111-1111-1111-111111111111",device="22222222-2222-2222-2222-222222222222";
   ulong now=(ulong)TimeGMT();
   string second=StringSubstr(JournalPlain(JournalIso((long)now*1000)),0,19);
   string precise=suffix==""?"":"\"issued_at\":"+JournalQuote(second+suffix)+",";
   string reply="{\"protocol\":1,\"account_id\":"+JournalQuote(account)+",\"device_id\":"+JournalQuote(device)+
      ",\"instance_id\":\"fixture\",\"sequence\":1,\"policy_version\":1,\"enabled\":true,\"rules\":[],\"ttl_seconds\":60,"+
      precise+"\"issued_epoch\":"+JournalQuote(JournalUInt(now))+",\"expires_epoch\":"+JournalQuote(JournalUInt(now+60))+
      ",\"broker_account\":{\"broker\":"+JournalQuote(broker)+",\"server\":"+JournalQuote(server)+
      ",\"login\":"+JournalQuote(login)+",\"currency\":"+JournalQuote(currency)+"}}";
   GuardianLease lease;
   return GuardianParseLease(reply,account,device,"fixture",1,GetTickCount64(),now,lease) &&
          lease.firstIssueMillis==expectedMillis;
}
string AlternateCase(string label)
{
   for(int i=0;i<StringLen(label);i++)
   {
      ushort ch=StringGetCharacter(label,i);
      if(ch>='A' && ch<='Z')StringSetCharacter(label,i,(ushort)(ch+32));
      else if(ch>='a' && ch<='z')StringSetCharacter(label,i,(ushort)(ch-32));
   }
   return label;
}
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED))
   {
      Print("SKIP Guardian lease: requires a connected hedging demo account");
      return;
   }
   string broker=AccountInfoString(ACCOUNT_COMPANY),server=AccountInfoString(ACCOUNT_SERVER);
   string login=JournalUInt((ulong)AccountInfoInteger(ACCOUNT_LOGIN)),currency=AccountInfoString(ACCOUNT_CURRENCY);
   int failures=0;
   if(!AcceptsIdentity(broker,server,login,currency)){Print("FAIL exact identity");failures++;}
   if(!AcceptsIdentity(broker,server,login,currency,"Z",0) ||
      !AcceptsIdentity(broker,server,login,currency,".500000Z",500) ||
      !AcceptsIdentity(broker,server,login,currency,".500001Z",501) ||
      !AcceptsIdentity(broker,server,login,currency,".999999Z",1000) ||
      !AcceptsIdentity(broker,server,login,currency,".500Z",1000) ||
      !AcceptsIdentity(broker,server,login,currency,".5x0000Z",1000))
   {Print("FAIL issue timestamp precision");failures++;}
   else Print("PASS issue second, exact milliseconds and conservative uncertainty");
   if(!GuardianLabelMatches(JournalQuote("demo-1"),"DeMo-1") ||
      GuardianLabelMatches(JournalQuote("D\x00E9mo"),"D\x00C9mo"))
   {Print("FAIL ASCII scope");failures++;}
   if(!AcceptsIdentity(broker,AlternateCase(server),login,currency)){Print("FAIL server casing");failures++;}
   if(!AcceptsIdentity(AlternateCase(broker),server,login,currency)){Print("FAIL broker casing");failures++;}
   string otherServer=(StringSubstr(server,0,1)=="a" || StringSubstr(server,0,1)=="A"?"b":"a")+StringSubstr(server,1);
   if(AcceptsIdentity(broker+"X",server,login,currency) || AcceptsIdentity(broker,otherServer,login,currency) ||
      AcceptsIdentity(broker,server,"0",currency) || AcceptsIdentity(broker,server,login,currency=="USD"?"EUR":"USD"))
   {Print("FAIL mismatched identity accepted");failures++;}
   Print("Guardian lease fixture failures: ",failures);
}
