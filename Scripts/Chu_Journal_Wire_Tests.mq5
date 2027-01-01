#property strict
// Deferred terminal fixture. No HTTP, account or trading access.
#include "../Experts/ChuSniper/JournalWire.mqh"
int failures=0;
void Check(const bool ok,const string label)
{
   if(!ok){failures++;Print("FAIL ",label);}
}
void OnStart()
{
   ulong value=0;
   Check(JournalUInt(ULONG_MAX)=="18446744073709551615","uint64");
   Check(JournalParseUInt("18446744073709551615",value) && value==ULONG_MAX,"uint64 parse");
   Check(!JournalParseUInt("18446744073709551616",value),"overflow");
   Check(JournalQuote("a\"b\\c\n")=="\"a\\\"b\\\\c\\u000a\"","JSON escape");
   Check(JournalDecimal(-0.25)=="\"-0.25000000\"","signed exact decimal");
   Check(JournalBrokerTime(1767225600000,10000,0,0)==
      "{\"server_ms\":\"1767225600000\",\"utc\":null,\"offset_minutes\":null}","unknown offset");
   Check(JournalBrokerTime(1767225600000,60,D'2025.12.31',D'2026.01.02')==
      "{\"server_ms\":\"1767225600000\",\"utc\":\"2025-12-31T23:00:00.000Z\",\"offset_minutes\":60}","confirmed interval");
   Check(JournalAckMatches("{\"protocol\":1,\"ack\":[\"e-1\"],\"checkpoint\":null}","[\"e-1\"]","null",false),"event ACK");
   Check(!JournalAckMatches("{\"protocol\":1,\"ack\":[\"e-2\"],\"checkpoint\":null}","[\"e-1\"]","null",false),"wrong ACK");
   Check(!JournalAckMatches("{\"protocol\":1,\"ack\":[\"e-1\"]}","[\"e-1\"]","null",false),"missing checkpoint");
   Check(JournalAckMatches("{\"ack\":[\"e-1\"],\"protocol\":1}","[\"e-1\"]","null",true),"snapshot ACK");
   Check(!JournalOriginValid("http://example.invalid") && !JournalOriginValid("https://user@example.invalid"),"HTTPS only");
   Check(!JournalOriginValid("https://unrelated.invalid") && JournalOriginValid(JOURNAL_TRUSTED_ORIGIN),"compiled origin");
#ifdef CHU_JOURNAL_QA
   Check(JournalOriginValid("https://127.0.0.1:18443") && !JournalOriginValid("https://sniperjournal.duckdns.org"),
         "QA profile allows loopback only");
#else
#ifdef CHU_JOURNAL_DEPLOYMENT_ORIGIN
   Check(JournalOriginValid(CHU_JOURNAL_DEPLOYMENT_ORIGIN) && !JournalOriginValid("https://127.0.0.1:18443"),
         "continuing deployment keeps its original exact HTTPS origin");
#else
   Check(JournalOriginValid("https://sniperjournal.duckdns.org") && !JournalOriginValid("https://127.0.0.1:18443"),
         "standard profile allows production only");
#endif
#endif
   string instance;StringInit(instance,64,'a');
   string id=JournalActivationBody("Synthetic","Demo-1","123456","USD","");
   Check(id=="{\"broker\":\"Synthetic\",\"server\":\"Demo-1\",\"login\":\"123456\",\"currency\":\"USD\",\"protocol\":1,\"terminal\":\"Chu Sniper Manager\"}","activation body");
   string reply="{\"protocol\":1,\"manager\":\"0.21.0\",\"instance_id\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"account_id\":\"11111111-1111-1111-1111-111111111111\",\"device_id\":null,\"history_start\":\"2026-01-01\",\"license_seconds\":120,\"broker\":\"Synthetic\",\"server\":\"Demo-1\",\"login\":\"123456\",\"currency\":\"USD\",\"token\":\"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\"}";
   Check(JournalActivationMatches(reply,instance,id),"licensed terminal");
   string expired=reply,overlong=reply;
   StringReplace(expired,"\"license_seconds\":120","\"license_seconds\":0");
   StringReplace(overlong,"\"license_seconds\":120","\"license_seconds\":121");
   Check(!JournalActivationMatches(expired,instance,id) && !JournalActivationMatches(overlong,instance,id),
         "activation requires a positive license lifetime of at most 120 seconds");
   string padded=JournalActivationBody(" Synthetic "," Demo-1 ","123456","USD","");
   Check(padded==id && JournalActivationMatches(reply,instance,padded),"trimmed terminal labels on activation and resume");
   Check(GuardianLabelMatches(JournalQuote("Synthetic")," Synthetic ") &&
         GuardianLabelMatches(JournalQuote("Demo-1"),"\tDemo-1\x00a0"),"trimmed Guardian labels");
   Check(!GuardianLabelMatches(JournalQuote("Demo-1 "),"Demo-1") &&
         !GuardianLabelMatches(JournalQuote("Demo-1"),"Demo -1") &&
         !GuardianLabelMatches(JournalQuote(""),"   "),"wire labels and interior spaces stay strict");
   Check(!JournalActivationMatches(reply,instance,JournalActivationBody("Synthetic","Demo-1","123456 ","USD","")) &&
         !JournalActivationMatches(reply,instance,JournalActivationBody("Synthetic","Demo-1","123456"," USD","")),
         "login and currency never trim");
   string accented=reply;
   StringReplace(accented,"Demo-1","MÉXICO-1");
   StringReplace(accented,"Synthetic","BRÓKER");
   Check(JournalActivationMatches(accented,instance,JournalActivationBody("BRÓKER","MÉXICO-1","123456","USD","")),
         "verified terminal spelling");
   Check(!JournalActivationMatches(accented,instance,JournalActivationBody("BRÓKER","MEXICO-1","123456","USD","")),
         "server accent is significant");
   Check(!JournalActivationMatches(reply,instance,JournalActivationBody("Synthetic","Demo-2","123456","USD","")),
         "wrong server");
   Check(!JournalActivationMatches(reply,instance,JournalActivationBody("Other","Demo-1","123456","USD","")),
         "wrong broker");
   Check(!JournalActivationMatches(reply,instance,JournalActivationBody("Synthetic","Demo-1","123456","EUR","")),
         "wrong currency");
   Check(!JournalActivationMatches(reply,"other",id),"wrong terminal");
   StringReplace(reply,"0.21.0","0.20.2");
   Check(!JournalActivationMatches(reply,instance,id),"wrong version");
   Check(JournalPermissionFresh(120,100,100,120099,219) &&
         !JournalPermissionFresh(120,100,100,120100,219) && !JournalPermissionFresh(120,100,100,120099,220) &&
         !JournalPermissionFresh(120,100,100,99,101),"exclusive lifetime from request start");
   string session="22222222-2222-4222-8222-222222222222";
   string beat="{\"protocol\":1,\"ok\":true,\"session_id\":\"22222222-2222-4222-8222-222222222222\",\"license_seconds\":120}";
   Check(JournalHeartbeatMatches(beat,session,value) && value==120,"admitted session");
   expired=overlong=beat;
   StringReplace(expired,"\"license_seconds\":120","\"license_seconds\":0");
   StringReplace(overlong,"\"license_seconds\":120","\"license_seconds\":121");
   Check(!JournalHeartbeatMatches(expired,session,value) && !JournalHeartbeatMatches(overlong,session,value),
         "heartbeat requires a positive license lifetime of at most 120 seconds");
   Check(!JournalHeartbeatMatches(beat,"33333333-3333-4333-8333-333333333333",value),"late heartbeat");
   Check(!JournalHeartbeatMatches(beat,"",value),"missing session");
   Check(!JournalHeartbeatMatches(reply,session,value),"activation is not admission");
   string grant="{\"device_id\":\"00000000-0000-0000-0000-000000000001\",\"connection_revision\":\"aeddd6794c38672b14b212ebf4450a1f4ec86d3851b05a9f9d5342d5318b4c47\"}";
   string device=JournalPlain(JournalField(grant,"device_id"));
   Check(JournalPolicyMatches(grant,device,session),"Guardian policy in this session");
   Check(!JournalPolicyMatches(grant,device,"33333333-3333-4333-8333-333333333333"),"late Guardian reply");
   Check(!JournalPolicyMatches(beat,device,session),"heartbeat is not Guardian confirmation");
   Print("Journal wire fixtures: failures=",failures);
}
