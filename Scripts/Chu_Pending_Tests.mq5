#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
#include "../Experts/ChuSniper/LicenseRuntime.mqh"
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
bool converting=false,deleted=false;
int editSide=1;
double fixtureBefore=0,afterDelete=0;
bool Active(const ulong ticket){return ticket==42 && converting && !deleted;}
long OrderValue(const ENUM_ORDER_PROPERTY_INTEGER key)
{
   if(key==ORDER_TYPE)return editSide>0?ORDER_TYPE_BUY_STOP:ORDER_TYPE_SELL_STOP;
   if(key==ORDER_MAGIC)return (long)Magic;
   return 0;
}
string OrderText(const ENUM_ORDER_PROPERTY_STRING key){return key==ORDER_SYMBOL?_Symbol:"";}
double OrderAmount(const ENUM_ORDER_PROPERTY_DOUBLE key)
{
   if(key==ORDER_PRICE_OPEN)return 100+editSide;
   if(key==ORDER_SL)return 100;
   if(key==ORDER_TP)return 100+3*editSide;
   return fixtureBefore;
}
bool HistoryAvailable(const ulong ticket){return ticket==42 && deleted && afterDelete>=0;}
long HistoryValue(const ulong ticket,const ENUM_ORDER_PROPERTY_INTEGER key)
{return key==ORDER_STATE?ORDER_STATE_CANCELED:0;}
double HistoryAmount(const ulong ticket,const ENUM_ORDER_PROPERTY_DOUBLE key)
{return key==ORDER_VOLUME_CURRENT?afterDelete:0.03;}
#define OrderSelect Active
#define OrderGetInteger OrderValue
#define OrderGetDouble OrderAmount
#define OrderGetString OrderText
#define HistoryOrderSelect HistoryAvailable
#define HistoryOrderGetInteger HistoryValue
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
   b.tick=0.01;b.point=0.01;b.stopGap=0.01;b.freezeGap=0;
   b.minVolume=0.01;b.stepVolume=0.01;b.maxVolume=100;b.limitVolume=0;
   b.orderModes=SYMBOL_ORDER_MARKET|SYMBOL_ORDER_LIMIT|SYMBOL_ORDER_STOP|SYMBOL_ORDER_SL|SYMBOL_ORDER_TP;
   b.tradeMode=SYMBOL_TRADE_MODE_FULL;b.execution=SYMBOL_TRADE_EXECUTION_INSTANT;b.filling=SYMBOL_FILLING_FOK;
   return true;
}
bool FixturePermissions(){return true;}
bool FixtureCheck(const MqlTradeRequest &request,MqlTradeCheckResult &check)
{checks++;recorded=request;return true;}
bool FixtureSend(const MqlTradeRequest &request,MqlTradeResult &result)
{attempts++;recorded=request;result.retcode=TRADE_RETCODE_REJECT;return false;}
class FixtureTrade
{
public:
   bool OrderDelete(const ulong ticket){deleted=Active(ticket);return deleted;}
   uint ResultRetcode(){return TRADE_RETCODE_DONE;}
   void Result(MqlTradeResult &result){result.retcode=TRADE_RETCODE_REJECT;}
};
FixtureTrade paper;
#define trade paper
#define OrderCheck FixtureCheck
#define OrderSend FixtureSend
#define TradePermissionsAllowed FixturePermissions
#define SymbolInfoTick Quote
#define ReadBrokerRules FixtureRules
#include "../Experts/ChuSniper/Orders.mqh"
#undef OrderSelect
#undef OrderGetInteger
#undef OrderGetDouble
#undef OrderGetString
#undef HistoryOrderSelect
#undef HistoryOrderGetInteger
#undef HistoryOrderGetDouble
#undef trade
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
void CheckSameTypeEdit(const int side)
{
   converting=true;deleted=false;checks=0;attempts=0;bid=100;editSide=side;fixtureBefore=0.02;
   AdjustBrokerPendingOrder("Pending_42",100+2*side,100+side,100,100+3*side);
   Check(checks==1 && attempts==1 && !deleted && recorded.action==TRADE_ACTION_MODIFY &&
         recorded.order==42 && recorded.type_filling==ORDER_FILLING_RETURN,
         side>0?"BUY edit return filling":"SELL edit return filling");
   converting=false;editSide=1;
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
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      StringLen(ChartGetString(0,CHART_EXPERT_NAME))>0 || JournalEnabled ||
      SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE)!=0.01 || _Point!=0.01)
   {Print("SKIP pending fixture: use a free chart on a flat hedging demo with tick and point 0.01");return;}
   panelObjectPrefix=StringFormat("CSM_QA_%I64u_",GetMicrosecondCount());
   pendingRoot=StringFormat("SJ007_T02_Pending_%I64u_%I64u\\",GetTickCount64(),GetMicrosecondCount());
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
   CheckSameTypeEdit(1);CheckSameTypeEdit(-1);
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
   Print("Pending fixture failures: ",fixtureFailures);
}
