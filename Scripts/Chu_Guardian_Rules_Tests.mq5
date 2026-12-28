#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianClient.mqh"
#include "../Experts/ChuSniper/PositionHistory.mqh"

// No account access. Exercise the history reader before deciding, including
// the earlier low point which still blocks entries after a subsequent gain.
double lastLoss=0.1;
datetime RuleClock(){return 1000;}
bool RuleHistory(const datetime from,const datetime to){return from==10 && to==1001;}
int RuleCount(){return 11;}
ulong RuleTicket(const int index){return index+1;}
bool RuleInteger(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key,long &value)
{
   value=0;
   if(key==DEAL_TIME_MSC)value=10000+(long)ticket;
   if(key==DEAL_TYPE)value=DEAL_TYPE_BUY;
   if(key==DEAL_ENTRY)value=DEAL_ENTRY_OUT;
   return true;
}
bool RuleAmount(const ulong ticket,const ENUM_DEAL_PROPERTY_DOUBLE key,double &value)
{
   value=key!=DEAL_PROFIT?0:ticket==11?2:ticket==10?-lastLoss:-0.1;
   return true;
}
string RuleIdea(const ulong identifier){return "group";}
double RuleBalance(const ENUM_ACCOUNT_INFO_DOUBLE key){return 100;}
#define JournalBrokerOffsetMinutes 0
#define JournalOffsetFrom 1
#define JournalOffsetTo 9000
#define TimeGMT RuleClock
#define HistorySelect RuleHistory
#define HistoryDealsTotal RuleCount
#define HistoryDealGetTicket RuleTicket
#define HistoryDealGetInteger RuleInteger
#define HistoryDealGetDouble RuleAmount
#define JournalPositionIdea RuleIdea
#define AccountInfoDouble RuleBalance
#include "../Experts/ChuSniper/GuardianFacts.mqh"

bool CheckLoss(const double last,const string expected)
{
   lastLoss=last;
   GuardianLease lease={};
   lease.rules="[{\"id\":\"1:plan:daily_loss\",\"code\":\"daily_loss\",\"unit\":\"account_currency\",\"limit\":\"1\",\"basis\":\"realized\",\"start\":\"10\"}]";
   GuardianExposure rows[];
   GuardianFact facts[];
   MqlTradeRequest request={};request.action=TRADE_ACTION_DEAL;request.volume=0.01;
   GuardianRisk candidate={};
   return candidate.Set(0.5,0.5) && GuardianProject(lease,request,rows,"group",0,0,candidate,facts) &&
      GuardianEvaluate(lease.rules,facts,true,true,"EURUSD")==expected;
}

bool CheckGroup(const double volume,const string expected)
{
   GuardianLease lease={};
   lease.rules="[{\"id\":\"1:plan:idea_lots\",\"code\":\"idea_lots\",\"unit\":\"lots\",\"limit\":\"1\"}]";
   GuardianExposure rows[];
   GuardianFact facts[];
   if(ArrayResize(rows,3)!=3)return false;
   for(int i=0;i<3;i++)
   {
      ZeroMemory(rows[i]);rows[i].ticket=i+1;rows[i].position=true;
      rows[i].idea="group";rows[i].volume=0.07;
   }
   MqlTradeRequest request={};request.action=TRADE_ACTION_DEAL;request.volume=volume;
   GuardianRisk candidate={};
   return candidate.Set(0.5,0.5) && GuardianProject(lease,request,rows,"group",0,0,candidate,facts) &&
      GuardianEvaluate(lease.rules,facts,true,true,"EURUSD")==expected;
}

