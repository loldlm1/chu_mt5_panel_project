#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
#include "../Experts/ChuSniper/LicenseRuntime.mqh"
#include "../Experts/ChuSniper/ChartStyle.mqh"
#include "../Experts/ChuSniper/ChartObjects.mqh"
// Unit USD contract for the cent-boundary fixtures, regardless of chart symbol.
bool unitContract=false;
bool ProjectedProfit(ENUM_ORDER_TYPE side,string symbol,double volume,double entry,double level,double &value)
{
   if(!unitContract)return OrderCalcProfit(side,symbol,volume,entry,level,value);
   value=NormalizeDouble((side==ORDER_TYPE_BUY?level-entry:entry-level)*volume,2);
   return true;
}
#define OrderCalcProfit ProjectedProfit
#include "../Experts/ChuSniper/Positions.mqh"
#undef OrderCalcProfit
#include "../Experts/ChuSniper/BrokerConstraints.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianLease.mqh"
string exitFolder;
string FixtureRoot(){return exitFolder;}
#define GuardianAccountRoot FixtureRoot
#include "../Experts/ChuSniper/GuardianOrders.mqh"
#undef GuardianAccountRoot
#include "../Experts/ChuSniper/Orders.mqh"

// Synthetic baskets and a recording adapter. The management module
// has no broker transport in this script.
int requests=0,exitFailures=0;
ulong currentPosition=0,lastModified=0;
double secondVolume=0;
string scenario="";
double currentStop=101,currentTarget=110;
double currentSwap=0,currentCost=0;
double targetEntries[]={111,107,106,88};
double stepProfits[]={-0.30,0.10,0.20,10.00};
int targetCount=0;
const string deviceId="00000000-0000-0000-0000-000000000001";
bool First(){return currentPosition==1;}
bool Mixed(){return StringFind(scenario,"basket")==0;}
bool Split(){return First() && scenario!="single" && !Mixed();}
class RecordingTrade
{
public:
   bool PositionClosePartial(const ulong ticket,const double amount)
   {
      requests++;
      if(ticket==2)secondVolume=amount;
      return true;
   }
   bool PositionClose(const ulong ticket){return PositionClosePartial(ticket,Mixed()?0.01:ticket==1?0.10:1);}
   uint ResultRetcode()
   {
      if(unitContract)return TRADE_RETCODE_REJECT;
      return First() && scenario=="partial"?TRADE_RETCODE_DONE_PARTIAL:TRADE_RETCODE_DONE;
   }
   ulong ResultDeal(){return First()?(scenario=="wrong deal"?13:scenario=="order only"?0:11):currentPosition*10+1;}
   ulong ResultOrder(){return First() && scenario=="deal only"?0:currentPosition*100;}
   bool PositionModify(const ulong ticket,const double stop,const double target){requests++;lastModified=ticket;return false;}
   string ResultRetcodeDescription(){return "";}
   void Result(MqlTradeResult &result){ZeroMemory(result);result.retcode=TRADE_RETCODE_REJECT;}
};
RecordingTrade recorder;
bool SimulatedPermissions(){return true;}
bool SimulatedCompletion(){return true;}
bool SelectTicket(const ulong ticket)
{
   currentPosition=ticket;
   if(scenario=="basket zero steps")return ticket>=1 && ticket<=4;
   return ticket>=1 && ticket<=(ulong)(targetCount>0?targetCount:2);
}
int Basket(PositionRow &rows[],bool cached=false)
{
   if(scenario=="basket zero steps")
   {
      // The final minimum lot cannot be split to meet the 1.00 target.
      ArrayResize(rows,4);
      for(int i=0;i<4;i++)
      {
         ZeroMemory(rows[i]);rows[i].id=i+1;rows[i].vol=0.01;
         rows[i].floatPL=stepProfits[i];rows[i].costKnown=true;
      }
      return 4;
   }
   ArrayResize(rows,2);
   for(int i=0;i<2;i++)
   {
      ZeroMemory(rows[i]);
      rows[i].id=i+1;rows[i].vol=i==0?0.1:1;
      rows[i].floatPL=i==0?30:100;rows[i].costKnown=scenario!="unknown cost";rows[i].cost=scenario=="fees"?-2:0;
      if(Mixed())
      {
         rows[i].vol=i==1 && scenario=="basket rounded"?0.02:0.01;
         rows[i].floatPL=i==0?-5:15;rows[i].costKnown=i==0 || scenario!="basket unknown";
      }
   }
   return 2;
}
long PositionValue(const ENUM_POSITION_PROPERTY_INTEGER key)
{
   if(key==POSITION_IDENTIFIER)return (long)currentPosition+500;
   if(key==POSITION_MAGIC)return (long)Magic;
   return tradeSide>0?POSITION_TYPE_BUY:POSITION_TYPE_SELL;
}
double PositionAmount(const ENUM_POSITION_PROPERTY_DOUBLE key)
{
   if(key==POSITION_SWAP)return currentSwap;
   if(scenario=="basket zero steps" && key==POSITION_PROFIT)return stepProfits[currentPosition-1];
   if(Mixed() && key==POSITION_VOLUME)return !First() && scenario=="basket rounded"?0.02:0.01;
   if(Mixed() && key==POSITION_PROFIT)return First()?-5:15;
   if(key==POSITION_SL)return currentStop;
   if(key==POSITION_TP)return currentTarget;
   if(targetCount>0 && key==POSITION_PRICE_OPEN)return targetEntries[currentPosition-1];
   if(targetCount>0 && key==POSITION_VOLUME)return 0.1;
   if(key==POSITION_PRICE_OPEN)return 100;
   if(key==POSITION_VOLUME)return First()?0.10:1;
   if(key==POSITION_PROFIT)return (First()?30:100)+(scenario=="fees"?2:0);
   return 0;
}
string PositionText(const ENUM_POSITION_PROPERTY_STRING key){return _Symbol;}
bool SelectPositionHistory(const ulong key){return key==currentPosition+500;}
bool SelectDeal(const ulong ticket){return ticket==recorder.ResultDeal();}
int DealCount(){return !Split() || scenario=="short"?1:2;}
ulong DealAt(const int i){return currentPosition*10+1+i;}
long DealValue(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key)
{
   if(key==DEAL_ORDER)return ticket==12 && scenario=="unrelated order"?77:(long)currentPosition*100;
   if(key==DEAL_POSITION_ID)return ticket==12 && scenario=="wrong position"?22:(long)currentPosition+500;
   if(key==DEAL_TYPE)return tradeSide>0?DEAL_TYPE_SELL:DEAL_TYPE_BUY;
   return DEAL_ENTRY_OUT;
}
string DealText(const ulong ticket,const ENUM_DEAL_PROPERTY_STRING key){return _Symbol;}
double DealAmount(const ulong ticket,const ENUM_DEAL_PROPERTY_DOUBLE key)
{
   if(scenario=="basket zero steps" && key==DEAL_PROFIT)return stepProfits[currentPosition-1];
   if(Mixed() && key==DEAL_VOLUME)return 0.01;
   if(Mixed() && key==DEAL_PROFIT)return First()?-5:scenario=="basket rounded"?7.5:15;
   if(key==DEAL_VOLUME)return First()?(Split()?(ticket==11?0.02:0.08):0.10):secondVolume;
   if(scenario=="fees")
   {
      if(key==DEAL_PROFIT)return First()?(ticket==11?7:27):secondVolume*102;
      if(First() && key==DEAL_SWAP)return -0.5;
      if(First() && key==DEAL_COMMISSION)return -0.4;
      if(First() && key==DEAL_FEE)return -0.1;
   }
   if(key==DEAL_PROFIT)return First()?(Split()?(ticket==11?6:24):30):secondVolume*100;
   return 0;
}
bool DealAmount(const ulong ticket,const ENUM_DEAL_PROPERTY_DOUBLE key,double &value)
{value=DealAmount(ticket,key);return !(scenario=="missing fee" && key==DEAL_FEE);}
long OrderValue(const ulong ticket,const ENUM_ORDER_PROPERTY_INTEGER key)
{
   if(First() && scenario=="cancelled")return ORDER_STATE_CANCELED;
   if(First() && scenario=="outstanding")return ORDER_STATE_PARTIAL;
   return ORDER_STATE_FILLED;
}
bool OrderValue(const ulong ticket,const ENUM_ORDER_PROPERTY_INTEGER key,long &value)
{value=OrderValue(ticket,key);return true;}
bool Quote(const string symbol,MqlTick &q)
{
   q.bid=105;q.ask=105.02;q.time_msc=1;
   if(scenario=="moving SL")currentStop+=0.01;
   return symbol==_Symbol;
}
int PositionsForSide(PositionRow &rows[],const int direction,const bool cached=false)
{
   int n=targetCount>0?targetCount:1;
   ArrayResize(rows,n);
   for(int i=0;i<n;i++)
   {
      rows[i].id=i+1;rows[i].open=targetCount>0?targetEntries[i]:100;rows[i].vol=0.1;
      rows[i].stop=currentStop;rows[i].target=currentTarget;
      rows[i].cost=currentCost;rows[i].swap=currentSwap;rows[i].costKnown=true;
   }
   return n;
}
bool Begin(const MqlTradeRequest &request,GuardianAttempt &a)
{
   ZeroMemory(a);a.protectedMode=true;a.lock=INVALID_HANDLE;
   a.lease.device=deviceId;a.lease.policy=1;a.lease.ttl=600;
   a.lease.issuedTick=GetTickCount64();a.lease.issuedWall=(ulong)TimeGMT();
   a.reservation.id="synthetic";a.reservation.idea="idea-42";a.reservation.device=deviceId;
   a.reservation.action=TRADE_ACTION_SLTP;a.reservation.symbol=_Symbol;a.reservation.policy=1;
   a.reservation.positionIdentifier=501;a.reservation.volume=request.volume;
   a.reservation.stop=request.sl;a.reservation.tp=request.tp;
   return true;
}
bool Prepare(const MqlTradeRequest &request,GuardianAttempt &a)
{
   if(!GuardianMarkSending(a))return false;
   if(scenario=="changed TP")currentTarget=112;
   if(scenario=="changed SL")currentStop=102;
   return true;
}
#define SymbolInfoTick Quote
#define GuardianBegin Begin
#define GuardianReadyToSend Prepare
#define trade recorder
#define TradePermissionsAllowed SimulatedPermissions
#define TradeResultCompleted SimulatedCompletion
#define CollectManagedPositions Basket
#define CollectManagedPositionsForSide PositionsForSide
#define PositionSelectByTicket SelectTicket
#define PositionGetInteger PositionValue
#define PositionGetDouble PositionAmount
#define PositionGetString PositionText
#define HistorySelectByPosition SelectPositionHistory
#define HistoryOrderGetInteger OrderValue
#define HistoryDealSelect SelectDeal
#define HistoryDealsTotal DealCount
#define HistoryDealGetTicket DealAt
#define HistoryDealGetInteger DealValue
#define HistoryDealGetDouble DealAmount
#define HistoryDealGetString DealText
#include "../Experts/ChuSniper/TradeManagement.mqh"
#undef GuardianBegin
#undef GuardianReadyToSend
#undef SymbolInfoTick
#undef trade
#undef TradePermissionsAllowed
#undef TradeResultCompleted
#undef CollectManagedPositions
#undef CollectManagedPositionsForSide
#undef PositionSelectByTicket
#undef PositionGetInteger
#undef PositionGetDouble
#undef PositionGetString
#undef HistorySelectByPosition
#undef HistoryOrderGetInteger
#undef HistoryDealSelect
#undef HistoryDealsTotal
#undef HistoryDealGetTicket
#undef HistoryDealGetInteger
#undef HistoryDealGetDouble
#undef HistoryDealGetString
#include "../Experts/ChuSniper/Panel.mqh"
#include "../Experts/ChuSniper/ChartInteraction.mqh"
#include "../Experts/ChuSniper/PanelPersistence.mqh"

