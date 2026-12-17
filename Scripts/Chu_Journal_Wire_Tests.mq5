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
   Print("Journal wire fixtures: failures=",failures);
}