bool CheckRisk(const string terms,const double risk,const double swap,const string expected)
{
   GuardianLease lease={};
   lease.rules="[{\"id\":\"1:plan:account_risk\",\"code\":\"account_risk\","+terms+"}]";
   GuardianExposure rows[];
   GuardianFact facts[];
   GuardianRisk candidate={};
   MqlTradeRequest request={};request.action=TRADE_ACTION_DEAL;request.volume=0.01;
   return candidate.Set(risk,risk,swap) && GuardianProject(lease,request,rows,"group",0,0,candidate,facts) &&
      GuardianEvaluate(lease.rules,facts,true,true,"EURUSD")==expected;
}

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
   facts[0].projectedKnown=true; facts[0].projected.whole=100;
   if(GuardianEvaluate("[{\"id\":\"1:plan:idea_risk\",\"code\":\"idea_risk\",\"unit\":\"account_currency\",\"limit\":\"100\"}]",facts,true,true,"EURUSD")!="allowed") {failed++;Print("FAIL risk_equal");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:account_risk";
   facts[0].projectedKnown=true; facts[0].projected.whole=101;
   if(GuardianEvaluate("[{\"id\":\"1:plan:account_risk\",\"code\":\"account_risk\",\"unit\":\"percent\",\"limit\":\"1\",\"reference\":\"fixed\",\"reference_amount\":\"10000\"}]",facts,true,true,"EURUSD")!="account_risk") {failed++;Print("FAIL risk_over");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:daily_loss";
   facts[0].actualKnown=true; facts[0].actual.whole=100;
   facts[0].projectedKnown=true; facts[0].projected.whole=100;
   if(GuardianEvaluate("[{\"id\":\"1:plan:daily_loss\",\"code\":\"daily_loss\",\"unit\":\"account_currency\",\"limit\":\"100\",\"basis\":\"realized\"}]",facts,true,true,"EURUSD")!="daily_loss") {failed++;Print("FAIL loss_equal");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:stops";
   facts[0].actualKnown=true; facts[0].actual.whole=2;
   if(GuardianEvaluate("[{\"id\":\"1:plan:stops\",\"code\":\"stops\",\"unit\":\"count\",\"limit\":\"2\"}]",facts,true,true,"EURUSD")!="stops") {failed++;Print("FAIL stop_count");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:review";
   facts[0].reviewKnown=true; facts[0].reviewSatisfied=false;
   if(GuardianEvaluate("[{\"id\":\"1:plan:review\",\"code\":\"review\",\"satisfied\":true}]",facts,true,true,"EURUSD")!="review") {failed++;Print("FAIL review");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:idea_risk";
   facts[0].projectedKnown=true; facts[0].projected.whole=1;
   if(GuardianEvaluate("[{\"id\":\"1:plan:idea_risk\",\"code\":\"idea_risk\",\"unit\":\"percent\",\"limit\":\"1\",\"reference\":\"unknown\"}]",facts,true,true,"EURUSD")!="unknown") {failed++;Print("FAIL reference_unknown");}
   ArrayResize(facts,0);
   ArrayResize(facts,1); ZeroMemory(facts[0]); facts[0].id="1:plan:idea_lots";
   facts[0].projectedKnown=true; facts[0].projected.whole=2;
   if(GuardianEvaluate("[{\"id\":\"1:plan:idea_lots\",\"code\":\"idea_lots\",\"unit\":\"lots\",\"limit\":\"1\"}]",facts,true,true,"EURUSD")!="idea_lots") {failed++;Print("FAIL lots");}
   if(!CheckLoss(0.09999999,"allowed") || !CheckLoss(0.10,"daily_loss") || !CheckLoss(0.10000001,"daily_loss"))
   {failed++;Print("FAIL recovered loss boundary");}
   if(!CheckGroup(0.78999999,"allowed") || !CheckGroup(0.79,"allowed") ||
      !CheckGroup(0.79000001,"idea_lots") || !CheckGroup(0.790000000001,"idea_lots"))
   {failed++;Print("FAIL grouped lot boundary");}
   string currency="\"unit\":\"account_currency\",\"limit\":\"0.30\"";
   string percent="\"unit\":\"percent\",\"limit\":\"0.1\",\"reference\":\"fixed\",\"reference_amount\":\"0.7\"";
   if(!CheckRisk(currency,0.10,-0.20,"allowed") || !CheckRisk(currency,0.10,-0.20000001,"account_risk") ||
      !CheckRisk(percent,0.0007,0,"allowed") || !CheckRisk(percent,0.00070001,0,"account_risk"))
   {failed++;Print("FAIL projected risk boundary");}
   Print("Guardian v1 fixture failures: ",failed);
}