void CheckExit(const string name,const bool complete,const bool all=false)
{
   scenario=name;requests=0;secondVolume=0;currentPosition=0;
   savedAmountText="60";
   CloseManagedPositions(all);
   bool ok=complete?(requests==2 && MathAbs(secondVolume-0.30)<1e-10 && StringFind(csmPanelStatus,"Neto 60.00")==0):
      (requests==(all?2:1) && StringFind(csmPanelStatus,"sin confirmar")>=0);
   if(name=="unknown cost" && !all)ok=requests==0 && StringFind(csmPanelStatus,"costes")>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",tradeSide>0?"BUY ":"SELL ",name,all?" close all":" target");
}
void CheckProtection(const string name,const bool changed)
{
   scenario=name;tradeSide=1;requests=0;currentStop=101;currentTarget=110;
   exitFolder=StringFormat("SJ007_T02_Stop_%I64u_%I64u\\",GetTickCount64(),GetMicrosecondCount());
   if(GuardianReservationPath()!=exitFolder+"reservation" || FileIsExist(GuardianReservationPath()))
   {exitFailures++;Print("FAIL protection fixture root");return;}
   Print("Exit fixture folder: ",exitFolder);
   chuVerified=CHU_LICENSE_VALID;chuClaims.account=0;chuClaims.issued=1;chuClaims.expires=0;
   ChuRefreshLicense();
   ApplyResolvedStop(1,100,true,1,true);
   string event;
   bool ok=requests==(changed?0:1) && !FileIsExist(GuardianReservationPath()) &&
      GuardianReadRecord(GuardianDeviceRoot(deviceId)+(changed?"event-00000000000000000002.json":
                                                          "event-00000000000000000003.json"),event) &&
      StringFind(event,changed?"\"reservation_state\":\"cancelled\"":"\"reservation_state\":\"rejected\"")>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",name," after durable preparation");
}
void CheckTarget(const bool changed)
{
   scenario=changed?"moving SL":"stable SL";currentStop=101;currentTarget=110;
   requests=0;tradeSide=1;takeProfitSide=1;takeProfitPrice=112;takeProfitShown=true;
   ApplyTakeProfitTargets();
   bool ok=requests==(changed?0:1);
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",scenario," during TP update");
   takeProfitShown=false;
}
void CheckNetTarget(const string label,const double cost,const bool positive,const int count=0)
{
   // 0.1 lot from 100 to 108 earns 0.80 before costs. In a group the first
   // three results are -0.30, +0.10, +0.20. The recorder rejects the +2 first.
   scenario=label;requests=0;lastModified=0;tradeSide=takeProfitSide=1;takeProfitShown=true;
   currentStop=101;currentTarget=110;takeProfitPrice=108;currentSwap=count?0:-0.70;currentCost=cost;
   unitContract=true;targetCount=count;
   PositionRow rows[];PositionsForSide(rows,1);
   BrokerRules rules;MqlTick quote;ManagementPreview view;
   bool ready=ReadBrokerRules(rules) && Quote(_Symbol,quote);
   BuildManagementPreview(rows,true,true,1,takeProfitPrice,quote,rules,ready,true,view);
   ApplyTakeProfitTargets();
   bool ok=ready && view.known && view.canApply==positive && requests==(positive?1:0) &&
      (!positive || lastModified==(count?4:1));
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",label," preview and Apply");
   takeProfitShown=false;unitContract=false;currentSwap=currentCost=0;targetCount=0;
}
void CheckMixed(const string label,const string amount,const bool all,const int expected,const string message)
{
   scenario=label;requests=0;currentPosition=0;tradeSide=1;savedAmountText=amount;
   CloseManagedPositions(all);
   bool ok=requests==expected && StringFind(csmPanelStatus,message)>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",label," ",amount,all?" close all":" target"," requests=",requests," ",csmPanelStatus);
}
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      StringLen(ChartGetString(0,CHART_EXPERT_NAME))>0 || JournalEnabled ||
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN)!=0.01 || SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP)!=0.01)
   {Print("SKIP exit fixture: free chart, flat hedging demo and 0.01 minimum lot and step required");return;}
   CheckExit("single",true);
   CheckProtection("stable",false);
   CheckProtection("changed TP",true);
   CheckProtection("changed SL",true);
   CheckTarget(false);CheckTarget(true);
   CheckNetTarget("zero after swap and fee",-0.10,false);
   CheckNetTarget("negative after swap and fee",-0.105,false);
   CheckNetTarget("positive half cent after allocated fee",-0.095,true);
   CheckNetTarget("zero grouped target",0,false,3);
   CheckNetTarget("zero subset after rejection",0,true,4);
   CheckExit("split",true);
   CheckExit("short",false);
   CheckExit("cancelled",false);
   CheckExit("outstanding",false);
   CheckExit("partial",false);
   CheckExit("partial",false,true);
   CheckExit("fees",true);
   CheckExit("unknown cost",false);
   CheckExit("missing fee",false);
   CheckExit("wrong position",false);
   CheckExit("unrelated order",false);
   CheckExit("wrong deal",false);
   CheckExit("order only",true);
   CheckExit("deal only",true);
   tradeSide=-1;
   CheckExit("split",true);
   CheckMixed("basket","5",false,0,"revisa");
   CheckMixed("basket unknown","10",false,0,"revisa");
   CheckMixed("basket","10",false,2,"Neto 10.00");
   CheckMixed("basket rounded","5",false,2,"objetivo pendiente");
   CheckMixed("basket zero steps","1",false,0,"revisa");
   CheckMixed("basket","5",true,2,"Neto 10.00");
   Print("Exit fixture failures: ",exitFailures);
}
