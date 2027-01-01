#property strict
// In-memory classic account. No trade library, HTTP or terminal file access.
int unexpectedCalls=0;
bool NoFile(const string path){return false;}
long NoMatch(const string path,string &name){return INVALID_HANDLE;}
int NoOpen(const string path,const int flags){unexpectedCalls++;return INVALID_HANDLE;}
bool NoMove(const string src,const int common,const string dest,const int flags){unexpectedCalls++;return false;}
bool NoDelete(const string path){unexpectedCalls++;return false;}
int NoHttp(const string method,const string url,const string headers,const int timeout,
           const char &data[],char &reply[],string &response){unexpectedCalls++;return -1;}
#define FileIsExist NoFile
#define FileFindFirst NoMatch
#define FileOpen NoOpen
#define FileMove NoMove
#define FileDelete NoDelete
#define WebRequest NoHttp
class FixtureTrade
{
public:
   bool OrderDelete(const ulong ticket);
   uint ResultRetcode(){return TRADE_RETCODE_DONE;}
   void Result(MqlTradeResult &result){result.retcode=TRADE_RETCODE_REJECT;}
   bool PositionClose(const ulong ticket){unexpectedCalls++;return false;}
   bool PositionClosePartial(const ulong ticket,const double amount){unexpectedCalls++;return false;}
   bool PositionModify(const ulong ticket,const double stop,const double target){unexpectedCalls++;return false;}
   ulong ResultOrder(){return 0;}
   ulong ResultDeal(){return 0;}
   string ResultRetcodeDescription(){return "";}
};
#define CTrade FixtureTrade
#include "../Experts/ChuSniper/State.mqh"
#undef CTrade
datetime fixtureUTC=100;
datetime FixtureTime(){return fixtureUTC;}
// Paper connection shares the same exclusive clock boundary as the heartbeat.
bool FixtureOnlineFresh(){return JournalPermissionFresh(100,100000,100,(ulong)fixtureUTC*1000,(ulong)fixtureUTC);}
#define JournalOnlineFresh FixtureOnlineFresh
#define TimeGMT FixtureTime
#include "../Experts/ChuSniper/LicenseRuntime.mqh"
#undef TimeGMT
#undef JournalOnlineFresh
#include "../Experts/ChuSniper/ChartStyle.mqh"
#include "../Experts/ChuSniper/ChartObjects.mqh"
#include "../Experts/ChuSniper/Positions.mqh"
#include "../Experts/ChuSniper/BrokerConstraints.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianLease.mqh"
string pendingRoot="";
string FixtureRoot(){return pendingRoot;}
#define GuardianAccountRoot FixtureRoot
#include "../Experts/ChuSniper/GuardianAudit.mqh"
enum ConversionClock { STEADY, AT_CHECK, AT_DELETE, AT_HISTORY, AT_FINAL_SCOPE };
ConversionClock rollover=STEADY;
bool converting=false,deleted=false,acceptReplacement=false,replacementLive=false;
string calls="";
int editSide=1;
bool missingOrderStop=false,missingPositionStop=false;
enum EditReply { REJECT_EDIT, CLEAN_EDIT, UNEXPLAINED_EDIT, FILL_DURING_EDIT, STOP_GONE_EDIT, WRONG_EDIT,
                 PARTIAL_EDIT, PARTIAL_SL_EDIT, PARTIAL_LINK_EDIT, REPORTED_EDIT, SHORT_EDIT, INVALID_EDIT, UNKNOWN_TP_EDIT, UNKNOWN_SL_EDIT };
EditReply editReply=REJECT_EDIT;
bool fixtureModified=false;
int checkPendingAt=0,pendingReads=0;
double fixtureBefore=0,afterDelete=0;
enum PartialReply { NONE_PARTIAL, VERIFIED_FILL, MISSING_STOP, NO_FILL_ID, WRONG_ORDER, MISSING_REMAINDER_STOP, FILL_DISAPPEARS, DEAL_ONLY,
                    NO_IDS, WRONG_POSITION_SIDE, WRONG_FILL_SIDE, WRONG_REMAINDER_TYPE, NO_REMAINDER,
                    DONE_DEAL, DONE_CONFLICT, UNSEEN_FILL, PLACED_PARTIAL, SHORT_FILL, DONE_SHORT, PLACED_SHORT, WRONG_SIZE,
                    MARKET_HISTORY, UNRELATED_HISTORY, PENDING_HISTORY, REJECTED_HISTORY,
                    WRONG_LINK, NO_LINK, EXCESS_POSITION, REDUCED_POSITION, MISSING_EXIT, DONE_LINK,
                    LINK_CHANGES, REMAINDER_VANISHES, STOP_REMOVED, PLACED_LINK, PLACED_NEW_LINK, DONE_REPORTED_SHORT,
                    PARTIAL_FULL, PLACED_FULL, PARTIAL_ON_READ, LATE_STOP_LINK, CANCELLED_PARTIAL, OVER_REPORTED, PLACED_VOLUME, SHORT_VOLUME, CONTRADICTORY_EXIT, UNREADABLE_ENTRY, REPLACED_FILL,
                    UNKNOWN_POSITION_SIZE, UNKNOWN_POSITION_TP, UNKNOWN_POSITION_SL, UNKNOWN_ORDER_TP, UNKNOWN_ORDER_SL,
                    UNKNOWN_DEAL_SIZE, REPLACED_CLOSED, MATCHED_CLOSED };
