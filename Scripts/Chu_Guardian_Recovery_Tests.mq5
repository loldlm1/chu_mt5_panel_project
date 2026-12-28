#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
#include "../Experts/ChuSniper/LicenseRuntime.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianLease.mqh"

// Keep real account storage and broker inventory out of simulated recovery.
// The reservation, audit, idea map and final inventory check use stock code.
string base,folder;
string FixtureRoot(){return folder;}
#define GuardianAccountRoot FixtureRoot
#include "../Experts/ChuSniper/GuardianAudit.mqh"

const string deviceId="00000000-0000-0000-0000-000000000001";
int failures=0,fixtureIndex=0;
long fixturePositionSide=POSITION_TYPE_BUY;
double visibleSL=101,visibleVolume=0.02;
bool closed=false,positionUnavailable=false;
int receiptIssue=0,liveReads=0;
int OpenPositions()
{
   if(receiptIssue==3 && ++liveReads>1)return 2;
   if(receiptIssue==1 || receiptIssue==2)return 2;
   return closed || positionUnavailable?0:1;
}
ulong PositionTicket(const int index)
{
   if(receiptIssue==4 && ++liveReads>1)return 78;
   if(receiptIssue==1 || index==0)return 77;
   return receiptIssue==2?78:0;
}
bool SelectedPosition(const ulong ticket){return ticket==77 && !closed;}
long PositionValue(const ENUM_POSITION_PROPERTY_INTEGER key)
{
   if(key==POSITION_MAGIC)return 11;
   if(key==POSITION_IDENTIFIER)return 88;
   if(key==POSITION_TYPE)return fixturePositionSide;
   return 0;
}
double PositionAmount(const ENUM_POSITION_PROPERTY_DOUBLE key){return key==POSITION_SL?visibleSL:key==POSITION_VOLUME?visibleVolume:0;}
string PositionText(const ENUM_POSITION_PROPERTY_STRING key){return key==POSITION_SYMBOL?_Symbol:"";}
string changeSet="";
bool splitExit=false,duplicateExit=false,closeBy=false;
bool selectedHistory=false,reduced=false,sellPending=false,wrongExit=false;
bool SelectPositionHistory(const ulong identifier){selectedHistory=true;return identifier==88;}
int availableFills=1,historicalOrders=1;
bool pendingHistory=false,lateDuplicate=false;
double remainingVolume=0,originalVolume=0.02;
bool wrongSide=false;
double closedEntry=0.02;
int historySearches=0;
string brokerTag="";
bool activePending=false,partialOnHistory=false,rejectedHistory=false,linkOnHistory=false;
long pendingState=ORDER_STATE_PLACED,linkedPosition=0;
long setupMillis=15000,dealMillis=15000;
bool setupRevised=false,paidEarlier=false,unknownParent=false;
int setupReads=0,failedLinkRead=0,linkReads=0;
bool HistoryWindow(const datetime start,const datetime end)
{
   selectedHistory=false;
   if(start==10)historySearches++;
   if(linkOnHistory)linkedPosition=88;
   if(partialOnHistory)pendingState=ORDER_STATE_PARTIAL;
   return start>0 && end>=start;
}
bool RecordedOrder(const ulong ticket){return ticket==42;}
bool RecordedDeal(const ulong ticket){return ticket==101;}
bool ActiveOrder(const ulong ticket){return activePending && ticket==42;}
int CountOrders(){return lateDuplicate && historySearches>1?2:historicalOrders;}
ulong OrderAt(const int index){return changeSet=="repeated order"?42:42+index;}
long OrderValue(const ulong ticket,const ENUM_ORDER_PROPERTY_INTEGER key)
{
   if(key==ORDER_MAGIC)return 11;
   if(key==ORDER_POSITION_ID)
   {
      linkReads++;
      if(failedLinkRead==3 || failedLinkRead==linkReads){SetUserError(1);return 0;}
      return linkedPosition;
   }
   if(key==ORDER_TYPE && splitExit && sellPending)return ORDER_TYPE_SELL;
   if(key==ORDER_TYPE)return sellPending?ORDER_TYPE_SELL_LIMIT:pendingHistory?ORDER_TYPE_BUY_LIMIT:ORDER_TYPE_BUY;
   if(key==ORDER_STATE && rejectedHistory)return ORDER_STATE_REJECTED;
   if(key==ORDER_STATE)return pendingHistory?ORDER_STATE_CANCELED:ORDER_STATE_FILLED;
   if(key==ORDER_TIME_SETUP)return 15;
   if(key==ORDER_TIME_SETUP_MSC)return setupMillis+(setupRevised && ++setupReads>1?1:0);
   return 0;
}
string OrderText(const ulong ticket,const ENUM_ORDER_PROPERTY_STRING key)
{return key==ORDER_SYMBOL?_Symbol:brokerTag;}
double OrderAmount(const ulong ticket,const ENUM_ORDER_PROPERTY_DOUBLE key)
{return key==ORDER_VOLUME_INITIAL?originalVolume:remainingVolume;}
int DealCount()
{
   if(changeSet=="interleaved")return 4;
   if(splitExit)return selectedHistory?3:1;
   if(changeSet=="overlapping window" && !selectedHistory)return 3;
   return closed?2:availableFills+(selectedHistory && reduced?1:0);
}
ulong DealAt(const int index)
{
   if((duplicateExit || changeSet=="overlapping window") && index==2)return 102;
   if(selectedHistory && changeSet=="substitution")return 102;
   if(selectedHistory && changeSet=="duplicate entry")return 101;
   if(selectedHistory && changeSet=="reordered")return 102-index;
   if(changeSet=="duplicate both")return 101;
   return 101+index;
}
long DealValue(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key)
{
   bool exit=(closed && ticket!=101) || (reduced && ticket>(ulong)(100+availableFills));
   if(changeSet=="interleaved")exit=ticket==102 || ticket==104;
   if(key==DEAL_TIME_MSC && changeSet=="interleaved")return 10000+((long)ticket-101)*1000;
   if(key==DEAL_TYPE)
   {
      bool sell=exit?!sellPending:sellPending;
      if(exit?wrongExit:wrongSide)sell=!sell;
      return sell?DEAL_TYPE_SELL:DEAL_TYPE_BUY;
   }
   if(key==DEAL_TIME_MSC && exit && changeSet=="exit before entry")return dealMillis-1;
   if(key==DEAL_TIME_MSC)return selectedHistory && paidEarlier?15749:dealMillis;
   if(key==DEAL_ENTRY)return exit?(closeBy?DEAL_ENTRY_OUT_BY:DEAL_ENTRY_OUT):DEAL_ENTRY_IN;
   if(key==DEAL_POSITION_ID)return 88;
   if(key==DEAL_MAGIC)return selectedHistory && changeSet=="changed magic"?12:11;
   if(key==DEAL_ORDER && unknownParent){SetUserError(2);return 0;}
   if(key==DEAL_ORDER && changeSet=="overlapping window" && ticket==102)return 43;
   if(key==DEAL_ORDER)return exit?43:42;
   return 0;
}
bool DealValue(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key,long &value)
{value=DealValue(ticket,key);return key!=DEAL_ORDER || !unknownParent;}
double DealAmount(const ulong ticket,const ENUM_DEAL_PROPERTY_DOUBLE key)
{
   if(key!=DEAL_VOLUME)return 0;
   if(changeSet=="interleaved")return ticket==101 || ticket==104?0.02:0.01;
   if(splitExit)return ticket==101?0.02:0.01;
   if(selectedHistory && changeSet=="redistributed")return ticket==101?0.005:0.015;
   return closed && ticket==101?closedEntry:pendingHistory || availableFills>1?0.01:0.02;
}
string DealText(const ulong ticket,const ENUM_DEAL_PROPERTY_STRING key)
{return key==DEAL_SYMBOL?(selectedHistory && changeSet=="changed symbol"?_Symbol+"x":_Symbol):"";}
long ActiveValue(const ENUM_ORDER_PROPERTY_INTEGER key)
{return key==ORDER_STATE?pendingState:OrderValue(42,key);}
double ActiveAmount(const ENUM_ORDER_PROPERTY_DOUBLE key)
{
   if(key==ORDER_SL)return 100;
   if(key==ORDER_PRICE_OPEN)return sellPending?98:102;
   return OrderAmount(42,key);
}
string ActiveText(const ENUM_ORDER_PROPERTY_STRING key){return OrderText(42,key);}
#define OrderGetInteger ActiveValue
#define OrderGetDouble ActiveAmount
#define OrderGetString ActiveText
#define PositionsTotal OpenPositions
#define PositionGetTicket PositionTicket
#define PositionSelectByTicket SelectedPosition
#define PositionGetInteger PositionValue
#define PositionGetDouble PositionAmount
#define PositionGetString PositionText
#define HistorySelectByPosition SelectPositionHistory
#define HistoryDealsTotal DealCount
#define HistoryDealGetTicket DealAt
#define HistoryDealGetInteger DealValue
#define HistoryDealGetDouble DealAmount
#define HistoryDealGetString DealText
#define HistorySelect HistoryWindow
#define HistoryOrderSelect RecordedOrder
#define HistoryDealSelect RecordedDeal
#define OrderSelect ActiveOrder
#define HistoryOrdersTotal CountOrders
#define HistoryOrderGetTicket OrderAt
#define HistoryOrderGetInteger OrderValue
#define HistoryOrderGetString OrderText
#define HistoryOrderGetDouble OrderAmount
#include "../Experts/ChuSniper/GuardianOrders.mqh"
#undef HistorySelect
#undef HistoryOrderSelect
#undef HistoryDealSelect
#undef OrderSelect
#undef OrderGetInteger
#undef OrderGetDouble
#undef OrderGetString
#undef HistoryOrdersTotal
#undef HistoryOrderGetTicket
#undef HistoryOrderGetInteger
#undef HistoryOrderGetString
#undef HistoryOrderGetDouble
#undef PositionsTotal
#undef PositionGetTicket
#undef PositionSelectByTicket
#undef PositionGetInteger
#undef PositionGetDouble
#undef PositionGetString
#undef HistorySelectByPosition
#undef HistoryDealsTotal
#undef HistoryDealGetTicket
#undef HistoryDealGetInteger
#undef HistoryDealGetDouble
#undef HistoryDealGetString
#undef GuardianAccountRoot

