#property strict
#include "../Experts/ChuSniper/GuardianRules.mqh"
void OnStart()
{
   int failed=0; GuardianFact facts[];
   ArrayResize(facts,0);
   if(GuardianEvaluate("[]",facts,true,true,"EURUSD")!="allowed") {failed++;Print("FAIL empty");}
   ArrayResize(facts,0);
   if(GuardianEvaluate("[]",facts,true,false,"EURUSD")!="stop") {failed++;Print("FAIL no_stop");}
   ArrayResize(facts,0);
   if(GuardianEvaluate("[]",facts,false,true,"EURUSD")!="unknown") {failed++;Print("FAIL unknown");}
   ArrayResize(facts,0);
   if(GuardianEvaluate("[{\"id\":\"1:plan:window\",\"code\":\"window\",\"satisfied\":false}]",facts,true,true,"EURUSD")!="window") {failed++;Print("FAIL window");}
   ArrayResize(facts,0);
   if(GuardianEvaluate("[{\"id\":\"1:plan:funding\",\"code\":\"funding\",\"satisfied\":null}]",facts,true,true,"EURUSD")!="unknown") {failed++;Print("FAIL funding");}
   ArrayResize(facts,0);
   if(GuardianEvaluate("[{\"id\":\"1:plan:symbol\",\"code\":\"symbol\",\"symbols\":[\"GBPUSD\"]}]",facts,true,true,"EURUSD")!="symbol") {failed++;Print("FAIL symbol");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:idea_risk";
   facts[0].projectedKnown=true; facts[0].projected=100;
   if(GuardianEvaluate("[{\"id\":\"1:plan:idea_risk\",\"code\":\"idea_risk\",\"unit\":\"account_currency\",\"limit\":\"100\"}]",facts,true,true,"EURUSD")!="allowed") {failed++;Print("FAIL risk_equal");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:account_risk";
   facts[0].projectedKnown=true; facts[0].projected=101;
   if(GuardianEvaluate("[{\"id\":\"1:plan:account_risk\",\"code\":\"account_risk\",\"unit\":\"percent\",\"limit\":\"1\",\"reference\":\"fixed\",\"reference_amount\":\"10000\"}]",facts,true,true,"EURUSD")!="account_risk") {failed++;Print("FAIL risk_over");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:daily_loss";
   facts[0].actualKnown=true; facts[0].actual=100;
   facts[0].projectedKnown=true; facts[0].projected=100;
   if(GuardianEvaluate("[{\"id\":\"1:plan:daily_loss\",\"code\":\"daily_loss\",\"unit\":\"account_currency\",\"limit\":\"100\",\"basis\":\"realized\"}]",facts,true,true,"EURUSD")!="daily_loss") {failed++;Print("FAIL loss_equal");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:stops";
   facts[0].actualKnown=true; facts[0].actual=2;
   if(GuardianEvaluate("[{\"id\":\"1:plan:stops\",\"code\":\"stops\",\"unit\":\"count\",\"limit\":\"2\"}]",facts,true,true,"EURUSD")!="stops") {failed++;Print("FAIL stop_count");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:review";
   facts[0].reviewKnown=true; facts[0].reviewSatisfied=false;
   if(GuardianEvaluate("[{\"id\":\"1:plan:review\",\"code\":\"review\",\"satisfied\":true}]",facts,true,true,"EURUSD")!="review") {failed++;Print("FAIL review");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:idea_risk";
   facts[0].projectedKnown=true; facts[0].projected=1;
   if(GuardianEvaluate("[{\"id\":\"1:plan:idea_risk\",\"code\":\"idea_risk\",\"unit\":\"percent\",\"limit\":\"1\",\"reference\":\"unknown\"}]",facts,true,true,"EURUSD")!="unknown") {failed++;Print("FAIL reference_unknown");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:idea_lots";
   facts[0].projectedKnown=true; facts[0].projected=2;
   if(GuardianEvaluate("[{\"id\":\"1:plan:idea_lots\",\"code\":\"idea_lots\",\"unit\":\"lots\",\"limit\":\"1\"}]",facts,true,true,"EURUSD")!="idea_lots") {failed++;Print("FAIL lots");}
   Print("Guardian v1 fixture failures: ",failed);
}