PartialReply partialReply=NONE_PARTIAL;
bool Unfilled()
{
   return partialReply==NONE_PARTIAL || partialReply==PLACED_LINK || partialReply==PLACED_NEW_LINK ||
      partialReply==PARTIAL_ON_READ || partialReply==OVER_REPORTED || partialReply==PLACED_VOLUME || partialReply==SHORT_VOLUME;
}
bool EditingRemainder()
{return editReply==PARTIAL_EDIT || editReply==PARTIAL_SL_EDIT || editReply==PARTIAL_LINK_EDIT;}
bool Active(const ulong ticket){return (converting && ticket==42 && !deleted) || (ticket==43 && replacementLive);}
int remainderReads=0;
long setupSecond=1000,fillMillis=1000000;
int setupFraction=0,failedLinkRead=0;
bool setupRevised=false;
// Vary one leg of a receipt without changing its identity, volume or history.
enum StopSample { REQUESTED_STOP, DIFFERENT_STOP, RULES_UNAVAILABLE };
StopSample firstStop=REQUESTED_STOP,nextStop=REQUESTED_STOP;
bool sampleOrder=false,invalidRules=false;
void SampleStops(const StopSample first,const StopSample next,const bool order=false)
{
   firstStop=first;nextStop=next;sampleOrder=order;
}
double ReportedStop(const bool order)
{
   if(order!=sampleOrder)return 100-2*editSide;
   StopSample sample=firstStop;firstStop=nextStop;nextStop=REQUESTED_STOP;
   invalidRules=sample==RULES_UNAVAILABLE;
   return 100-(sample==REQUESTED_STOP?2:3)*editSide;
}
long SetupMillis()
{
   if(setupFraction<0)return 0;
   return setupSecond*1000+setupFraction+(setupRevised && remainderReads>1?1:0);
}
bool FixtureSelect(const ulong ticket)
{
   if(ticket==43 && ++remainderReads>1 && partialReply==REMAINDER_VANISHES)return false;
   return Active(ticket);
}
long OrderValue(const ENUM_ORDER_PROPERTY_INTEGER key)
{
   if(checkPendingAt>0 && key==ORDER_TIME_EXPIRATION && ++pendingReads==checkPendingAt)
   {SetUserError(12);return 0;}
   if(key==ORDER_TIME_SETUP_MSC)return replacementLive?SetupMillis():900000;
   if(key==ORDER_TIME_SETUP)return replacementLive?setupSecond:900;
   if(EditingRemainder())
   {
      if(key==ORDER_POSITION_ID)return fixtureModified && editReply==PARTIAL_LINK_EDIT?78:77;
      if(key==ORDER_STATE)return ORDER_STATE_PARTIAL;
   }
   if(fixtureModified && key==ORDER_POSITION_ID)return editReply==UNEXPLAINED_EDIT || editReply==FILL_DURING_EDIT?77:0;
   if(fixtureModified && key==ORDER_STATE && editReply==FILL_DURING_EDIT)return ORDER_STATE_PARTIAL;
   if(replacementLive && partialReply==PARTIAL_ON_READ && key==ORDER_STATE && remainderReads>1)return ORDER_STATE_PARTIAL;
   if(key==ORDER_TYPE && replacementLive)return (editSide<0)!=(partialReply==WRONG_REMAINDER_TYPE)?ORDER_TYPE_SELL_LIMIT:ORDER_TYPE_BUY_LIMIT;
   if(key==ORDER_POSITION_ID && replacementLive)
   {
      if(failedLinkRead==3 || (failedLinkRead>0 && failedLinkRead==remainderReads))
      {SetUserError(1);return 0;}
      if(partialReply==PLACED_LINK)return 77;
      if(partialReply==PLACED_NEW_LINK)return remainderReads==1?0:77;
      if(Unfilled() || partialReply==NO_LINK)return 0;
      bool changed=(partialReply==LINK_CHANGES || partialReply==LATE_STOP_LINK) && remainderReads>1;
      return partialReply==WRONG_LINK || changed?78:77;
   }
   if(key==ORDER_STATE)return Unfilled()?ORDER_STATE_PLACED:ORDER_STATE_PARTIAL;
   if(key==ORDER_TYPE)return editSide>0?ORDER_TYPE_BUY_STOP:ORDER_TYPE_SELL_STOP;
   if(key==ORDER_MAGIC)return (long)Magic;
   return 0;
}
string OrderText(const ENUM_ORDER_PROPERTY_STRING key){return key==ORDER_SYMBOL?_Symbol:"";}
double OrderAmount(const ENUM_ORDER_PROPERTY_DOUBLE key)
{
   if((key==ORDER_TP && ((fixtureModified && editReply==UNKNOWN_TP_EDIT) || (replacementLive && partialReply==UNKNOWN_ORDER_TP))) ||
      (key==ORDER_SL && ((fixtureModified && editReply==UNKNOWN_SL_EDIT) || (replacementLive && partialReply==UNKNOWN_ORDER_SL))))
   {SetUserError(8);return 0;}
   if(EditingRemainder() && key==ORDER_VOLUME_INITIAL)return 0.03;
   if(fixtureModified)
   {
      if(key==ORDER_PRICE_OPEN)return 100+2*editSide;
      if(key==ORDER_SL)return editReply==STOP_GONE_EDIT || editReply==PARTIAL_SL_EDIT || editReply==UNKNOWN_TP_EDIT?0:100+editSide;
      if(key==ORDER_TP)return 100+4*editSide;
      if(key==ORDER_VOLUME_CURRENT && editReply==FILL_DURING_EDIT)return 0.01;
   }
   if(replacementLive)
   {
      if(key==ORDER_PRICE_OPEN)return 100-editSide;
      if(key==ORDER_VOLUME_INITIAL)return partialReply==WRONG_SIZE?0.04:0.03;
      if(key==ORDER_VOLUME_CURRENT && !Unfilled())return 0.02;
      if(key==ORDER_SL)return missingOrderStop || partialReply==MISSING_REMAINDER_STOP || partialReply==PLACED_PARTIAL ||
         ((partialReply==STOP_REMOVED || partialReply==LATE_STOP_LINK) && remainderReads>1)?0:ReportedStop(true);
      if(key==ORDER_TP)return 100+editSide;
   }
   if(key==ORDER_PRICE_OPEN)return 100+editSide;
   if(key==ORDER_SL)return 100;
   if(key==ORDER_TP)return 100+3*editSide;
   return fixtureBefore;
}
bool HistoryAvailable(const ulong ticket)
{
   if(ticket==43)return partialReply==MARKET_HISTORY || partialReply==UNRELATED_HISTORY || partialReply==CANCELLED_PARTIAL ||
      partialReply==PENDING_HISTORY || partialReply==REJECTED_HISTORY || partialReply==DONE_LINK;
   calls+="H";
   if(rollover==AT_HISTORY)fixtureUTC=(datetime)chuClaims.expires;
   return ticket==42 && deleted && afterDelete>=0;
}
string HistoryText(const ulong ticket,const ENUM_ORDER_PROPERTY_STRING key){return key==ORDER_SYMBOL?_Symbol:"";}
long HistoryValue(const ulong ticket,const ENUM_ORDER_PROPERTY_INTEGER key)
{
   if(ticket==43)
   {
      if(key==ORDER_TIME_SETUP_MSC)return SetupMillis();
      if(key==ORDER_TIME_SETUP)return setupSecond;
      if(key==ORDER_MAGIC)return partialReply==UNRELATED_HISTORY?(long)Magic+1:(long)Magic;
      if(key==ORDER_POSITION_ID)return partialReply==DONE_LINK?78:77;
      if(key==ORDER_TYPE && partialReply==CANCELLED_PARTIAL)return editSide>0?ORDER_TYPE_BUY_LIMIT:ORDER_TYPE_SELL_LIMIT;
      if(key==ORDER_STATE && partialReply==CANCELLED_PARTIAL)return ORDER_STATE_CANCELED;
      if(key==ORDER_TYPE)return partialReply==PENDING_HISTORY || partialReply==DONE_LINK?ORDER_TYPE_BUY_LIMIT:ORDER_TYPE_BUY;
      if(key==ORDER_STATE)return partialReply==REJECTED_HISTORY?ORDER_STATE_REJECTED:ORDER_STATE_FILLED;
   }
   return key==ORDER_STATE?ORDER_STATE_CANCELED:0;
}
double HistoryAmount(const ulong ticket,const ENUM_ORDER_PROPERTY_DOUBLE key)
{
   if(key!=ORDER_VOLUME_CURRENT)return 0.03;
   if(ticket==42)return afterDelete;
   return partialReply==CANCELLED_PARTIAL?0.02:0;
}
bool FillHistory(const ulong identifier){return identifier==77 && partialReply!=MISSING_EXIT;}
int HistoryCount(){return partialReply==REDUCED_POSITION || partialReply==CONTRADICTORY_EXIT ||
   partialReply==REPLACED_CLOSED || partialReply==MATCHED_CLOSED?2:1;}