void Check(const bool ok,const string label)
{
   if(!ok)failures++;
   Print(ok?"PASS ":"FAIL ",label);
}
bool StartCase(GuardianReservation &r)
{
   folder=base+IntegerToString(++fixtureIndex)+"\\";
   journalIdeaRoot=folder+"ideas\\";
   if(GuardianReservationPath()!=folder+"reservation" || FileIsExist(GuardianReservationPath()))return false;
   r.id="g-0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
   r.idea="idea-42";r.symbol=_Symbol;r.device=deviceId;r.policy=1;r.magic=11;r.state="uncertain";
   r.action=TRADE_ACTION_SLTP;r.type=ORDER_TYPE_BUY;r.position=77;r.positionIdentifier=88;
   r.volume=0.02;r.price=102;r.stop=100;r.risk=2;r.brokerStart=10;
   positionUnavailable=closed=selectedHistory=reduced=sellPending=wrongExit=false;visibleSL=101;visibleVolume=0.02;fixturePositionSide=POSITION_TYPE_BUY;
   availableFills=1;historicalOrders=1;brokerTag="CSG-0123456789abcdef0123456789";
   pendingHistory=false;remainingVolume=0;lateDuplicate=false;historySearches=0;
   wrongSide=false;originalVolume=0.02;linkedPosition=0;activePending=partialOnHistory=rejectedHistory=linkOnHistory=false;
   return true;
}
void CheckRetreat(const bool buy,const bool legacy)
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   if(legacy)r.positionIdentifier=0;
   r.type=buy?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
   fixturePositionSide=buy?POSITION_TYPE_BUY:POSITION_TYPE_SELL;
   visibleSL=buy?101:99;
   string label=(buy?"BUY":"SELL")+(legacy?" by ticket":" by identifier");
   bool held=GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId) &&
      !GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath());
   Check(held,label+" unchanged stronger stop remains unresolved");
   visibleSL=100;
   Check(GuardianRecoverReservation(deviceId) && !FileIsExist(GuardianReservationPath()),label+" observed retreat resolves");
}
void CheckClosedRetreat(const bool sell,const bool by)
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.type=sell?ORDER_TYPE_SELL:ORDER_TYPE_BUY;
   sellPending=sell;closeBy=by;closed=splitExit=true;
   string label=sell?"SELL retreat":"BUY retreat";
   label+=by?" OUT_BY":" OUT";
   r.volume=0.01;
   changeSet="exit before entry";
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId),label+" impossible chronology");
   changeSet="";
   // The position was reduced from 0.02 to the saved 0.01 before closing.
   Check(GuardianRecoverReservation(deviceId),label+" earlier partial exit");
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.type=sell?ORDER_TYPE_SELL:ORDER_TYPE_BUY;
   r.volume=0.03;r.brokerStart=12;
   closed=true;sellPending=sell;changeSet="interleaved";
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId),label+" lifetime entries exceed peak");
   closeBy=splitExit=false;changeSet="";
}
void CheckTag(const string state,const string scenario,const bool resolve)
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.action=TRADE_ACTION_DEAL;r.type=ORDER_TYPE_BUY;r.position=0;r.positionIdentifier=0;r.state=state;
   if(scenario=="split" || scenario=="different deal size" || scenario=="matching deal size")
   {
      availableFills=2;
      if(scenario!="split"){r.resultDeal=101;r.reportedVolume=scenario=="different deal size"?0.02:0.01;}
   }
   if(scenario=="missing")brokerTag="";
   if(scenario=="truncated")brokerTag="CSG-012345";
   if(scenario=="duplicate" || scenario=="repeated order")historicalOrders=2;
   if(scenario=="wrong ticket")r.resultOrder=43;
   if(scenario=="wrong deal")r.resultDeal=102;
   if(scenario=="authoritative"){r.resultOrder=42;brokerTag="";}
   if(StringFind(scenario,"legacy ")==0)
   {
      // Older versions persisted a tagged candidate as an order-only
      // uncertain record before checking all the fills. Reopen that record.
      r.resultOrder=42;
      if(scenario=="legacy duplicate")historicalOrders=2;
      if(scenario=="legacy changed")r.resultOrder=43;
      if(scenario=="legacy missing")brokerTag="";
   }
   if(scenario=="explicit deal" || scenario=="substitution"){r.resultDeal=101;brokerTag="";}
   changeSet=scenario;
   if(scenario=="duplicate entry" || scenario=="duplicate both" || scenario=="reordered" ||
      scenario=="redistributed")availableFills=2;
   if(scenario=="weak stop")visibleSL=99;
   if(scenario=="missing fill" || scenario=="late duplicate")availableFills=0;
   if(scenario=="pending" || scenario=="empty pending")
   {
      pendingHistory=true;r.action=TRADE_ACTION_PENDING;r.type=ORDER_TYPE_BUY_LIMIT;
      remainingVolume=scenario=="pending"?0.01:0.02;
      if(scenario=="empty pending")availableFills=0;
   }
   if(scenario=="duplicate before mapping")lateDuplicate=true;
   if(scenario=="rejected with fills")rejectedHistory=true;
   if(scenario=="wrong position link")linkedPosition=89;
   if(scenario=="wrong fill side")wrongSide=true;
   if(scenario=="wrong volume")originalVolume=0.02000001;
   if(scenario=="wrong fill volume")r.volume=originalVolume=0.02000001;
   if(scenario=="100 fills"){availableFills=100;r.volume=originalVolume=1;}
   if(scenario=="1000 fills"){availableFills=1000;r.volume=originalVolume=10;}
   if(scenario=="1000 fills short"){availableFills=1000;r.volume=originalVolume=10.00000001;}
   // Only the order-to-idea assertion needs storage in the small fixtures.
   if(availableFills>=100){journalIdeaRoot="";visibleVolume=availableFills==100?1:10;}
   if(pendingHistory)visibleVolume=0.01;
   bool ok=GuardianSaveReservation(r) && GuardianRecoverReservation(deviceId)==resolve;
   if(scenario=="late duplicate")
   {
      availableFills=1;historicalOrders=2;
      ok=ok && !GuardianRecoverReservation(deviceId);
   }
   changeSet="";
   Check(ok && FileIsExist(GuardianReservationPath())!=resolve &&
         (resolve || (JournalIdeaGet("d",101)=="" && JournalIdeaGet("p",88)=="")) &&
         (availableFills>=100 || JournalIdeaGet("o",42)==(resolve?"idea-42":"")),state+" "+scenario);
}
// The attempt lower bound is in seconds. A positive response ID still needs
// chronology for a new order. MODIFY targets the original, older ticket.
void CheckChronology(const bool pending,const bool byDeal,const ulong start,const bool resolve,const bool modify=false)
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.brokerStart=start;r.position=0;r.positionIdentifier=0;
   r.action=modify?TRADE_ACTION_MODIFY:pending?TRADE_ACTION_PENDING:TRADE_ACTION_DEAL;
   r.type=pending?ORDER_TYPE_BUY_LIMIT:ORDER_TYPE_BUY;
   if(modify)r.order=42;
   else if(byDeal)r.resultDeal=101;
   else {r.resultOrder=42;r.state="accepted";}
   pendingHistory=pending;remainingVolume=pending?0.01:0;visibleVolume=pending?0.01:0.02;
   brokerTag="";
   bool ok=GuardianSaveReservation(r) && GuardianRecoverReservation(deviceId)==resolve &&
      FileIsExist(GuardianReservationPath())!=resolve;
   string idea=resolve?"idea-42":"";
   string label=modify?"modify":pending?"pending":"market";
   Check(ok && JournalIdeaGet("o",42)==idea && JournalIdeaGet("d",101)==idea && JournalIdeaGet("p",88)==idea,
         label+(byDeal?" deal":" order")+" setup "+IntegerToString(setupMillis)+" fill "+IntegerToString(dealMillis)+
         " start "+JournalUInt(start));
}
// Simulate different synchronization orders for a PLACED response.
void CheckActivePending(const bool modify)
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.action=modify?TRADE_ACTION_MODIFY:TRADE_ACTION_PENDING;
   r.type=ORDER_TYPE_BUY_LIMIT;r.position=0;r.positionIdentifier=0;
   r.state="accepted";r.retcode=modify?TRADE_RETCODE_DONE:TRADE_RETCODE_PLACED;
   if(modify)r.order=42;
   else r.resultOrder=42;
   activePending=pendingHistory=true;availableFills=0;
   originalVolume=remainingVolume=r.volume=0.03;
   string label=modify?"active modification":"active pending";
   pendingState=ORDER_STATE_PARTIAL;
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId) &&
         FileIsExist(GuardianReservationPath()) && JournalIdeaGet("o",42)=="",label+" partial without fills stays open");
   remainingVolume=0.02;
   Check(!GuardianRecoverReservation(deviceId) && JournalIdeaGet("o",42)=="",label+" delayed history stays open");
   availableFills=1;visibleSL=99;visibleVolume=0.01;
   Check(!GuardianRecoverReservation(deviceId) && JournalIdeaGet("o",42)=="",label+" weak fill stop stays open");
   visibleSL=101;pendingState=ORDER_STATE_PLACED;
   Check(!GuardianRecoverReservation(deviceId) && JournalIdeaGet("o",42)=="",label+" placement contradicts visible fill");
   pendingState=ORDER_STATE_PARTIAL;linkedPosition=89;
   Check(!GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="" && JournalIdeaGet("d",101)=="" && JournalIdeaGet("p",88)=="",
         label+" different linked position stays open");
   linkedPosition=88;visibleVolume=0.02;
   Check(!GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="" && JournalIdeaGet("d",101)=="" && JournalIdeaGet("p",88)=="",
         label+" live volume exceeds fill");
   visibleVolume=0.01000001;
   Check(!GuardianRecoverReservation(deviceId) && JournalIdeaGet("o",42)=="",label+" one volume step above fill");
   visibleVolume=0.01;
   Check(GuardianRecoverReservation(deviceId) && !FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="idea-42" && JournalIdeaGet("d",101)=="idea-42" &&
         JournalIdeaGet("p",88)=="idea-42",label+" protected fill and remainder resolve");
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   activePending=pendingHistory=true;availableFills=0;
   pendingState=ORDER_STATE_PLACED;remainingVolume=originalVolume;
   r.action=modify?TRADE_ACTION_MODIFY:TRADE_ACTION_PENDING;
   r.type=ORDER_TYPE_BUY_LIMIT;r.position=0;r.positionIdentifier=0;r.state="accepted";
   if(!modify)
   {
      r.state="uncertain";r.retcode=TRADE_RETCODE_DONE_PARTIAL;r.resultDeal=101;
      Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId),"missing explicit fill stays open");
      r.resultDeal=0;
      Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId),"uncertain partial reply requires a fill");
      r.state="accepted";r.retcode=TRADE_RETCODE_PLACED;
   }
   partialOnHistory=true;
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId) &&
         JournalIdeaGet("o",42)=="",label+" partial during history read stays open");
   partialOnHistory=false;pendingState=ORDER_STATE_PLACED;
   Check(GuardianRecoverReservation(deviceId) && !FileIsExist(GuardianReservationPath()),label+" clean placement resolves");
}
// A position reference is a fill claim even if volume still looks untouched.
// Neither a coincident position nor its disappearance can prove the link.
void CheckUnfilledLink(const bool active,const bool modify,const bool sell)
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.action=modify?TRADE_ACTION_MODIFY:TRADE_ACTION_PENDING;
   if(modify){r.order=42;r.brokerStart=16;}
   r.position=0;r.positionIdentifier=0;r.state="accepted";r.resultOrder=42;
   r.type=sell?ORDER_TYPE_SELL_LIMIT:ORDER_TYPE_BUY_LIMIT;
   sellPending=sell;
   if(sell){fixturePositionSide=POSITION_TYPE_SELL;r.price=98;visibleSL=99;}
   r.retcode=modify?TRADE_RETCODE_DONE:TRADE_RETCODE_PLACED;
   activePending=active;pendingHistory=true;pendingState=ORDER_STATE_PLACED;
   remainingVolume=originalVolume=r.volume=0.03;availableFills=0;
   string label=active?"placed":"canceled";
   label+=modify?" edit":" pending";
   label+=sell?" SELL":" BUY";
   linkedPosition=89;
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId) &&
         FileIsExist(GuardianReservationPath()) && JournalIdeaGet("o",42)=="",label+" unexplained link");
   linkedPosition=88;
   Check(!GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="" && JournalIdeaGet("p",88)=="",label+" position alone is insufficient");
   positionUnavailable=true;
   Check(!GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="" && JournalIdeaGet("p",88)=="",label+" missing linked position");
   linkedPosition=0;linkOnHistory=true;
   Check(!GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="",label+" link changed during history read");
   linkOnHistory=false;
   for(int read=1;read<=3;read++)
   {
      failedLinkRead=read;linkReads=0;linkedPosition=read==3?88:0;
      Check(!GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath()) &&
            JournalIdeaGet("o",42)=="" && JournalIdeaGet("p",88)=="",label+" unavailable link "+IntegerToString(read));
   }
   failedLinkRead=0;linkedPosition=0;
   availableFills=1;unknownParent=true;
   Check(!GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="",label+" unavailable deal parent");
   availableFills=0;unknownParent=false;
   Check(GuardianRecoverReservation(deviceId) && !FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="idea-42" && JournalIdeaGet("p",88)=="",label+" genuinely unfilled");
}
void CheckReducedPending(const bool modify,const bool sell)
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.action=modify?TRADE_ACTION_MODIFY:TRADE_ACTION_PENDING;
   sellPending=sell;
   if(sell){fixturePositionSide=POSITION_TYPE_SELL;r.price=98;visibleSL=99;}
   r.type=sell?ORDER_TYPE_SELL_LIMIT:ORDER_TYPE_BUY_LIMIT;r.position=0;r.positionIdentifier=0;
   r.state="accepted";r.resultOrder=42;
   if(modify){r.order=42;r.brokerStart=16;}
   activePending=pendingHistory=true;availableFills=2;linkedPosition=88;
   originalVolume=0.03;remainingVolume=0.01;r.volume=modify?0.01:0.03;
   pendingState=ORDER_STATE_PARTIAL;visibleVolume=0.01;
   string label=modify?"older edited order":"split fill";
   label+=sell?" SELL":" BUY";
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId) &&
         FileIsExist(GuardianReservationPath()) && JournalIdeaGet("o",42)=="",label+" waits for missing exit volume");
   reduced=true;visibleVolume=0.02;
   Check(!GuardianRecoverReservation(deviceId) && JournalIdeaGet("o",42)=="",
         label+" visible exit contradicts unreduced live volume");
   visibleVolume=0.01;wrongExit=true;
   Check(!GuardianRecoverReservation(deviceId) && JournalIdeaGet("o",42)=="",label+" waits for opposing exit");
   wrongExit=false;
   Check(GuardianRecoverReservation(deviceId) && !FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("d",101)=="idea-42" && JournalIdeaGet("d",102)=="idea-42" && JournalIdeaGet("d",103)=="",
         label+" matching reduction resolves");
}
void CheckSplitExit(const bool sell,const bool byPosition)
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.action=TRADE_ACTION_DEAL;r.type=sell?ORDER_TYPE_SELL:ORDER_TYPE_BUY;
   r.position=0;r.positionIdentifier=0;r.resultOrder=42;
   sellPending=sell;closed=splitExit=duplicateExit=true;closeBy=byPosition;
   string label=sell?"SELL":"BUY";
   label+=byPosition?" OUT_BY":" OUT";
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId) &&
         FileIsExist(GuardianReservationPath()) && JournalIdeaGet("o",42)=="" &&
         JournalIdeaGet("d",101)=="" && JournalIdeaGet("p",88)=="",label+" duplicate exit cannot prove closure");
   duplicateExit=false;
   Check(GuardianRecoverReservation(deviceId) && !FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("d",101)=="idea-42" && JournalIdeaGet("d",102)=="",label+" distinct exits prove closure");
   closed=splitExit=closeBy=false;
}
void CheckClosedPending()
{
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   r.action=TRADE_ACTION_PENDING;r.type=ORDER_TYPE_BUY_LIMIT;r.position=0;r.positionIdentifier=0;
   r.state="partial";r.resultOrder=42;
   activePending=pendingHistory=closed=true;linkedPosition=88;
   pendingState=ORDER_STATE_PARTIAL;remainingVolume=0.01;closedEntry=0.01;
   wrongExit=true;
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId) && JournalIdeaGet("o",42)=="",
         "pending with invalid closure stays open");
   wrongExit=false;
   Check(GuardianRecoverReservation(deviceId) && !FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("d",101)=="idea-42" && JournalIdeaGet("d",102)=="","proved closure resolves pending fill");
}
// Run the reply through the actual reservation writer before replaying it.
// A matching PLACED ticket alone cannot explain a reported deal volume.
void CheckPendingReceipt(const bool sell,const uint code,const double reported)
{
   GuardianAttempt a={};
   if(!StartCase(a.reservation)){Check(false,"unsafe fixture root");return;}
   a.lock=INVALID_HANDLE;a.protectedMode=true;a.lease.device=deviceId;
   a.reservation.action=TRADE_ACTION_PENDING;a.reservation.volume=0.03;
   a.reservation.position=0;a.reservation.positionIdentifier=0;
   a.reservation.type=sell?ORDER_TYPE_SELL_LIMIT:ORDER_TYPE_BUY_LIMIT;
   sellPending=sell;
   if(sell){fixturePositionSide=POSITION_TYPE_SELL;a.reservation.price=98;visibleSL=99;}
   activePending=pendingHistory=true;pendingState=ORDER_STATE_PLACED;availableFills=0;positionUnavailable=true;
   remainingVolume=originalVolume=0.03;
   string label=sell?"SELL":"BUY";
   label+=" pending reply "+IntegerToString(code)+" volume "+DoubleToString(reported,2);
   if(!GuardianMarkSending(a)){Check(false,label+" save intent");return;}
   MqlTradeResult result={};result.retcode=code;result.order=42;result.volume=reported;
   if(code!=0)GuardianFinish(a,true,result);
   if(code!=0 && reported==0)
   {
      Check(!FileIsExist(GuardianReservationPath()) && JournalIdeaGet("o",42)=="idea-42",
            label+" acknowledged placement with no fill");
      return;
   }
   Check(!GuardianRecoverReservation(deviceId) && FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("o",42)=="",label+" no fill yet");
   positionUnavailable=false;visibleVolume=0.01;availableFills=1;linkedPosition=88;pendingState=ORDER_STATE_PARTIAL;
   Check(!GuardianRecoverReservation(deviceId) && JournalIdeaGet("o",42)=="",label+" inconsistent remainder");
   remainingVolume=0.02;
   if(reported==0.03)
   {
      Check(!GuardianRecoverReservation(deviceId) && JournalIdeaGet("d",101)=="",
            label+" a short deal cannot explain a full report");
      return;
   }
   Check(GuardianRecoverReservation(deviceId) && !FileIsExist(GuardianReservationPath()) &&
         JournalIdeaGet("d",101)=="idea-42",label+" verified fill and remainder");
}
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      StringLen(ChartGetString(0,CHART_EXPERT_NAME))>0 || JournalEnabled)
   {Print("SKIP recovery fixture: use a free chart on a flat hedging demo");return;}
   base=StringFormat("SJ007_T02_Recovery_%I64u_%I64u\\",GetTickCount64(),GetMicrosecondCount());
   Print("Recovery fixture folder: ",base);
   for(int i=0;i<2;i++){CheckRetreat(i==0,false);CheckRetreat(i==0,true);}
   GuardianReservation r={};
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   closed=true;
   Check(GuardianSaveReservation(r) && GuardianRecoverReservation(deviceId),"verified closure resolves retreat");
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   closed=true;closedEntry=0.01;availableFills=2;
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId) &&
         FileIsExist(GuardianReservationPath()),"balanced history cannot cover saved volume");
   closedEntry=0.02;availableFills=1;
   Check(GuardianRecoverReservation(deviceId),"full history resolves held retreat");
   if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
   closed=true;closedEntry=0.02000001;
   Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId),"one open volume step is not closure");
   for(int i=1;i<=4;i++)
   {
      if(!StartCase(r)){Check(false,"unsafe fixture root");return;}
      receiptIssue=i;liveReads=0;visibleSL=100;
      Check(GuardianSaveReservation(r) && !GuardianRecoverReservation(deviceId),
            "unstable live stop evidence "+IntegerToString(i));
      receiptIssue=0;
      Check(GuardianRecoverReservation(deviceId),"verified live retry "+IntegerToString(i));
   }
   for(int i=0;i<4;i++)CheckClosedRetreat(i%2==1,i>=2);
   CheckTag("uncertain","unique",true);
   CheckTag("accepted","unique",true);
   CheckTag("partial","unique",false); // A lone full fill contradicts a partial response.
   CheckTag("partial","split",true);
   CheckTag("accepted","different deal size",false);
   CheckTag("partial","matching deal size",true);
   CheckTag("accepted","missing",false);
   CheckTag("accepted","truncated",false);
   CheckTag("accepted","duplicate",false);
   CheckTag("accepted","wrong ticket",false);
   CheckTag("accepted","wrong deal",false);
   CheckTag("accepted","authoritative",true);
   CheckTag("accepted","weak stop",false);
   CheckTag("partial","missing fill",false);
   CheckTag("uncertain","late duplicate",false);
   CheckTag("uncertain","repeated order",false);
   CheckTag("accepted","pending",true);
   CheckTag("partial","pending",true);
   CheckTag("partial","empty pending",false);
   CheckTag("accepted","duplicate before mapping",false);
   CheckTag("accepted","wrong fill side",false);
   CheckTag("accepted","wrong position link",false);
   CheckTag("accepted","rejected with fills",false);
   CheckTag("accepted","wrong volume",false);
   CheckTag("accepted","wrong fill volume",false);
   CheckTag("accepted","100 fills",true);
   CheckTag("accepted","1000 fills",true);
   CheckTag("accepted","1000 fills short",false);
   CheckTag("uncertain","legacy duplicate",false);
   CheckTag("uncertain","legacy changed",false);
   CheckTag("uncertain","legacy unique",true);
   CheckTag("uncertain","legacy missing",false);
   CheckTag("uncertain","explicit deal",true);
   CheckTag("uncertain","substitution",false);
   CheckTag("accepted","redistributed",false);
   CheckTag("accepted","overlapping window",false);
   CheckTag("accepted","duplicate entry",false);
   CheckTag("accepted","duplicate both",false);
   CheckTag("accepted","reordered",true);
   CheckTag("accepted","changed symbol",false);
   CheckTag("accepted","changed magic",false);
   for(int i=0;i<4;i++)
   {
      bool pending=i>=2,byDeal=i%2==0;
      CheckChronology(pending,byDeal,16,false);
      CheckChronology(pending,byDeal,15,true);
      CheckChronology(pending,byDeal,14,true);
      CheckChronology(pending,byDeal,0,false);
   }
   setupMillis=15750;
   dealMillis=15100;CheckChronology(true,false,15,false);
   dealMillis=15749;CheckChronology(false,true,15,false);
   dealMillis=15750;CheckChronology(true,true,15,true);
   dealMillis=15751;CheckChronology(false,false,15,true);
   paidEarlier=true;CheckChronology(true,false,15,false);
   paidEarlier=false;
   setupRevised=true;setupReads=0;CheckChronology(true,false,15,false);
   setupRevised=false;setupMillis=0;CheckChronology(true,false,15,false);
   setupMillis=15750;dealMillis=0;CheckChronology(true,false,15,false);
   setupMillis=dealMillis=15000;
   CheckChronology(true,false,16,true,true);
   CheckActivePending(false);CheckActivePending(true);
   CheckReducedPending(false,false);CheckReducedPending(false,true);
   CheckReducedPending(true,false);CheckReducedPending(true,true);
   for(int i=0;i<4;i++)CheckSplitExit(i%2==1,i>=2);
   CheckClosedPending();
   for(int i=0;i<8;i++)CheckUnfilledLink(i<4,i%4>=2,i%2==1);
   for(int i=0;i<4;i++)
   {
      uint code=i<2?TRADE_RETCODE_DONE:TRADE_RETCODE_PLACED;
      CheckPendingReceipt(i%2==1,code,0.01);
      CheckPendingReceipt(i%2==1,code,0.03);
      CheckPendingReceipt(i%2==1,code,0);
   }
   CheckPendingReceipt(false,0,0); // interrupted before saving a response
   Print("Recovery fixture failures: ",failures);
}
