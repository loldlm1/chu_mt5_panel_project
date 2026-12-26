#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
#include "../Experts/ChuSniper/LicenseRuntime.mqh"
#include "../Experts/ChuSniper/ChartStyle.mqh"
#include "../Experts/ChuSniper/ChartObjects.mqh"
#include "../Experts/ChuSniper/Positions.mqh"
#include "../Experts/ChuSniper/BrokerConstraints.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianOrders.mqh"
#include "../Experts/ChuSniper/Orders.mqh"

// A two-position basket and a recording adapter. The management module
// has no broker transport in this script. Only close commands are exercised.
int requests=0,exitFailures=0;
ulong currentPosition=0;
double secondVolume=0;
string scenario="";
bool First(){return currentPosition==1;}
bool Split(){return First() && scenario!="single";}
class RecordingTrade
{
public:
   bool PositionClosePartial(const ulong ticket,const double amount)
   {
      requests++;
      if(ticket==2)secondVolume=amount;
      return true;
   }
   bool PositionClose(const ulong ticket){return PositionClosePartial(ticket,ticket==1?0.10:1);}
   uint ResultRetcode(){return First() && scenario=="partial"?TRADE_RETCODE_DONE_PARTIAL:TRADE_RETCODE_DONE;}
   ulong ResultDeal(){return First()?(scenario=="wrong deal"?13:scenario=="order only"?0:11):21;}
   ulong ResultOrder(){return First() && scenario=="deal only"?0:currentPosition*100;}
   bool PositionModify(const ulong ticket,const double stop,const double target){return false;}
   string ResultRetcodeDescription(){return "";}
   void Result(MqlTradeResult &result){ZeroMemory(result);}
};
RecordingTrade recorder;
bool SimulatedPermissions(){return true;}
bool SimulatedCompletion(){return true;}
bool SelectTicket(const ulong ticket){currentPosition=ticket;return ticket==1 || ticket==2;}
int Basket(PositionRow &rows[],bool cached=false)
{
   ArrayResize(rows,2);
   for(int i=0;i<2;i++)
   {
      rows[i].id=i+1;rows[i].vol=i==0?0.1:1;
      rows[i].floatPL=i==0?30:100;rows[i].costKnown=scenario!="unknown cost";rows[i].cost=scenario=="fees"?-2:0;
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
   if(key==POSITION_VOLUME)return First()?0.10:1;
   if(key==POSITION_PROFIT)return (First()?30:100)+(scenario=="fees"?2:0);
   return 0;
}
string PositionText(const ENUM_POSITION_PROPERTY_STRING key){return _Symbol;}
bool SelectPositionHistory(const ulong key){return key==currentPosition+500;}
bool SelectDeal(const ulong ticket){return ticket==recorder.ResultDeal();}
int DealCount(){return !Split() || scenario=="short"?1:2;}
ulong DealAt(const int i){return (First()?11:21)+i;}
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
#define trade recorder
#define TradePermissionsAllowed SimulatedPermissions
#define TradeResultCompleted SimulatedCompletion
#define CollectManagedPositions Basket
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
#undef trade
#undef TradePermissionsAllowed
#undef TradeResultCompleted
#undef CollectManagedPositions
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
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",tradeSide>0?"BUY ":"SELL ",name,all?" close all":" target");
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
   Print("Exit fixture failures: ",exitFailures);
}