ulong HistoryTicket(const int index){return (partialReply==REPLACED_FILL || partialReply==REPLACED_CLOSED) && index==0?103:101+index;}
#define PositionsTotal OpenFills
#define PositionGetTicket FillPosition
#define PositionGetInteger PositionValue
#define PositionGetDouble PositionAmount
#define PositionGetString PositionText
#define HistorySelectByPosition FillHistory
#define HistoryDealsTotal HistoryCount
#define HistoryDealGetTicket HistoryTicket
#define HistoryDealGetInteger FillValue
#define HistoryDealGetDouble FillAmount
#define HistoryDealGetString FillText
#define OrderSelect FixtureSelect
#define OrderGetInteger OrderValue
#define OrderGetDouble OrderAmount
#define OrderGetString OrderText
#define HistoryOrderSelect HistoryAvailable
#define HistoryOrderGetInteger HistoryValue
#define HistoryOrderGetString HistoryText
#define HistoryOrderGetDouble HistoryAmount
#include "../Experts/ChuSniper/GuardianOrders.mqh"
#undef GuardianAccountRoot

// Only these synthetic quotes and recorded requests are used by this script.
// No broker check, deletion or submission is available to the order module.
double bid;
int checks=0,attempts=0,fixtureFailures=0;
MqlTradeRequest recorded;
bool Quote(const string symbol,MqlTick &q)
{
   q.bid=bid;q.ask=bid+0.02;q.time_msc=1;
   return symbol==_Symbol;
}
bool FixtureRules(BrokerRules &b)
{
   if(invalidRules){invalidRules=false;return false;} // e.g. a zero tick with no terminal error
   if(rollover==AT_FINAL_SCOPE && deleted && calls=="CDH")fixtureUTC=(datetime)chuClaims.expires;
   b.tick=0.01;b.point=0.01;b.stopGap=0.01;b.freezeGap=0;
   b.minVolume=0.01;b.stepVolume=0.01;b.maxVolume=100;b.limitVolume=0;
   b.orderModes=SYMBOL_ORDER_MARKET|SYMBOL_ORDER_LIMIT|SYMBOL_ORDER_STOP|SYMBOL_ORDER_SL|SYMBOL_ORDER_TP;
   b.tradeMode=SYMBOL_TRADE_MODE_FULL;b.execution=SYMBOL_TRADE_EXECUTION_INSTANT;b.filling=SYMBOL_FILLING_FOK;
   return true;
}
bool FixturePermissions(){return true;}
bool FixtureCheck(const MqlTradeRequest &request,MqlTradeCheckResult &check)
{
   calls+="C";checks++;recorded=request;
   if(rollover==AT_CHECK)fixtureUTC=(datetime)chuClaims.expires;
   return true;
}
// Only the order module sees these synthetic broker replies.
int fillReads=0;
bool FillAvailable(const ulong ticket)
{return ticket==101 && partialReply!=UNSEEN_FILL && (partialReply!=FILL_DISAPPEARS || ++fillReads==1);}
long FillValue(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key)
{
   if(key==DEAL_TIME_MSC)return fillMillis;
   if(key==DEAL_POSITION_ID)return 77;
   if(key==DEAL_ORDER)return ticket==102 || partialReply==WRONG_ORDER || partialReply==DONE_CONFLICT?44:43;
   if(key==DEAL_MAGIC)return (long)Magic;
   if(key==DEAL_TYPE)return (editSide<0)!=(partialReply==WRONG_FILL_SIDE || ticket==102)?DEAL_TYPE_SELL:DEAL_TYPE_BUY;
   if(key==DEAL_ENTRY)return ticket==102?DEAL_ENTRY_OUT:DEAL_ENTRY_IN;
   return 0;
}
bool FillValue(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key,long &value)
{
   if(partialReply==UNREADABLE_ENTRY && key==DEAL_ENTRY)return false;
   value=FillValue(ticket,key);
   return true;
}
double FillAmount(const ulong ticket,const ENUM_DEAL_PROPERTY_DOUBLE key)
{
   if(key!=DEAL_VOLUME)return 0;
   if(partialReply==UNKNOWN_DEAL_SIZE){SetUserError(9);return 0;}
   if(ticket==102 && (partialReply==MATCHED_CLOSED || partialReply==REPLACED_CLOSED))return 0.01;
   if(partialReply==SHORT_FILL || ticket==102)return 0.005;
   return partialReply==DONE_DEAL || partialReply==DONE_CONFLICT || partialReply==DONE_LINK ||
      partialReply==PARTIAL_FULL || partialReply==PLACED_FULL?0.03:0.01;
}
string FillText(const ulong ticket,const ENUM_DEAL_PROPERTY_STRING key){return key==DEAL_SYMBOL?_Symbol:"";}
int OpenFills(){return Unfilled() || partialReply==REPLACED_CLOSED || partialReply==MATCHED_CLOSED?0:1;}
ulong FillPosition(const int index){return index==0?77:0;}
long PositionValue(const ENUM_POSITION_PROPERTY_INTEGER key)
{
   if(key==POSITION_IDENTIFIER)return 77;
   if(key==POSITION_MAGIC)return (long)Magic;
   return (editSide<0)!=(partialReply==WRONG_POSITION_SIDE)?POSITION_TYPE_SELL:POSITION_TYPE_BUY;
}
double PositionAmount(const ENUM_POSITION_PROPERTY_DOUBLE key)
{
   if((key==POSITION_VOLUME && partialReply==UNKNOWN_POSITION_SIZE) ||
      (key==POSITION_TP && partialReply==UNKNOWN_POSITION_TP) ||
      (key==POSITION_SL && partialReply==UNKNOWN_POSITION_SL))
   {SetUserError(10);return 0;}
   if(key==POSITION_VOLUME)
   {
      if(partialReply==UNKNOWN_DEAL_SIZE)return 0.01;
      if(partialReply==EXCESS_POSITION)return 0.02;
      if(partialReply==REDUCED_POSITION || partialReply==MISSING_EXIT)return 0.005;
      return FillAmount(101,DEAL_VOLUME);
   }
   return key==POSITION_SL?(missingPositionStop || partialReply==MISSING_STOP?0:ReportedStop(false)):100+editSide;
}
string PositionText(const ENUM_POSITION_PROPERTY_STRING key){return key==POSITION_SYMBOL?_Symbol:"";}
bool FixtureSend(const MqlTradeRequest &request,MqlTradeResult &result)
{
   calls+="S";attempts++;recorded=request;
   if(request.action==TRADE_ACTION_MODIFY && editReply!=REJECT_EDIT)
   {
      if(editReply==REPORTED_EDIT)result.volume=0.02;
      if(editReply==SHORT_EDIT)result.volume=0.01;
      if(editReply==INVALID_EDIT)result.volume=-0.01;
      fixtureModified=true;result.order=editReply==WRONG_EDIT?43:42;result.retcode=TRADE_RETCODE_DONE;
      return true;
   }
   if(!acceptReplacement){result.retcode=TRADE_RETCODE_REJECT;return false;}
   remainderReads=0;replacementLive=true;result.order=43;result.retcode=TRADE_RETCODE_PLACED;
   if(partialReply==PLACED_VOLUME)result.volume=0.03;
   if(partialReply==SHORT_VOLUME)result.volume=0.01;
   if(partialReply==OVER_REPORTED)result.volume=0.04;
   if(!Unfilled())
   {
      if(partialReply==NO_REMAINDER || partialReply==DONE_DEAL || partialReply==DONE_CONFLICT || partialReply==DONE_LINK)replacementLive=false;
      if(partialReply==DONE_SHORT || partialReply==PLACED_SHORT)replacementLive=false;
      result.retcode=partialReply==DONE_DEAL || partialReply==DONE_CONFLICT || partialReply==DONE_SHORT || partialReply==DONE_LINK?TRADE_RETCODE_DONE:
                     partialReply==PLACED_PARTIAL || partialReply==PLACED_SHORT?TRADE_RETCODE_PLACED:TRADE_RETCODE_DONE_PARTIAL;
      result.deal=partialReply==NO_FILL_ID || partialReply==NO_IDS?0:101;
      if(partialReply==DEAL_ONLY || partialReply==DONE_DEAL || partialReply==NO_IDS)result.order=0;
      result.volume=partialReply==UNKNOWN_DEAL_SIZE?0.01:FillAmount(101,DEAL_VOLUME);
      if(request.action==TRADE_ACTION_DEAL)replacementLive=false;
      if(partialReply==DONE_REPORTED_SHORT){result.retcode=TRADE_RETCODE_DONE;result.deal=0;}
      if(partialReply==PLACED_FULL)result.retcode=TRADE_RETCODE_PLACED;
      if(partialReply==MARKET_HISTORY || partialReply==UNRELATED_HISTORY || partialReply==CANCELLED_PARTIAL ||
         partialReply==PENDING_HISTORY || partialReply==REJECTED_HISTORY)
      {result.retcode=TRADE_RETCODE_DONE;result.deal=0;result.volume=0.03;replacementLive=false;}
   }
   return true;
}
bool FixtureTrade::OrderDelete(const ulong ticket)
{
   calls+="D";
   if(ticket!=42 || !Active(ticket))return false;
   deleted=true;
   if(rollover==AT_DELETE)fixtureUTC=(datetime)chuClaims.expires;
   return true;
}
datetime BrokerSecond(){return 1000;}
#define TimeCurrent BrokerSecond
#define HistoryDealSelect FillAvailable
#define OrderCheck FixtureCheck
#define OrderSend FixtureSend
#define TradePermissionsAllowed FixturePermissions
#define SymbolInfoTick Quote
#define ReadBrokerRules FixtureRules
#include "../Experts/ChuSniper/Orders.mqh"
#undef TimeCurrent
#undef OrderSelect
#undef OrderGetInteger
#undef OrderGetDouble
#undef OrderGetString
#undef HistoryOrderSelect
#undef HistoryOrderGetInteger
#undef HistoryOrderGetString
#undef HistoryOrderGetDouble
#undef HistorySelectByPosition
#undef HistoryDealsTotal
#undef HistoryDealGetTicket
#undef HistoryDealSelect
#undef HistoryDealGetInteger
#undef HistoryDealGetString
#undef HistoryDealGetDouble
#undef PositionsTotal
#undef PositionGetTicket
#undef PositionGetInteger
#undef PositionGetDouble
#undef PositionGetString
#undef OrderCheck
#undef OrderSend
#undef TradePermissionsAllowed
#undef ReadBrokerRules
#include "../Experts/ChuSniper/TradeManagement.mqh"
#include "../Experts/ChuSniper/Panel.mqh"
#undef SymbolInfoTick
#include "../Experts/ChuSniper/ChartInteraction.mqh"
#include "../Experts/ChuSniper/PanelPersistence.mqh"

void Check(const bool ok,const string label)
{
   if(!ok)fixtureFailures++;
   Print(ok?"PASS ":"FAIL ",label);
}
void CheckConfirmation(const int side,const bool initialStop,const bool crossed)
{
   checks=0;attempts=0;
   tradeSide=side;pendingOrderMode=true;orderPrepared=true;riskMode=2;
   savedRiskText="0.02";csmPlannedEntry=100;plannedStopLoss=100-side;plannedTakeProfit=100+2*side;
   bid=100-(side>0?0.02:0)+(initialStop?-side:side)*0.10;
   RenderPanel();
   string direction=side>0?"Buy ":"Sell ";
   string before="Confirmar "+direction+(initialStop?"Stop":"Limit");
   string after="Confirmar "+direction+(initialStop!=crossed?"Stop":"Limit");
   bool ok=PanelInputText("send")==before;
   if(crossed)bid+=(initialStop?side:-side)*0.20;
   SubmitOrder();
   if(crossed)
   {
      ok=ok && checks==0 && attempts==0 && StringFind(csmPanelStatus,"confirma de nuevo")>=0;
      RenderPanel();
      ok=ok && PanelInputText("send")==after;
      SubmitOrder();
   }
   Check(ok && checks==1 && attempts==1 && "Confirmar "+OrderTypeCaption(recorded.type)==after,
         before+" to "+after);
}
void CheckActivation(const bool pending,const int side,const ChuLicenseStatus previous)
{
   bid=100;tradeSide=side;riskMode=2;pendingOrderMode=pending;orderPrepared=true;
   csmPlannedEntry=pending?100+side:(side>0?100.02:100);
   plannedStopLoss=csmPlannedEntry-side;plannedTakeProfit=csmPlannedEntry+2*side;
   savedRiskText="0.02";stopDistancePoints=100;
   chuLicenseStatus=previous;
   RenderPanel();
   bool ok=PanelInputText("send")==ChuLicenseCaption(previous);
   checks=0;attempts=0;
   SubmitOrder();
   ok=ok && checks==0 && attempts==0 && StringFind(csmPanelStatus,"confirma de nuevo")>=0;
   RenderPanel();
   ok=ok && StringFind(PanelInputText("send"),"Confirmar ")==0;
   SubmitOrder();
   Check(ok && checks==1 && attempts==1,ChuLicenseCaption(previous)+(side>0?" BUY":" SELL")+(pending?" pending":" market"));
}
void CheckConversion(const double remaining,const double cancelled,const bool replace)
{
   converting=true;deleted=false;checks=0;attempts=0;bid=100;
   fixtureBefore=remaining;afterDelete=cancelled;
   AdjustBrokerPendingOrder("Pending_42",99,101,100,103);
   bool ok=checks==1 && deleted && (replace?
      (attempts==1 && recorded.type==ORDER_TYPE_BUY_LIMIT && recorded.volume==remaining &&
       recorded.type_filling==ORDER_FILLING_RETURN):
      (attempts==0 && StringFind(csmPanelStatus,"NO creada")>=0));
   Check(ok,StringFormat("classic conversion %.8f cancelled %.8f",remaining,cancelled));
   converting=false;
}
// C check, D delete #42, H select canceled history, S send replacement.
// The paper broker would accept every replacement, even an unauthorized one.
void CheckLicenseWindow(const string label,const datetime start,const ConversionClock moment,
                        const string expectedCalls,const string expectedStatus)
{
   converting=acceptReplacement=true;deleted=replacementLive=false;
   checks=attempts=0;calls="";bid=100;fixtureBefore=afterDelete=0.03;
   chuClaims.issued=100;chuClaims.expires=200;
   fixtureUTC=start;rollover=moment;csmPanelStatus="";
   AdjustBrokerPendingOrder("Pending_42",99,101,100,103);
   bool removed=StringFind(expectedCalls,"D")>=0,replaced=StringFind(expectedCalls,"S")>=0;
   bool ok=calls==expectedCalls && checks==(expectedCalls==""?0:1) && attempts==(replaced?1:0) &&
      deleted==removed && Active(42)==!removed && Active(43)==replaced && csmPanelStatus==expectedStatus;
   if(removed && !replaced)
      ok=ok && PanelAlertCaption(csmPanelStatus,1)=="ALERTA: eliminada; nueva NO creada";
   if(checks>0)
      ok=ok && recorded.action==TRADE_ACTION_PENDING && recorded.type==ORDER_TYPE_BUY_LIMIT &&
         recorded.magic==Magic && recorded.symbol==_Symbol && recorded.volume==0.03 &&
         recorded.price==99 && recorded.sl==98 && recorded.tp==101 && recorded.type_filling==ORDER_FILLING_RETURN;
   Check(ok,StringFormat("simulated %s calls=[%s] #42=%s #43=%s sends=%d | %s",label,calls,
         Active(42)?"intact":"deleted",Active(43)?"placed":"absent",attempts,csmPanelStatus));
   converting=acceptReplacement=replacementLive=false;rollover=STEADY;
   chuClaims.issued=1;chuClaims.expires=0;ChuRefreshLicense();
}
void CheckPendingReply(const PartialReply reply,const string outcome,const bool replace,const bool sell=false,
                       const bool orderStopGone=false,const bool positionStopGone=false)
{
   missingOrderStop=orderStopGone;missingPositionStop=positionStopGone;
   editSide=sell?-1:1;
   ENUM_ORDER_TYPE type=sell?ORDER_TYPE_SELL_LIMIT:ORDER_TYPE_BUY_LIMIT;
   converting=replace;acceptReplacement=true;deleted=replacementLive=false;partialReply=reply;fillReads=0;
   checks=attempts=0;calls="";bid=100;fixtureBefore=afterDelete=0.03;csmPanelStatus="";
   if(replace)AdjustBrokerPendingOrder("Pending_42",100-editSide,100+editSide,100,100+3*editSide);
   else
   {
      MqlTradeRequest request={};
      request.action=TRADE_ACTION_PENDING;request.type=type;
      request.symbol=_Symbol;request.magic=Magic;request.volume=0.03;
      request.price=100-editSide;request.sl=100-2*editSide;request.tp=100+editSide;request.type_filling=ORDER_FILLING_RETURN;
      SendProtectedEntry(request,sell?"Sell Limit":"Buy Limit",2,false);
   }
   bool partial=!Unfilled() && reply!=DONE_DEAL && reply!=DONE_CONFLICT && reply!=PENDING_HISTORY && reply!=DONE_LINK;
   string label=replace?"replacement ":"new pending ";
   label+=sell?"SELL ":"BUY ";
   if(orderStopGone)label+="missing order SL ";
   if(positionStopGone)label+="missing position SL ";
   bool remainder=Unfilled() || (partial && reply!=CANCELLED_PARTIAL && reply!=NO_REMAINDER && reply!=DONE_SHORT && reply!=PLACED_SHORT);
   Check(calls==(replace?"CDHS":"CS") && deleted==replace && !Active(42) && Active(43)==remainder &&
         recorded.type==type && recorded.volume==0.03 && recorded.sl==100-2*editSide && recorded.tp==100+editSide &&
         attempts==1 && (!partial || StringFind(csmPanelStatus,"parcial")>=0) && StringFind(csmPanelStatus,outcome)>=0,
         label+IntegerToString((int)reply)+" | "+csmPanelStatus);
   converting=acceptReplacement=replacementLive=false;partialReply=NONE_PARTIAL;editSide=1;
   missingOrderStop=missingPositionStop=false;
}
void CheckMarketReply(const PartialReply reply,const string outcome,const bool partial=false)
{
   acceptReplacement=true;partialReply=reply;fillReads=0;attempts=0;calls="";
   MqlTradeRequest request={};
   request.action=TRADE_ACTION_DEAL;request.type=ORDER_TYPE_BUY;
   request.symbol=_Symbol;request.magic=Magic;request.volume=0.03;
   request.price=99;request.sl=98;request.tp=101;
   SendProtectedEntry(request,"BUY",2,false);
   Check(calls=="CS" && attempts==1 && StringFind(csmPanelStatus,outcome)>=0 &&
         (StringFind(csmPanelStatus,"Riesgo est.")>=0)==(outcome==": protegida") &&
         StringFind(csmPanelStatus,"pendiente protegida")<0 && (!partial || StringFind(csmPanelStatus,"parcial")>=0),
         "market "+IntegerToString((int)reply)+" | "+csmPanelStatus);
   acceptReplacement=replacementLive=false;partialReply=NONE_PARTIAL;
}
void CheckMarketAction(const bool quick,const int side,const PartialReply reply)
{
   editSide=tradeSide=side;bid=side>0?98.98:101;
   riskMode=2;pendingOrderMode=false;orderPrepared=true;stopDistancePoints=100;rewardRiskRatio=2;
   csmPlannedEntry=100-side;plannedStopLoss=100-2*side;plannedTakeProfit=100+side;
   SetPanelInputText("riskval","0.03");
   RenderPanel();
   acceptReplacement=true;partialReply=reply;fillReads=0;attempts=0;calls="";
   if(quick)SubmitQuickMarket(side);
   else SubmitOrder();
   string label=quick?"quick":"manual";
   label+=side>0?" BUY":" SELL";
   Check(calls=="CS" && attempts==1 && recorded.action==TRADE_ACTION_DEAL && recorded.volume==0.03 &&
         recorded.type==(side>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL) && orderPrepared==quick &&
         StringFind(csmPanelStatus,"parcial")>=0 && StringFind(csmPanelStatus,"SL/TP no verificado")>=0 &&
         StringFind(csmPanelStatus,"Riesgo est.")<0,label+" | "+csmPanelStatus);
   acceptReplacement=replacementLive=false;partialReply=NONE_PARTIAL;editSide=1;
}
void CheckUnavailablePending(const bool replace,const int at)
{
   converting=true;deleted=false;checks=attempts=0;bid=100;editSide=1;fixtureBefore=0.02;
   pendingReads=0;checkPendingAt=at;calls="";csmPanelStatus="";
   AdjustBrokerPendingOrder("Pending_42",replace?99:102,101,100,103);
   Check(attempts==0 && !deleted && Active(42) && pendingReads==at && csmPanelStatus!="",
         (replace?"unavailable before replacement ":"unavailable before edit ")+IntegerToString(at));
   checkPendingAt=0;converting=false;
}
void CheckSameTypeEdit(const int side,const EditReply reply=REJECT_EDIT,const string outcome="")
{
   converting=true;deleted=false;checks=0;attempts=0;bid=100;editSide=side;fixtureBefore=0.02;editReply=reply;
   AdjustBrokerPendingOrder("Pending_42",100+2*side,100+side,100,100+3*side);
   Check(checks==1 && attempts==1 && !deleted && recorded.action==TRADE_ACTION_MODIFY &&
         recorded.order==42 && recorded.type_filling==ORDER_FILLING_RETURN &&
         (outcome=="" || StringFind(csmPanelStatus,outcome)>=0),IntegerToString((int)reply)+
         (side>0?" BUY edit ":" SELL edit ")+csmPanelStatus);
   converting=fixtureModified=false;editSide=1;editReply=REJECT_EDIT;
}
void CheckFixed(const string raw,const bool noStop,const bool valid)
{
   bid=100;tradeSide=1;riskMode=2;pendingOrderMode=false;orderPrepared=true;
   stopDistancePoints=noStop?0:100;
   plannedStopLoss=noStop?0:99.02;plannedTakeProfit=noStop?0:102.02;
   SetPanelInputText("riskval",raw);
   RenderPanel();
   string preview=PanelInputText("preview");
   bool shown=StringFind(preview,"invalidos")<0;
   checks=0;attempts=0;
   SubmitOrder();
   bool manual=checks==(valid?1:0) && attempts==checks && (!valid || recorded.volume==ParsePanelNumber(raw));
   checks=0;attempts=0;
   SubmitQuickMarket(-1);
   Check(shown==valid && manual && checks==(valid?1:0) && attempts==checks &&
         (!valid || recorded.volume==ParsePanelNumber(raw)),raw+(noStop?" fixed no SL":" fixed with SL"));
}
void CheckMissingIdentity()
{
   string known=pendingRoot;
   pendingRoot="";
   bid=100;checks=attempts=0;
   SubmitQuickMarket(1);
   Check(checks==1 && attempts==0 && csmPanelStatus=="Guardian: bloqueado",
         "unknown account prevents quick submission");
   RenderPanel();
   Check(PanelInputText("status")=="Guardian: bloqueado" &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)=="Guardian: bloqueado",
         "one blocked account message after a quick attempt");
   converting=true;deleted=false;checks=attempts=0;fixtureBefore=afterDelete=0.03;
   AdjustBrokerPendingOrder("Pending_42",99,101,100,103);
   Check(checks==1 && !deleted && attempts==0 && csmPanelStatus=="Guardian: bloqueado",
         "unknown account preserves original pending order");
   converting=false;
   pendingRoot=known;
}
void OnStart()
{
   string expert;
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      !ChartGetString(0,CHART_EXPERT_NAME,expert) || StringLen(expert)>0 || JournalEnabled ||
      StringLen(LicenseKey)>0 || StringLen(JournalOrigin)>0 || StringLen(JournalPairingCode)>0 ||
      SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE)!=0.01 || _Point!=0.01)
   {Print("SKIP pending fixture: use a free chart on a flat hedging demo with tick and point 0.01");return;}
   panelObjectPrefix=StringFormat("CSM_QA_%I64u_",GetMicrosecondCount());
   pendingRoot="synthetic\\";
   ResetPanelOperationalState();
   chuVerified=CHU_LICENSE_VALID;chuClaims.account=0;chuClaims.issued=1;chuClaims.expires=0;
   ChuRefreshLicense();
   for(int side=-1;side<=1;side+=2)
   {
      CheckConfirmation(side,true,false);
      CheckConfirmation(side,false,false);
      CheckConfirmation(side,true,true);
      CheckConfirmation(side,false,true);
   }
   CheckConversion(0.03,0.03,true);
   CheckConversion(0.02,0.02,true);
   CheckConversion(0.03,0.02,false);
   CheckConversion(0.03,-1,false);
   CheckConversion(0.03,0.02999999,false);
   string success="Pendiente #42 sustituida por #43";
   string warning="ALERTA: #42 eliminada; licencia no valida; nueva NO creada";
   CheckLicenseWindow("before issue",99,STEADY,"","License Not Yet Valid");
   CheckLicenseWindow("at issue",100,STEADY,"CDHS",success);
   CheckLicenseWindow("last valid second",199,STEADY,"CDHS",success);
   CheckLicenseWindow("expiry before delete",199,AT_CHECK,"C","License Expired");
   CheckLicenseWindow("expiry after delete",199,AT_DELETE,"CD",warning);
   CheckLicenseWindow("expiry during reconciliation",199,AT_HISTORY,"CDH",warning);
   CheckLicenseWindow("expiry during final scope check",199,AT_FINAL_SCOPE,"CDH",warning);
   chuOnline=true;
   CheckLicenseWindow("online last second",199,STEADY,"CDHS",success);
   CheckLicenseWindow("online loss before delete",199,AT_CHECK,"C","Journal: sin conexion");
   CheckLicenseWindow("online loss after delete",199,AT_DELETE,"CD",warning);
   CheckLicenseWindow("online loss during final scope",199,AT_FINAL_SCOPE,"CDH",warning);
   chuOnline=false;ChuRefreshLicense();
   for(int path=0;path<2;path++)
   {
      bool replace=path==1;
      failedLinkRead=1;
      CheckPendingReply(NONE_PARTIAL,"SL/TP no verificado",replace);
      failedLinkRead=2;
      CheckPendingReply(NONE_PARTIAL,"SL/TP no verificado",replace,true);
      failedLinkRead=3;
      CheckPendingReply(PLACED_LINK,"SL/TP no verificado",replace);
      CheckPendingReply(PLACED_LINK,"ALERTA:",replace,true,true);
      failedLinkRead=0;
      setupFraction=750;fillMillis=1000100;
      CheckPendingReply(VERIFIED_FILL,"SL/TP no verificado",replace);
      fillMillis=1000749;
      CheckPendingReply(VERIFIED_FILL,"SL/TP no verificado",replace,true);
      fillMillis=1000750;
      CheckPendingReply(VERIFIED_FILL,"SL/TP verificado",replace);
      fillMillis=1000751;
      CheckPendingReply(VERIFIED_FILL,"SL/TP verificado",replace,true);
      setupRevised=true;
      CheckPendingReply(VERIFIED_FILL,"SL/TP no verificado",replace);
      setupRevised=false;setupFraction=-1;
      CheckPendingReply(VERIFIED_FILL,"SL/TP no verificado",replace);
      setupFraction=0;fillMillis=1000000;
      setupSecond=900;
      CheckPendingReply(NONE_PARTIAL,"SL/TP no verificado",replace);
      CheckPendingReply(NONE_PARTIAL,"SL/TP no verificado",replace,true);
      CheckPendingReply(VERIFIED_FILL,"SL/TP no verificado",replace);
      setupSecond=0;
      CheckPendingReply(NONE_PARTIAL,"SL/TP no verificado",replace);
      setupSecond=1000;fillMillis=999999;
      CheckPendingReply(DONE_DEAL,"SL/TP no verificado",replace);
      fillMillis=1000000;
      CheckPendingReply(VERIFIED_FILL,"SL/TP verificado",replace);
      CheckPendingReply(MISSING_STOP,"ALERTA:",replace);
      CheckPendingReply(MISSING_REMAINDER_STOP,"ALERTA:",replace);
      CheckPendingReply(NO_FILL_ID,"SL/TP no verificado",replace);
      CheckPendingReply(WRONG_ORDER,"SL/TP no verificado",replace);
      CheckPendingReply(FILL_DISAPPEARS,"SL/TP no verificado",replace);
      CheckPendingReply(DEAL_ONLY,"SL/TP verificado",replace);
      CheckPendingReply(NO_IDS,"SL/TP no verificado",replace);
      CheckPendingReply(WRONG_POSITION_SIDE,"SL/TP no verificado",replace);
      CheckPendingReply(WRONG_FILL_SIDE,"SL/TP no verificado",replace);
      CheckPendingReply(WRONG_REMAINDER_TYPE,"SL/TP no verificado",replace);
      CheckPendingReply(NO_REMAINDER,"SL/TP no verificado",replace);
      CheckPendingReply(DONE_DEAL,replace?"#42 sustituida por #43":": protegida",replace);
      CheckPendingReply(DONE_CONFLICT,"SL/TP no verificado",replace);
      CheckPendingReply(UNSEEN_FILL,"SL/TP no verificado",replace);
      CheckPendingReply(PLACED_PARTIAL,"ALERTA:",replace);
      CheckPendingReply(SHORT_FILL,"SL/TP no verificado",replace);
      CheckPendingReply(DONE_SHORT,"SL/TP no verificado",replace);
      CheckPendingReply(PLACED_SHORT,"SL/TP no verificado",replace);
      CheckPendingReply(WRONG_SIZE,"SL/TP no verificado",replace);
      CheckPendingReply(PENDING_HISTORY,"SL/TP no verificado",replace);
      CheckPendingReply(WRONG_LINK,"SL/TP no verificado",replace);
      CheckPendingReply(NO_LINK,"SL/TP verificado",replace);
      CheckPendingReply(EXCESS_POSITION,"SL/TP no verificado",replace);
      CheckPendingReply(REDUCED_POSITION,"SL/TP verificado",replace);
      CheckPendingReply(MISSING_EXIT,"SL/TP no verificado",replace);
      CheckPendingReply(UNREADABLE_ENTRY,"SL/TP no verificado",replace);
      CheckPendingReply(CONTRADICTORY_EXIT,"SL/TP no verificado",replace);
      CheckPendingReply(CONTRADICTORY_EXIT,"SL/TP no verificado",replace,true);
      CheckPendingReply(DONE_LINK,"SL/TP no verificado",replace);
      CheckPendingReply(LINK_CHANGES,"SL/TP no verificado",replace);
      CheckPendingReply(REMAINDER_VANISHES,"SL/TP no verificado",replace);
      CheckPendingReply(STOP_REMOVED,"ALERTA:",replace);
      CheckPendingReply(VERIFIED_FILL,"SL/TP verificado",replace,true);
      CheckPendingReply(WRONG_LINK,"SL/TP no verificado",replace,true);
      CheckPendingReply(EXCESS_POSITION,"SL/TP no verificado",replace,true);
      CheckPendingReply(REDUCED_POSITION,"SL/TP verificado",replace,true);
      CheckPendingReply(MISSING_EXIT,"ALERTA: parcial",replace,false,true);
      CheckPendingReply(EXCESS_POSITION,"ALERTA: parcial",replace,true,true);
      CheckPendingReply(MISSING_EXIT,"ALERTA: parcial",replace,true,false,true);
      CheckPendingReply(WRONG_LINK,"ALERTA: parcial",replace,false,true);
      CheckPendingReply(LINK_CHANGES,"ALERTA: parcial",replace,true,false,true);
      CheckPendingReply(WRONG_ORDER,"ALERTA: parcial",replace,false,true);
      CheckPendingReply(WRONG_FILL_SIDE,"ALERTA: parcial",replace,true,true);
      CheckPendingReply(WRONG_POSITION_SIDE,"ALERTA: parcial",replace,false,true);
      CheckPendingReply(WRONG_REMAINDER_TYPE,"ALERTA: parcial",replace,true,false,true);
      CheckPendingReply(NO_FILL_ID,"ALERTA: parcial",replace,true,true);
      CheckPendingReply(WRONG_POSITION_SIDE,"SL/TP no verificado",replace,true,false,true);
      CheckPendingReply(WRONG_REMAINDER_TYPE,"SL/TP no verificado",replace,false,true);
      CheckPendingReply(NONE_PARTIAL,replace?"#42 sustituida por #43":"pendiente protegida",replace);
      CheckPendingReply(PLACED_LINK,"SL/TP no verificado",replace);
      CheckPendingReply(PLACED_NEW_LINK,"SL/TP no verificado",replace,true);
      CheckPendingReply(PLACED_LINK,"ALERTA:",replace,true,true);
      CheckPendingReply(PARTIAL_ON_READ,"parcial: SL/TP no verificado",replace);
      CheckPendingReply(LATE_STOP_LINK,"ALERTA: parcial",replace,true);
      CheckPendingReply(WRONG_SIZE,"ALERTA: parcial",replace,true,true);
      CheckPendingReply(CANCELLED_PARTIAL,"parcial: SL/TP no verificado",replace,true);
      CheckPendingReply(PLACED_VOLUME,"SL/TP no verificado",replace);
      CheckPendingReply(SHORT_VOLUME,"parcial: SL/TP no verificado",replace,true);
      CheckPendingReply(PLACED_VOLUME,"ALERTA:",replace,true,true);
      CheckPendingReply(UNKNOWN_POSITION_SIZE,"ALERTA: parcial",replace,false,false,true);
      CheckPendingReply(UNKNOWN_POSITION_TP,"ALERTA: parcial",replace,true,false,true);
      CheckPendingReply(UNKNOWN_POSITION_TP,"SL/TP no verificado",replace);
      CheckPendingReply(UNKNOWN_POSITION_SL,"SL/TP no verificado",replace,true);
      CheckPendingReply(UNKNOWN_ORDER_TP,"ALERTA: parcial",replace,false,true);
      CheckPendingReply(UNKNOWN_ORDER_SL,"SL/TP no verificado",replace,true);
      CheckPendingReply(UNKNOWN_DEAL_SIZE,"ALERTA: parcial",replace,true,false,true);
      CheckPendingReply(REPLACED_CLOSED,"SL/TP no verificado",replace);
      CheckPendingReply(MATCHED_CLOSED,"SL/TP no verificado",replace);
      CheckPendingReply(REPLACED_FILL,"SL/TP no verificado",replace);
      CheckPendingReply(REPLACED_FILL,"SL/TP no verificado",replace,true);
      CheckPendingReply(OVER_REPORTED,"SL/TP no verificado",replace);
      SampleStops(REQUESTED_STOP,RULES_UNAVAILABLE);
      CheckPendingReply(VERIFIED_FILL,"parcial: SL/TP no verificado",replace,true);
      SampleStops(REQUESTED_STOP,RULES_UNAVAILABLE,true);
      CheckPendingReply(VERIFIED_FILL,"parcial: SL/TP no verificado",replace);
      SampleStops(DIFFERENT_STOP,RULES_UNAVAILABLE,true);
      CheckPendingReply(NONE_PARTIAL,"ALERTA:",replace,true);
   }
   CheckMarketReply(DONE_DEAL,": protegida");
   SampleStops(REQUESTED_STOP,RULES_UNAVAILABLE);
   CheckMarketReply(DONE_DEAL,"SL/TP no verificado");
   SampleStops(RULES_UNAVAILABLE,REQUESTED_STOP);
   CheckMarketReply(DONE_DEAL,"SL/TP no verificado");
   SampleStops(DIFFERENT_STOP,RULES_UNAVAILABLE);
   CheckMarketReply(DONE_DEAL,"ALERTA:");
   SampleStops(RULES_UNAVAILABLE,DIFFERENT_STOP);
   CheckMarketReply(DONE_DEAL,"ALERTA:");
   SampleStops(REQUESTED_STOP,RULES_UNAVAILABLE);
   CheckMarketReply(VERIFIED_FILL,"SL/TP no verificado",true);
   CheckMarketReply(DONE_CONFLICT,"SL/TP no verificado");
   CheckMarketReply(VERIFIED_FILL,"SL/TP verificado",true);
   CheckMarketReply(NO_FILL_ID,"SL/TP no verificado",true);
   CheckMarketReply(UNSEEN_FILL,"SL/TP no verificado",true);
   CheckMarketReply(MARKET_HISTORY,"SL/TP no verificado");
   CheckMarketReply(UNRELATED_HISTORY,"SL/TP no verificado");
   CheckMarketReply(REJECTED_HISTORY,"SL/TP no verificado");
   CheckMarketReply(DONE_SHORT,"SL/TP no verificado",true);
   CheckMarketReply(PLACED_SHORT,"SL/TP no verificado",true);
   CheckMarketReply(DONE_REPORTED_SHORT,"SL/TP no verificado",true);
   CheckMarketReply(PARTIAL_FULL,"SL/TP no verificado",true);
   CheckMarketReply(PLACED_FULL,": protegida");
   CheckMarketReply(MISSING_STOP,"ALERTA: parcial",true);
   for(int side=-1;side<=1;side+=2)
   {
      CheckMarketAction(false,side,DONE_SHORT);
      CheckMarketAction(true,side,PLACED_SHORT);
      CheckMarketAction(false,side,NO_FILL_ID);
      CheckMarketAction(true,side,UNSEEN_FILL);
   }
   CheckSameTypeEdit(1);CheckSameTypeEdit(-1);
   CheckUnavailablePending(false,1);CheckUnavailablePending(true,1);
   CheckUnavailablePending(false,2);CheckUnavailablePending(true,2);
   CheckUnavailablePending(true,3);
   CheckSameTypeEdit(1,REPORTED_EDIT,"no verificado");
   CheckSameTypeEdit(-1,SHORT_EDIT,"parcial: SL/TP no verificado");
   CheckSameTypeEdit(-1,INVALID_EDIT,"no verificado");
   CheckSameTypeEdit(1,CLEAN_EDIT,"modificada");
   CheckSameTypeEdit(-1,UNEXPLAINED_EDIT,"no verificados");
   CheckSameTypeEdit(1,FILL_DURING_EDIT,"parcial");
   CheckSameTypeEdit(-1,STOP_GONE_EDIT,"ALERTA:");
   CheckSameTypeEdit(1,UNKNOWN_TP_EDIT,"ALERTA:");
   CheckSameTypeEdit(-1,UNKNOWN_SL_EDIT,"no verificados");
   CheckSameTypeEdit(1,WRONG_EDIT,"no verificados");
   CheckSameTypeEdit(-1,PARTIAL_EDIT,"parcial: orden modificada");
   CheckSameTypeEdit(1,PARTIAL_SL_EDIT,"ALERTA: parcial");
   CheckSameTypeEdit(-1,PARTIAL_LINK_EDIT,"parcial: SL/TP no verificado");
   ChuLicenseStatus captions[]={CHU_LICENSE_MISSING,CHU_LICENSE_UNCONFIGURED,CHU_LICENSE_ACCOUNT,
      CHU_LICENSE_EXPIRED,CHU_LICENSE_NOT_YET,CHU_LICENSE_INVALID};
   for(int k=0;k<ArraySize(captions);k++)
      for(int side=-1;side<=1;side+=2)
      {
         CheckActivation(true,side,captions[k]);
         CheckActivation(false,side,captions[k]);
      }
   panelMinimized=true;RenderPanel();checks=0;attempts=0;
   SubmitQuickMarket(1);
   Check(checks==1 && attempts==1,"licensed compact quick action stays immediate");
   CheckMissingIdentity();
   panelMinimized=false;
   for(int i=0;i<2;i++)
   {
      CheckFixed("0.01",i==1,true);
      CheckFixed("0,02",i==1,true);
      CheckFixed("0.015",i==1,false);
      CheckFixed("0.010000001",i==1,false);
      CheckFixed("0,010000001",i==1,false);
      CheckFixed("0.009999999999",i==1,false);
   }
   ObjectsDeleteAll(0,panelObjectPrefix);
   Check(unexpectedCalls==0,"no file opens, writes, HTTP or position changes requested");
   Print("Pending fixture failures: ",fixtureFailures);
}
