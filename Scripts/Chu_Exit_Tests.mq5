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
// A synthetic open position exercises the real collector and fee allocation.
int openingFills=0;
bool reducedPosition=false,lateEntry=false;
double openingFee=0;
bool collectingPair=false;
int scopeSize=-1,paperIndex=-1;
bool changedTrailingTicket=false,changedTrailingId=false;
bool repeatedPosition=false,reversePositions=false;
int OpenCount(){return scopeSize>=0?scopeSize:collectingPair?2:openingFills?1:0;}
ulong OpenTicket(const int i)
{
   ulong ticket=changedTrailingTicket?2:repeatedPosition?1:reversePositions?OpenCount()-i:i+1;
   if(i>=OpenCount() || !SelectTicket(ticket))return 0;
   paperIndex=i;
   return ticket;
}
#define PositionsTotal OpenCount
#define PositionGetTicket OpenTicket
#define PositionSelectByTicket SelectTicket
#define PositionGetInteger PositionValue
#define PositionGetDouble PositionAmount
#define PositionGetString PositionText
#define HistorySelectByPosition SelectPositionHistory
#define HistoryDealsTotal DealCount
#define HistoryDealGetTicket DealAt
#define HistoryDealGetInteger DealValue
#define HistoryDealGetDouble DealAmount
#define OrderCalcProfit ProjectedProfit
#include "../Experts/ChuSniper/Positions.mqh"
#undef OrderCalcProfit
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
#include "../Experts/ChuSniper/BrokerConstraints.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianLease.mqh"
string exitFolder;
string FixtureRoot(){return exitFolder;}
#define GuardianAccountRoot FixtureRoot
#include "../Experts/ChuSniper/GuardianClient.mqh"
// The inventory sees the same paper holding and history as the collector.
bool InventoryQuote(const string symbol,MqlTick &q)
{
   q.bid=100;q.ask=100;q.time=TimeTradeServer();
   return symbol==_Symbol;
}
// A pending order and a position may share the same numeric ticket.
int inventoryOrderCount=0;
bool repeatOrder=false;
ulong activeTicket=0;
int InventoryOrders(){return inventoryOrderCount;}
ulong InventoryOrder(const int i){activeTicket=repeatOrder?1:i+1;return activeTicket;}
bool InventorySelect(const ulong ticket){return ticket==activeTicket;}
string InventoryOrderText(const ENUM_ORDER_PROPERTY_STRING key){return _Symbol;}
long InventoryOrderValue(const ENUM_ORDER_PROPERTY_INTEGER key)
{
   if(key==ORDER_TYPE)return tradeSide>0?ORDER_TYPE_BUY_LIMIT:ORDER_TYPE_SELL_LIMIT;
   if(key==ORDER_TIME_SETUP_MSC)return 100000;
   return 0;
}
double InventoryOrderAmount(const ENUM_ORDER_PROPERTY_DOUBLE key)
{
   if(key==ORDER_VOLUME_CURRENT)return activeTicket==1?0.01:0.12;
   if(key==ORDER_PRICE_OPEN)return 100;
   if(key==ORDER_SL)return 100-10*tradeSide;
   return 0;
}
#define OrdersTotal InventoryOrders
#define OrderGetTicket InventoryOrder
#define OrderSelect InventorySelect
#define OrderGetInteger InventoryOrderValue
#define OrderGetString InventoryOrderText
#define OrderGetDouble InventoryOrderAmount
#define PositionsTotal OpenCount
#define PositionGetTicket OpenTicket
#define PositionSelectByTicket SelectTicket
#define PositionGetInteger PositionValue
#define PositionGetDouble PositionAmount
#define PositionGetString PositionText
#define SymbolInfoTick InventoryQuote
#define HistorySelectByPosition SelectPositionHistory
#define OrderCalcProfit ProjectedProfit
#include "../Experts/ChuSniper/GuardianFacts.mqh"
#undef OrderCalcProfit
#undef HistorySelectByPosition
#undef SymbolInfoTick
#undef OrdersTotal
#undef OrderGetTicket
#undef OrderSelect
#undef OrderGetInteger
#undef OrderGetString
#undef OrderGetDouble
#undef PositionsTotal
#undef PositionGetTicket
#undef PositionSelectByTicket
#undef PositionGetInteger
#undef PositionGetDouble
#undef PositionGetString
// The paper broker's grant belongs to one synthetic device. A changed
// sequence must still cancel the durable intent before any dispatch.
const string deviceId="00000000-0000-0000-0000-000000000001";
ulong confirmedSequence=0;
bool ExitPolicyCurrent(const string device,const ulong sequence)
{return device==deviceId && sequence!=0 && sequence==confirmedSequence;}
#define JournalPolicyCurrent ExitPolicyCurrent
#include "../Experts/ChuSniper/GuardianOrders.mqh"
#undef JournalPolicyCurrent
#undef GuardianAccountRoot
#include "../Experts/ChuSniper/Orders.mqh"

// Synthetic baskets and a recording adapter. The management module
// has no broker transport in this script.
int requests=0,exitFailures=0;
ulong currentPosition=0,lastModified=0,lastClosed=0,entryHistory=0;
double secondVolume=0;
double recordedVolumes[5];
string scenario="";
int targetQuotes=0,sideReads=0;
double currentStop=101,currentTarget=110;
double currentSwap=0,currentCost=0;
double targetEntries[]={111,107,106,88};
double stepProfits[]={-0.30,0.10,0.20,10.00};
int targetCount=0;
bool basketTP=false,moveQuote=false;
double winnerTarget=0;
int winnerQuotes=0,freezeQuote=0,afterWinner=0;
bool TrailPair()
{
   return scenario=="trailing alias" || scenario=="trailing distinct" ||
          scenario=="trailing peak" || scenario=="trailing cooldown";
}
bool First(){return currentPosition==1;}
bool Mixed(){return StringFind(scenario,"basket")==0;}
bool OffsetPair(){return StringFind(scenario,"basket offset")==0;}
bool SplitPair(){return scenario=="basket offset split" || scenario=="basket offset inverse";}
bool WinnerCosts(){return scenario=="basket offset winner";}
bool UnequalCosts(){return scenario=="basket offset unequal";}
bool SplitExits(){return scenario=="basket split exits";}
bool StepBasket(){return scenario=="basket zero steps" || SplitExits();}
bool PriorExit(){return StringFind(scenario,"prior ")==0;}
bool StaleExit(){return StringFind(scenario,"prior stale")==0;}
bool Split(){return First() && scenario!="single" && !Mixed() && (!PriorExit() || scenario=="prior fresh split");}
class RecordingTrade
{
public:
   bool PositionClosePartial(const ulong ticket,const double amount)
   {
      requests++;lastClosed=ticket;
      if(ticket>0 && ticket<5)recordedVolumes[(int)ticket]+=amount;
      if(ticket==2)secondVolume=amount;
      return true;
   }
   bool PositionClose(const ulong ticket)
   {return PositionClosePartial(ticket,PositionAmount(POSITION_VOLUME));}
   uint ResultRetcode()
   {
      if(unitContract)return TRADE_RETCODE_REJECT;
      return First() && scenario=="partial"?TRADE_RETCODE_DONE_PARTIAL:TRADE_RETCODE_DONE;
   }
   ulong ResultDeal()
   {
      if(!First())return currentPosition*1000+1;
      if(PriorExit())return StringFind(scenario,"order only")>=0?0:StaleExit()?41:11;
      return scenario=="wrong deal"?13:scenario=="order only"?0:11;
   }
   ulong ResultOrder()
   {
      if(First() && StringFind(scenario,"deal only")>=0)return 0;
      return First() && StaleExit()?90:currentPosition*100;
   }
   bool PositionModify(const ulong ticket,const double stop,const double target)
   {
      requests++;lastModified=ticket;
      if(!basketTP)return false;
      if(ticket==1)winnerTarget=target;
      else currentTarget=target;
      return true;
   }
   string ResultRetcodeDescription(){return "";}
   void Result(MqlTradeResult &result){ZeroMemory(result);result.retcode=TRADE_RETCODE_REJECT;}
};
RecordingTrade recorder;
bool SimulatedPermissions(){return true;}
bool SimulatedCompletion(){return true;}
bool SelectTicket(const ulong ticket)
{
   paperIndex=-1;currentPosition=ticket;
   if(StepBasket())return ticket>=1 && ticket<=4;
   return ticket>=1 && ticket<=(ulong)(targetCount>0?targetCount:2);
}
int OriginalBasket(PositionRow &rows[],bool cached=false)
{
   if(OffsetPair() || scopeSize>=0)
   {
      collectingPair=true;
      int n=CollectManagedPositionsForSide(rows,tradeSide,cached);
      collectingPair=false;
      return n;
   }
   if(StepBasket())
   {
      // The final minimum lot cannot be split to meet the 1.00 target.
      ArrayResize(rows,4);
      for(int i=0;i<4;i++)
      {
         ZeroMemory(rows[i]);rows[i].id=i+1;rows[i].identifier=i+501;rows[i].vol=SplitExits() && i==0?10:0.01;
         rows[i].gross=rows[i].floatPL=stepProfits[i];rows[i].costKnown=true;
      }
      return 4;
   }
   ArrayResize(rows,2);
   for(int i=0;i<2;i++)
   {
      ZeroMemory(rows[i]);
      rows[i].id=i+1;rows[i].identifier=i+501;rows[i].vol=i==0?0.1:1;
      rows[i].floatPL=i==0?30:100;rows[i].costKnown=scenario!="unknown cost";rows[i].cost=scenario=="fees"?-2:0;
      if(scenario=="shortfall unknown" && i==1)rows[i].costKnown=false;
      if(Mixed())
      {
         rows[i].vol=i==1 && scenario=="basket rounded"?0.02:0.01;
         rows[i].floatPL=i==0?-5:15;rows[i].costKnown=i==0 || scenario!="basket unknown";
      }
      rows[i].gross=rows[i].floatPL-rows[i].cost;
   }
   return 2;
}
// A recorded close reduces the paper inventory before the next request.
int Basket(PositionRow &rows[],bool cached=false)
{
   if(requests==0)for(int i=0;i<5;i++)recordedVolumes[i]=0;
   int count=OriginalBasket(rows,cached);
   if(count<=0 || !lastClosed || !requests)return count;
   int n=0;
   for(int i=0;i<count;i++)
   {
      int id=(int)rows[i].id;
      double original=rows[i].vol;
      double remaining=NormalizeDouble(original-recordedVolumes[id],8);
      if(remaining<=0)continue;
      if(n!=i)rows[n]=rows[i];
      rows[n].vol=remaining;
      if(remaining!=original)rows[n].cost*=remaining/original;
      n++;
   }
   ArrayResize(rows,n);
   return n;
}
long PositionValue(const ENUM_POSITION_PROPERTY_INTEGER key)
{
   if(key==POSITION_TYPE && scenario=="missing initial side" && ++sideReads==1)
   {SetUserError(7);return POSITION_TYPE_BUY;}
   if((key==POSITION_TYPE && scenario=="unknown direction") ||
      (key==POSITION_MAGIC && scenario=="unknown magic"))
   {SetUserError(5);return key==POSITION_TYPE?POSITION_TYPE_BUY:(long)Magic;}
   if(key==POSITION_TYPE && !First() && scenario=="unknown side")
   {SetUserError(3);return POSITION_TYPE_BUY;}
   if(key==POSITION_TYPE && First() && scenario=="unknown lower side")
   {SetUserError(3);return POSITION_TYPE_BUY;}
   if(key==POSITION_TYPE && !First() && scenario=="opposite duplicate")
      return tradeSide>0?POSITION_TYPE_SELL:POSITION_TYPE_BUY;
   if(key==POSITION_IDENTIFIER && changedTrailingId)return 503;
   if(key==POSITION_IDENTIFIER && scenario=="conflicting ticket" && paperIndex==1)return 502;
   if(key==POSITION_IDENTIFIER && (scenario=="duplicate live identifier" || scenario=="opposite duplicate" ||
      scenario=="foreign duplicate"))return 501;
   if(key==POSITION_IDENTIFIER && scenario=="unidentified foreign" && !First()){SetUserError(8);return 0;}
   if(key==POSITION_IDENTIFIER && scenario=="trailing alias" && currentPosition==2)return 501;
   if(key==POSITION_IDENTIFIER && !First() && scenario=="ambiguous higher pair")return 502;
   if(key==POSITION_IDENTIFIER)return (long)currentPosition+500;
   if(key==POSITION_MAGIC)return (long)Magic;
   return tradeSide>0?POSITION_TYPE_BUY:POSITION_TYPE_SELL;
}
double PositionAmount(const ENUM_POSITION_PROPERTY_DOUBLE key)
{
   if(!First() && ((key==POSITION_SL && scenario=="missing second SL") ||
      (key==POSITION_TP && scenario=="missing second TP"))){SetUserError(6);return 0;}
   if((key==POSITION_SL && scenario=="unknown SL") ||
      (key==POSITION_TP && scenario=="unknown TP"))
   {SetUserError(6);return 0;}
   if(scenario=="last SL unavailable" && targetQuotes>=3 && key==POSITION_SL)
   {SetUserError(4);return 0;}
   if(TrailPair() && key==POSITION_VOLUME)return 0.01;
   if(TrailPair() && key==POSITION_PRICE_OPEN)return 100;
   if(reducedPosition && key==POSITION_PROFIT)return 1;
   if(reducedPosition && key==POSITION_SL)return 100-30*tradeSide;
   if(reducedPosition && key==POSITION_TP)return 100+25*tradeSide;
   if(OffsetPair())
   {
      if(key==POSITION_VOLUME)return SplitPair() && First()?0.02:0.01;
      if(key==POSITION_PRICE_OPEN)return First()?100+tradeSide:100;
      if(UnequalCosts() && key==POSITION_PROFIT)return First()?-0.01:1.10;
      if(UnequalCosts() && key==POSITION_SWAP)return First()?-0.57:0;
      if(key==POSITION_PROFIT)return First()?(scenario=="basket offset inverse"?-0.30:-0.10):WinnerCosts()?0.80:0.65;
      if(key==POSITION_SWAP)return First()?(scenario=="basket offset inverse"?0:-0.20):WinnerCosts()?-0.10:0;
   }
   if(openingFills && key==POSITION_PRICE_OPEN)return takeProfitPrice-0.04*tradeSide;
   if(openingFills && key==POSITION_VOLUME)return 250;
   if(key==POSITION_SWAP && afterWinner==3 && First() && requests>0)return -0.40;
   if(key==POSITION_SWAP)return currentSwap;
   if(StepBasket() && key==POSITION_PROFIT)return stepProfits[currentPosition-1];
   if(SplitExits() && First() && key==POSITION_VOLUME)return 10;
   if(Mixed() && key==POSITION_VOLUME)return !First() && scenario=="basket rounded"?0.02:0.01;
   if(Mixed() && key==POSITION_PROFIT)return First()?-5:15;
   if(key==POSITION_SL && scenario=="BE recovery" && !First())return 105-2*tradeSide;
   if(key==POSITION_SL && scenario=="BE denial" && !First())return breakEvenPrice;
   if(key==POSITION_SL)return currentStop;
   if(key==POSITION_TP && basketTP && First())return winnerTarget;
   if(key==POSITION_TP)return currentTarget;
   if(targetCount>0 && key==POSITION_PRICE_OPEN)return targetEntries[currentPosition-1];
   if(targetCount>0 && key==POSITION_VOLUME)return 0.1;
   if(key==POSITION_PRICE_OPEN)return 100;
   if(key==POSITION_VOLUME)return First()?0.10:1;
   if(key==POSITION_PROFIT)return (First()?30:100)+(scenario=="fees"?2:0);
   return 0;
}
string PositionText(const ENUM_POSITION_PROPERTY_STRING key)
{
   return !First() && (scenario=="foreign duplicate" || scenario=="unidentified foreign")?_Symbol+"-other":_Symbol;
}
// Before a paper close, supply the opening history used to recheck fees.
// After it, return the recorded execution for that same position.
bool capturingOrders=false;
bool SelectPositionHistory(const ulong key)
{
   if(afterWinner==2 && key==501 && requests>0)return false;
   if(key<=500 || (scenario=="shortfall lost" && key==502 && lastClosed==1))return false;
   capturingOrders=false;
   entryHistory=key-500==lastClosed && !collectingPair && !openingFills?0:key-500;
   return entryHistory!=0 || key==currentPosition+500;
}
int OrderCount()
{
   capturingOrders=true;
   return PriorExit() && entryHistory==1?2:1;
}
ulong OrderAt(const int i){return i==0 || scenario=="prior repeated order"?entryHistory+500:90;}
bool SelectDeal(const ulong ticket){entryHistory=0;return ticket==recorder.ResultDeal();}
int DealCount()
{
   if(PriorExit() && (entryHistory?entryHistory==1:First()))
      return entryHistory || StaleExit()?2:Split()?4:3;
   if(openingFills)return openingFills;
   if(entryHistory && reducedPosition && scenario=="repeated reduction")return 4;
   if(entryHistory && reducedPosition)return lateEntry?2:3;
   if(entryHistory)return 1;
   if(OffsetPair())return First() && SplitPair()?2:1;
   if(SplitExits() && First())return 1000;
   return !Split() || scenario=="short"?1:2;
}
ulong DealAt(const int i)
{
   if(capturingOrders && entryHistory==1 && scenario=="prior repeated deal")return 40;
   if(!entryHistory && First() && scenario=="duplicate exit")return 11;
   if(PriorExit() && (entryHistory?entryHistory==1:First()))return i==0?40:i==1?41:11+i-2;
   if(entryHistory && !reducedPosition && !openingFills)return 4000+entryHistory;
   if(entryHistory && reducedPosition && scenario=="repeated entry" && i==1)return 81;
   if(entryHistory && reducedPosition)return i==0?81:i==1 && !lateEntry?82:83;
   return (First()?11:currentPosition*1000+1)+i;
}
long DealValue(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key)
{
   if(key==DEAL_TIME_MSC)return scenario=="prior early deal"?1000749:1000750;
   if(PriorExit() && (ticket==40 || ticket==41))
   {
      if(key==DEAL_ORDER)return ticket==40?501:90;
      if(key==DEAL_POSITION_ID)return 501;
      if(key==DEAL_TYPE)return (ticket==40)==(tradeSide>0)?DEAL_TYPE_BUY:DEAL_TYPE_SELL;
      return ticket==40?DEAL_ENTRY_IN:DEAL_ENTRY_OUT;
   }
   if(entryHistory && key==DEAL_POSITION_ID)return (long)entryHistory+500;
   if(entryHistory && !(reducedPosition && ticket==83))
   {
      if(key==DEAL_ORDER)return (long)entryHistory+500;
      if(key==DEAL_ENTRY)return DEAL_ENTRY_IN;
      if(key==DEAL_TYPE)return tradeSide>0?DEAL_TYPE_BUY:DEAL_TYPE_SELL;
   }
   if(key==DEAL_ORDER)return ticket==12 && scenario=="unrelated order"?77:(long)currentPosition*100;
   if(key==DEAL_POSITION_ID)return ticket==12 && scenario=="wrong position"?22:(long)currentPosition+500;
   if(key==DEAL_TYPE)return tradeSide>0?DEAL_TYPE_SELL:DEAL_TYPE_BUY;
   return DEAL_ENTRY_OUT;
}
bool DealValue(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key,long &value)
{value=DealValue(ticket,key);return true;}
string DealText(const ulong ticket,const ENUM_DEAL_PROPERTY_STRING key){return _Symbol;}
double DealAmount(const ulong ticket,const ENUM_DEAL_PROPERTY_DOUBLE key)
{
   if(PriorExit() && (ticket==40 || ticket==41))
   {
      if(key==DEAL_VOLUME)return ticket==40?0.20:0.10;
      return key==DEAL_PROFIT && ticket==41?10:0;
   }
   if(entryHistory && TrailPair())
   {
      if(key==DEAL_VOLUME)return 0.01;
      if(key==DEAL_PRICE)return 100;
      if(key==DEAL_SL && scenario=="trailing peak" && !changedTrailingId)return 100-10*tradeSide;
      if(key==DEAL_SL && !changedTrailingTicket && entryHistory!=2)return 100-2*tradeSide;
      return 0;
   }
   if(entryHistory && reducedPosition)
   {
      if(key==DEAL_VOLUME && scenario=="repeated reduction" && ticket==83)return 0.05;
      if(key==DEAL_VOLUME)return ticket==83 && scenario=="excess exit"?0.10000001:0.10;
      if(key==DEAL_PRICE)return 100;
      if(key==DEAL_SL)return 100-4*tradeSide;
      if(key==DEAL_FEE && ticket==82)return -4;
      return 0;
   }
   if(OffsetPair())
   {
      if(entryHistory)
      {
         if(key==DEAL_VOLUME)return SplitPair() && entryHistory==1?0.02:0.01;
         if(key!=DEAL_COMMISSION)return 0;
         if(entryHistory==1)return UnequalCosts()?-0.47:-0.30;
         return WinnerCosts()?-0.05:0;
      }
      if(key==DEAL_VOLUME)return 0.01;
      if(UnequalCosts())
      {
         if(key==DEAL_PROFIT)return First()?-0.01:1.10;
         if(key==DEAL_SWAP && First())return -0.57;
         return 0;
      }
      if(!First())
      {
         if(key==DEAL_PROFIT)return scenario=="basket offset shortfall"?0.63:WinnerCosts()?0.80:0.65;
         if(key==DEAL_SWAP && WinnerCosts())return -0.10;
         return 0;
      }
      if(!SplitPair())return key==DEAL_PROFIT?-0.10:key==DEAL_SWAP?-0.20:0;
      if(key==DEAL_PROFIT)return scenario=="basket offset inverse"?-0.05:-0.15;
      if(key==DEAL_SWAP && scenario=="basket offset inverse")return -0.10;
      return 0;
   }
   if(openingFills)
   {
      if(key==DEAL_VOLUME)return 250.0/openingFills;
      if(key==DEAL_COMMISSION)return -10.0/openingFills;
      if(key==DEAL_FEE && ticket==11)return openingFee;
      return 0;
   }
   if(entryHistory)
   {
      if(basketTP && afterWinner>0)
      {
         if(key==DEAL_VOLUME)return 0.10;
         if(key==DEAL_COMMISSION && entryHistory==1 && requests>0 && afterWinner==1)return -0.40;
         return 0;
      }
      if(key==DEAL_COMMISSION && scenario=="fees")return -2;
      if(key!=DEAL_VOLUME)return 0;
      if(SplitExits() && entryHistory==1)return 10;
      if(Mixed())return entryHistory==2 && scenario=="basket rounded"?0.02:0.01;
      return entryHistory==1?0.10:1;
   }
   if(First() && scenario=="duplicate exit")
      return key==DEAL_VOLUME?0.05:key==DEAL_PROFIT?15:0;
   if(SplitExits() && First())
   {
      if(key==DEAL_VOLUME)return 0.01;
      if(key==DEAL_SWAP)return 0.02;
      if(key==DEAL_PROFIT || key==DEAL_COMMISSION || key==DEAL_FEE)return -0.01;
      return 0;
   }
   if(StepBasket() && key==DEAL_PROFIT)return stepProfits[currentPosition-1];
   if(Mixed() && key==DEAL_VOLUME)return 0.01;
   if(Mixed() && key==DEAL_PROFIT)return First()?-5:scenario=="basket rounded"?7.5:15;
   if(key==DEAL_PROFIT && First() && StringFind(scenario,"shortfall ")==0)return ticket==11?4:16;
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
{value=DealAmount(ticket,key);return !(scenario=="missing fee" && !entryHistory && key==DEAL_FEE);}
long OrderValue(const ulong ticket,const ENUM_ORDER_PROPERTY_INTEGER key)
{
   if(key==ORDER_TIME_SETUP_MSC)return scenario=="prior early order"?999999:1000750;
   if(First() && scenario=="cancelled")return ORDER_STATE_CANCELED;
   if(First() && scenario=="outstanding")return ORDER_STATE_PARTIAL;
   return ORDER_STATE_FILLED;
}
bool OrderValue(const ulong ticket,const ENUM_ORDER_PROPERTY_INTEGER key,long &value)
{value=OrderValue(ticket,key);return true;}
bool PaperRules(BrokerRules &b)
{
   if(!ReadBrokerRules(b))return false;
   if(basketTP){b.stopGap=0.01;b.freezeGap=0.10;}
   return true;
}
bool Quote(const string symbol,MqlTick &q)
{
   q.bid=105;q.ask=105.02;q.time_msc=1;
   if(TrailPair())
   {
      bool nearEntry=scenario=="trailing peak"?changedTrailingId:
         scenario!="trailing cooldown" && scopeSize==1 && !changedTrailingTicket;
      double market=100+tradeSide*(nearEntry?1:5);
      q.bid=tradeSide>0?market:market-0.02;q.ask=q.bid+0.02;
   }
   if(reducedPosition && tradeSide<0){q.ask=95;q.bid=94.98;}
   if(scenario=="last SL unavailable" && ++targetQuotes==3)currentStop=101;
   if(scenario=="moving SL")currentStop+=0.01;
   if(basketTP)
   {
      winnerQuotes++;
      bool nearTarget=moveQuote && (scenario=="applied winner"?requests>0:winnerQuotes>=freezeQuote);
      double distance=nearTarget?0.05:1;
      q.bid=tradeSide>0?100-distance:100+distance-0.02;
      q.ask=q.bid+0.02;
   }
   return symbol==_Symbol;
}
int PositionsForSide(PositionRow &rows[],const int direction,const bool cached=false)
{
   if(afterWinner==4 && requests>0)scopeSize=1;
   if(openingFills || reducedPosition || scopeSize>=0)return CollectManagedPositionsForSide(rows,direction,cached);
   int n=targetCount>0?targetCount:1;
   ArrayResize(rows,n);
   for(int i=0;i<n;i++)
   {
      rows[i].id=i+1;rows[i].identifier=i+501;rows[i].open=targetCount>0?targetEntries[i]:100;rows[i].vol=0.1;
      rows[i].stop=currentStop;rows[i].target=basketTP && i==0?winnerTarget:currentTarget;
      rows[i].cost=currentCost;rows[i].swap=currentSwap;rows[i].costKnown=true;
   }
   return n;
}
bool Begin(const MqlTradeRequest &request,GuardianAttempt &a)
{
   if(scenario=="BE denial" || scenario=="BE recovery"){csmPanelStatus="Guardian: account_risk";return false;}
   ZeroMemory(a);a.protectedMode=true;a.lock=INVALID_HANDLE;
   a.lease.device=deviceId;a.lease.policy=1;a.lease.ttl=600;a.lease.sequence=confirmedSequence;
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
   if(scenario=="changed policy")confirmedSequence++;
   return true;
}
#define SymbolInfoTick Quote
#define ReadBrokerRules PaperRules
datetime ExitQuoteTime(){return 1000;}
#define TimeCurrent ExitQuoteTime
#define GuardianBegin Begin
#define GuardianReadyToSend Prepare
#define trade recorder
#define TradePermissionsAllowed SimulatedPermissions
#define TradeResultCompleted SimulatedCompletion
#define CollectManagedPositions Basket
#define CollectManagedPositionsForSide PositionsForSide
#define PositionsTotal OpenCount
#define PositionGetTicket OpenTicket
#define PositionSelectByTicket SelectTicket
#define PositionGetInteger PositionValue
#define PositionGetDouble PositionAmount
#define PositionGetString PositionText
#define HistorySelectByPosition SelectPositionHistory
#define HistoryOrdersTotal OrderCount
#define HistoryOrderGetTicket OrderAt
#define HistoryOrderGetInteger OrderValue
#define HistoryDealSelect SelectDeal
#define HistoryDealsTotal DealCount
#define HistoryDealGetTicket DealAt
#define HistoryDealGetInteger DealValue
#define HistoryDealGetDouble DealAmount
#define HistoryDealGetString DealText
#include "../Experts/ChuSniper/TradeManagement.mqh"
#undef TimeCurrent
#undef ReadBrokerRules
#undef GuardianBegin
#undef GuardianReadyToSend
#undef SymbolInfoTick
#undef trade
#undef TradePermissionsAllowed
#undef TradeResultCompleted
#undef CollectManagedPositions
#undef CollectManagedPositionsForSide
#undef PositionsTotal
#undef PositionGetTicket
#undef PositionSelectByTicket
#undef PositionGetInteger
#undef PositionGetDouble
#undef PositionGetString
#undef HistorySelectByPosition
#undef HistoryOrderGetTicket
#undef HistoryOrdersTotal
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
   lastClosed=0;
   if(all)CloseManagedPositions(true);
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
   if(!GuardianWriteRecord(exitFolder+"mode","protected")){exitFailures++;Print("FAIL protection mode");return;}
   chuVerified=CHU_LICENSE_VALID;chuClaims.account=0;chuClaims.issued=1;chuClaims.expires=0;
   ChuRefreshLicense();
   confirmedSequence=1;
   ApplyResolvedStop(1,100,true,1,true);
   confirmedSequence=0;
   string event;
   bool ok=requests==(changed?0:1) && !FileIsExist(GuardianReservationPath()) &&
      GuardianReadRecord(GuardianDeviceRoot(deviceId)+(changed?"event-00000000000000000002.json":
                                                          "event-00000000000000000003.json"),event) &&
      StringFind(event,changed?"\"reservation_state\":\"cancelled\"":"\"reservation_state\":\"rejected\"")>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",name," after durable preparation");
}
void CheckBEDenial(const int dir)
{
   // One retreat refused, one ticket already at the requested level.
   scenario="BE denial";tradeSide=breakEvenSide=dir;requests=0;targetCount=2;
   currentStop=dir>0?101:109;currentTarget=dir>0?110:95;
   breakEvenShown=true;breakEvenPrice=dir>0?100:110;
   ApplyBreakEvenStops();
   string grant="Guardian: v7 vigente";
   panelDrawScale=179.0/471;
   string caption=PanelStatusCaption(grant,csmPanelStatus,grant+" | "+csmPanelStatus,415);
   bool ok=requests==0 && StringFind(caption,"BE "+BESideCaption()+" 1/2")==0 &&
      StringFind(caption,"Guardian: account_risk")>=0 && PanelStatusFits(caption,415);
   currentStop=breakEvenPrice;
   ApplyBreakEvenStops();
   ok=ok && requests==0 && StringFind(csmPanelStatus,"Guardian:")<0 && StringFind(csmPanelStatus,"2 ig")>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",BESideCaption()," BE refusal and next action");
   breakEvenShown=false;targetCount=0;panelDrawScale=1;tradeSide=1;
}
// The second ticket has a better SL. After a failed side read it becomes
// visible before the click. Only a fresh preview may offer its retreat.
void CheckRecoveredBE(const int direction,const string missing,const bool repaint=false)
{
   scenario=missing;tradeSide=breakEvenSide=direction;
   groupMode=breakEvenShown=true;scopeSize=2;lastClosed=lastModified=0;requests=0;
   currentStop=105-4*direction;currentTarget=105+5*direction;breakEvenPrice=105-3*direction;
   PositionRow rows[];BrokerRules rules;MqlTick quote;
   int count=PositionsForSide(rows,direction);
   bool ready=PaperRules(rules) && Quote(_Symbol,quote);
   BuildManagementPreview(rows,count,true,false,direction,breakEvenPrice,quote,rules,ready,true,bePreview);
   bool offered=ready && (count<0 || bePreview.unknown==1) && ManagementApplyEnabled(false);
   scenario="BE recovery";
   if(repaint)
   {
      count=PositionsForSide(rows,direction);
      BuildManagementPreview(rows,count,true,false,direction,breakEvenPrice,quote,rules,ready,true,bePreview);
      offered=offered && count==2 && ManagementApplyEnabled(false);
   }
   ApplyPreviewedBE();
   bool retreatRequested=StringFind(csmPanelStatus,"Guardian: account_risk")>=0;
   bool ok=offered && requests==1 && lastModified==1 && retreatRequested==repaint;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",missing,
      repaint?" fresh BE can request retreat":" incomplete BE stays protective");
   scopeSize=-1;breakEvenShown=false;
}
void CheckLiveInventory(const int direction)
{
   tradeSide=direction;scopeSize=2;lastClosed=0;inventoryOrderCount=2;unitContract=true;
   currentStop=100-10*direction;
   for(int i=0;i<4;i++)
   {
      scenario=i==2?"duplicate live identifier":"inventory";
      repeatedPosition=i==1;repeatOrder=i==3;
      GuardianExposure rows[];string fingerprint;
      bool known=GuardianInventory(rows,fingerprint);
      bool ok=i==0?known && ArraySize(rows)==4 && rows[0].ticket==rows[2].ticket &&
         MathAbs(rows[3].risk.total.Value()-1.20)<1e-10:!known;
      if(!ok)exitFailures++;
      Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","account inventory case ",i);
   }
   repeatedPosition=repeatOrder=unitContract=false;scopeSize=-1;inventoryOrderCount=0;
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
// In the first snapshot the winner contributes +0.50 and the other
// position -0.20. A frozen target must no longer fund the second change.
void CheckWinner(const int direction,const bool matched,const bool moving,const bool afterMatch=false)
{
   double first=targetEntries[0],second=targetEntries[1];
   scenario=matched?"matched winner":"applied winner";
   tradeSide=takeProfitSide=direction;takeProfitShown=true;takeProfitPrice=100;
   targetEntries[0]=100-5*direction;targetEntries[1]=100+2*direction;
   currentStop=100-10*direction;currentTarget=100+10*direction;
   winnerTarget=matched?100:currentTarget;
   basketTP=unitContract=true;moveQuote=moving;targetCount=2;
   // The third quote precedes the first decision. The fourth tests
   // the next request after an existing target was matched.
   requests=winnerQuotes=0;freezeQuote=afterMatch?4:3;
   if(afterWinner>0){scopeSize=2;lastClosed=0;groupMode=true;}
   ApplyTakeProfitTargets();
   scopeSize=-1;
   bool halt=moving || (afterWinner>0 && afterWinner<5);
   bool ok=requests==(matched?0:1)+(halt?0:1) && winnerTarget==100 &&
      currentTarget==(halt?100+10*direction:100);
   if(matched && moving)
      ok=ok && StringFind(csmPanelStatus,afterMatch?"1/2":"0/2")>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",scenario,afterMatch?" after recognition":"",moving?" freezes":" steady quote"," change=",afterWinner);
   targetEntries[0]=first;targetEntries[1]=second;
   basketTP=unitContract=takeProfitShown=false;targetCount=0;
}
void CheckAbsentStop(const bool unreadable)
{
   scenario=unreadable?"last SL unavailable":"verified zero SL";
   targetQuotes=0;currentStop=0;currentTarget=110;
   requests=0;tradeSide=takeProfitSide=1;takeProfitPrice=112;takeProfitShown=true;
   ApplyTakeProfitTargets();
   bool ok=requests==(unreadable?0:1) && (!unreadable || currentStop==101);
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",scenario," during TP update");
   takeProfitShown=false;
}
void CheckStopRead(const string name,const int direction,const bool manual,const bool send)
{
   scenario=name;tradeSide=direction;requests=0;
   currentStop=name=="no SL"?0:105-4*direction;
   currentTarget=105+5*direction;
   // BUY proposal 100 against 101 is a retreat. SELL mirrors it.
   double wanted=105-(name=="unknown SL" || name=="retreat"?5:3)*direction;
   ApplyResolvedStop(1,wanted,manual,direction,manual);
   bool ok=requests==(send?1:0);
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",manual?"BE ":"trailing ",name);
}
void CheckNetTarget(const string label,const double cost,const bool positive,const int count=0,
                    const int fills=0,const int direction=1)
{
   // 0.1 lot from 100 to 108 earns 0.80 before costs. In a group the first
   // three results are -0.30, +0.10, +0.20. The recorder rejects the +2 first.
   scenario=label;requests=0;lastModified=0;tradeSide=takeProfitSide=direction;takeProfitShown=true;
   currentStop=105-4*direction;currentTarget=105+5*direction;takeProfitPrice=105+3*direction;
   currentSwap=count || fills?0:-0.70;currentCost=cost;openingFills=fills;openingFee=cost;
   unitContract=true;targetCount=count;
   PositionRow rows[];int selected=PositionsForSide(rows,direction);
   BrokerRules rules;MqlTick quote;ManagementPreview view;
   bool ready=ReadBrokerRules(rules) && Quote(_Symbol,quote);
   BuildManagementPreview(rows,selected,true,true,direction,takeProfitPrice,quote,rules,ready,true,view);
   ApplyTakeProfitTargets();
   bool ok=ready && view.known && view.canApply==positive && requests==(positive?1:0) &&
      (!positive || lastModified==(count?4:1));
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",label," preview and Apply");
   takeProfitShown=false;unitContract=false;currentSwap=currentCost=0;targetCount=openingFills=0;
}
void CheckMixed(const string label,const string amount,const bool all,const int expected,const string message,
                const int direction=1)
{
   scenario=label;requests=0;currentPosition=0;tradeSide=direction;savedAmountText=amount;
   lastClosed=0;
   if(all)CloseManagedPositions(true);
   CloseManagedPositions(all);
   bool ok=requests==expected && StringFind(csmPanelStatus,message)>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",label," ",amount,all?" close all":" target"," requests=",requests," ",csmPanelStatus);
}
void CheckAmbiguousClose(const int direction)
{
   scenario="duplicate live identifier";tradeSide=direction;groupMode=false;
   scopeSize=1;lastClosed=0;requests=0;closeConfirmationDeadline=0;
   CloseManagedPositions(true);
   scopeSize=2;
   CloseManagedPositions(true);
   bool held=requests==0;
   scopeSize=1;
   CloseManagedPositions(true);
   bool rearmed=requests==0;
   CloseManagedPositions(true);
   bool ok=held && rearmed && requests==1 && lastClosed==1;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","Individual ambiguous target needs fresh confirmation");
   scopeSize=-1;groupMode=true;
}
// Apply an already visible manual BE, then ask for an explicit close.
void CheckManagedTarget(const int direction,const string name,const bool grouped,const int count,const ulong expected)
{
   scenario=name;tradeSide=breakEvenSide=direction;groupMode=grouped;
   scopeSize=targetCount=count;repeatedPosition=name=="duplicate live ticket" || name=="conflicting ticket";
   currentStop=105-4*direction;currentTarget=105+5*direction;
   breakEvenShown=true;breakEvenPrice=105-3*direction;
   requests=0;lastModified=lastClosed=0;closeConfirmationDeadline=0;
   ApplyBreakEvenStops();
   bool stop=requests==(expected?1:0) && lastModified==expected;
   breakEvenShown=false;requests=0;
   CloseManagedPositions(true);CloseManagedPositions(true);
   bool ok=stop && requests==(expected?1:0) && lastClosed==expected &&
      (expected!=0 || StringFind(csmPanelStatus,"sin verificar")>=0);
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",grouped?"Grupo ":"Individual ",name,
      reversePositions?" reversed":" forward"," BE #",lastModified," close #",lastClosed," ",csmPanelStatus);
   repeatedPosition=false;targetCount=0;scopeSize=-1;groupMode=true;
}
void CheckTrailingIdentity(const int direction,const bool shared)
{
   scenario=shared?"trailing alias":"trailing distinct";tradeSide=direction;
   currentStop=100-10*direction;currentTarget=100+10*direction;
   ArrayResize(initialRiskCache,0);ArrayResize(trailingPositions,0);
   requests=0;lastModified=lastClosed=0;trailingMode=1;
   // First cache the verified risk below 1R, before ticket 2 appears.
   scopeSize=1;targetCount=3;
   UpdateTrailingStops();
   bool primed=requests==0 && trailingUnknown==0;
   scopeSize=3;
   UpdateTrailingStops();
   bool ok=primed && (shared?(requests==1 && lastModified==3 && trailingUnknown==2):
      (requests==2 && trailingNoSL==1 && trailingUnknown==0));
   if(shared)
   {
      // Only ticket 2 remains. Its verified opening stop is zero.
      changedTrailingTicket=true;scopeSize=1;requests=0;
      UpdateTrailingStops();
      ok=ok && requests==0 && trailingNoSL==1;
      changedTrailingTicket=false;
   }
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",scenario,reversePositions?" reversed":" forward",
      " requests=",requests," unknown=",trailingUnknown," no SL=",trailingNoSL);
   trailingMode=0;scopeSize=-1;targetCount=0;
   ArrayResize(initialRiskCache,0);ArrayResize(trailingPositions,0);
}
void CheckTrailingChange(const int direction,const bool rejected)
{
   scenario=rejected?"trailing cooldown":"trailing peak";tradeSide=direction;
   currentStop=100-10*direction;currentTarget=100+10*direction;
   requests=0;lastClosed=0;trailingMode=1;scopeSize=1;
   UpdateTrailingStops();
   bool primed=requests==(rejected?1:0) && trailingUnknown==0;
   // Same ticket, different position. Discard both the previous peak
   // and any delay after the paper broker's refusal.
   changedTrailingId=true;requests=0;
   ArrayResize(initialRiskCache,0);
   UpdateTrailingStops();
   bool ok=primed && requests==(rejected?1:0) && trailingUnknown==0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",scenario," reset on identity change");
   changedTrailingId=false;scopeSize=-1;trailingMode=0;
   ArrayResize(initialRiskCache,0);ArrayResize(trailingPositions,0);
}
void CheckCloseScope(const int direction,const bool grouped)
{
   scenario="scope";tradeSide=direction;groupMode=grouped;
   scopeSize=2;lastClosed=0;requests=0;
   CloseManagedPositions(true);
   bool armed=requests==0;
   // The highest ticket exits at TP between the two clicks.
   scopeSize=1;
   CloseManagedPositions(true);
   bool held=armed && requests==0 && StringFind(csmPanelStatus,"Posiciones cambiadas")==0;
   CloseManagedPositions(true);
   bool rearmed=requests==0;
   CloseManagedPositions(true);
   bool ok=held && rearmed && requests==1 && lastClosed==1;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",grouped?"Grupo":"Individual"," changed scope and fresh confirmation");
   scopeSize=-1;groupMode=true;
}
void CheckShortfall(const int direction,const string name,const bool percent,const int expected)
{
   scenario=name;tradeSide=direction;groupMode=true;percentTargetMode=percent;
   // Ticket 1 projects 30 but only pays 20. Ticket 2 projects 100.
   savedAmountText=percent?"23.07692307692308":"30";
   requests=0;lastClosed=0;secondVolume=0;
   CloseManagedPositions(false);
   bool ok=requests==expected;
   if(expected==0)ok=ok && StringFind(csmPanelStatus,"costes")>=0;
   if(expected==1)ok=ok && lastClosed==1 && StringFind(csmPanelStatus,"Neto 20.00 | objetivo pendiente")==0;
   if(expected==2)ok=ok && MathAbs(secondVolume-0.10)<1e-10 && StringFind(csmPanelStatus,"Neto 30.00")==0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",name,percent?" percentage":" money"," requests=",requests," ",csmPanelStatus);
   percentTargetMode=false;
}
// Two 0.10 entries (fees 0 and -4), one 0.10 exit. Missing only the
// second entry leaves no volume to explain the remaining live position.
void CheckReducedPosition(const int direction)
{
   scenario="reduced";tradeSide=direction;scopeSize=1;groupMode=false;
   reducedPosition=lateEntry=true;lastClosed=0;requests=0;
   unitContract=true;
   PositionRow rows[];
   bool unavailable=CollectManagedPositions(rows)==1 && rows[0].floatPL==EMPTY_VALUE &&
      CalculateBreakEvenPrice(rows,direction)==0 && ProfitAtPriceLevel(rows,100+10*direction,direction)==EMPTY_VALUE;
   if(!unavailable)exitFailures++;
   Print(unavailable?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","delayed fee hides floating and projected net and BE seed");
   // A manual level from a previous preview remains usable for protection.
   breakEvenShown=true;breakEvenSide=direction;breakEvenPrice=100;
   ApplyBreakEvenStops();
   bool attempted=requests==1 && lastModified==1;
   if(!attempted)exitFailures++;
   Print(attempted?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","manual BE tightening remains available");
   breakEvenShown=false;unitContract=false;requests=0;
   savedAmountText="1";percentTargetMode=false;
   CloseManagedPositions(false);
   bool held=requests==0;
   savedAmountText="100";percentTargetMode=true;
   CloseManagedPositions(false);
   held=held && requests==0;
   CloseManagedPositions(true);CloseManagedPositions(true);
   bool ok=held && requests==1 && lastClosed==1 && StringFind(csmPanelStatus,"sin confirmar")>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","delayed opening fill blocks targets but permits explicit close");
   lastClosed=0;requests=0;lateEntry=false;
   unitContract=true;
   bool restored=CollectManagedPositions(rows)==1 && rows[0].costKnown && rows[0].cost==-2 && rows[0].floatPL==-1 &&
      ProfitAtPriceLevel(rows,100+10*direction,direction)==-1 && CalculateBreakEvenPrice(rows,direction)==100+20*direction;
   CloseManagedPositions(false);
   ok=restored && requests==0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","restored opening fill allocates costs after exit");
   unitContract=true;lateEntry=true;takeProfitShown=true;takeProfitSide=direction;
   takeProfitPrice=100+10*direction;
   ApplyTakeProfitTargets();
   bool paused=requests==0 && StringFind(csmPanelStatus,"desconocida")>=0;
   lateEntry=false;
   ApplyTakeProfitTargets();
   ok=paused && requests==0 && StringFind(csmPanelStatus,"no positiva")>=0;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","TP requires verified positive net after exit");
   takeProfitShown=false;
   // At 0.10 lots, opening and current stop risk are both 3 before
   // fees. The restored charge of 2 raises total existing risk to 5.
   lateEntry=true;
   GuardianExposure inventory[];string fingerprint;
   bool unknown=!GuardianInventory(inventory,fingerprint);
   lateEntry=false;
   ok=unknown && GuardianInventory(inventory,fingerprint) && ArraySize(inventory)==1 && inventory[0].risk.total.Value()==5;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","Guardian waits for complete opening charges after exit");
   for(int missing=0;missing<2;missing++)
   {
      scenario=missing?"unknown TP":"unknown SL";
      BrokerRules rules;MqlTick quote;ManagementPreview be,tp;
      int selected=CollectManagedPositions(rows);
      bool ready=ReadBrokerRules(rules) && Quote(_Symbol,quote) && selected==1;
      BuildManagementPreview(rows,selected,true,false,direction,100,quote,rules,ready,true,be);
      BuildManagementPreview(rows,selected,true,true,direction,100+30*direction,quote,rules,ready,true,tp);
      ok=ready && be.unknown==1 && tp.unknown==1 && !be.canApply && !tp.canApply;
      requests=0;lastClosed=0;
      CloseManagedPositions(true);CloseManagedPositions(true);
      ok=ok && requests==1 && lastClosed==1;
      if(!ok)exitFailures++;
      Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",scenario," withholds previews but permits explicit close");
   }
   lastClosed=0;
   trailingMode=1;
   if(direction>0)
   {
      scenario="missing initial side";requests=0;sideReads=0;
      ArrayResize(initialRiskCache,0);
      UpdateTrailingStops();
      ok=requests==0;
      if(!ok)exitFailures++;
      Print(ok?"PASS ":"FAIL ","1R skips unreadable initial side");
   }
   // Both corrupted selections still balance to the visible 0.10 lots.
   for(int i=0;i<2;i++)
   {
      scenario=i==0?"repeated entry":"repeated reduction";
      bool hidden=CollectManagedPositions(rows)==1 && !rows[0].costKnown && !GuardianInventory(inventory,fingerprint);
      requests=0;
      ArrayResize(initialRiskCache,0);
      UpdateTrailingStops();
      ok=hidden && requests==0 && trailingUnknown==1;
      if(!ok)exitFailures++;
      Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ",scenario," invalidates costs and 1R");
   }
   scenario="excess exit";requests=0;
   ArrayResize(initialRiskCache,0);
   UpdateTrailingStops();
   paused=requests==0 && trailingUnknown==1;
   scenario="reduced";
   ArrayResize(initialRiskCache,0);
   UpdateTrailingStops();
   ok=paused && trailingUnknown==0 && requests==1 && lastModified==1;
   if(!ok)exitFailures++;
   Print(ok?"PASS ":"FAIL ",direction>0?"BUY ":"SELL ","1R waits for consistent exit volume");
   trailingMode=0;
   ArrayResize(trailingPositions,0);
   scopeSize=-1;unitContract=reducedPosition=percentTargetMode=false;groupMode=true;
}
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      StringLen(ChartGetString(0,CHART_EXPERT_NAME))>0 || JournalEnabled ||
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN)!=0.01 || SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP)!=0.01)
   {Print("SKIP exit fixture: free chart, flat hedging demo and 0.01 minimum lot and step required");return;}
   // Before any account folder or license is available, the recording
   // adapter must still receive a tighter stop and explicit closes.
   // Give the paper getters a nonempty scenario to search without
   // contaminating the read error. The account folder stays unavailable.
   ChuInitializeLicense(true);
   scenario="tighten";
   exitFolder="";tradeSide=1;requests=0;
   ApplyResolvedStop(1,102,true,1,true);
   bool improved=chuLicenseStatus==CHU_LICENSE_ONLINE_WAIT && requests==1 && lastModified==1;
   if(!improved)exitFailures++;
   Print(improved?"PASS ":"FAIL ","missing account identity permits a tighter stop");
   CheckMixed("single","60",true,2,"Neto 130.00");
   CheckExit("single",true);
   chuOnline=false;
   CheckProtection("stable",false);
   CheckProtection("changed TP",true);
   CheckProtection("changed SL",true);
   CheckProtection("changed policy",true);
   CheckBEDenial(1);CheckBEDenial(-1);
   CheckTarget(false);CheckTarget(true);
   CheckAbsentStop(false);CheckAbsentStop(true);
   for(int side=-1;side<=1;side+=2)
   {
      CheckLiveInventory(side);
      CheckRecoveredBE(side,"unknown side");CheckRecoveredBE(side,"unknown side",true);
      CheckRecoveredBE(side,"missing second SL");CheckRecoveredBE(side,"missing second TP");
      CheckWinner(side,true,false);CheckWinner(side,true,true);
      CheckWinner(side,true,true,true);
      CheckWinner(side,false,false);CheckWinner(side,false,true);
      // Corrected charge, unavailable history, swap, changed membership and stable live control.
      for(afterWinner=1;afterWinner<=5;afterWinner++)CheckWinner(side,false,false);
      afterWinner=0;
      CheckStopRead("retreat",side,false,false);
      for(int be=0;be<=1;be++)
      {
         CheckStopRead("tighten",side,be==1,true);
         CheckStopRead("no SL",side,be==1,true);
         CheckStopRead("unknown SL",side,be==1,false);
         CheckStopRead("unknown TP",side,be==1,false);
         CheckStopRead("unknown direction",side,be==1,false);
         CheckStopRead("unknown magic",side,be==1,false);
      }
   }
   CheckNetTarget("zero after swap and fee",-0.10,false);
   CheckNetTarget("negative after swap and fee",-0.105,false);
   CheckNetTarget("positive half cent after allocated fee",-0.095,true);
   CheckNetTarget("zero grouped target",0,false,3);
   CheckNetTarget("zero subset after rejection",0,true,4);
   CheckNetTarget("one opening fee",0,false,0,1);
   CheckNetTarget("split opening fees BUY",0,false,0,1000);
   CheckNetTarget("split opening fees SELL",0,false,0,1000,-1);
   CheckNetTarget("split fees with positive cent",0.01,true,0,1000);
   CheckNetTarget("split fees with negative cent",-0.01,false,0,1000,-1);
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
   // The first three closes net to zero. At 0.245 the fourth 0.25 gain
   // qualifies exactly at the existing half-cent boundary.
   stepProfits[3]=0.25;
   CheckMixed("basket zero steps","0.245",false,4,"Neto 0.25");
   CheckMixed("basket zero steps","0.245",false,4,"Neto 0.25",-1);
   CheckMixed("basket zero steps","0.24499999",false,0,"revisa");
   CheckMixed("basket zero steps","0.24500001",false,4,"Neto 0.25");
   CheckMixed("basket zero steps","0.25",false,4,"Neto 0.25",-1);
   stepProfits[3]=0.05;
   CheckMixed("basket zero steps","0.045",false,4,"Neto 0.05");
   CheckMixed("basket zero steps","0.04499999",false,0,"revisa");
   // A large target must not absorb a representable difference of 0.00000001.
   stepProfits[3]=3000000.25;
   CheckMixed("basket zero steps","3000000.245",false,4,"Neto 3000000.25");
   CheckMixed("basket zero steps","3000000.24499999",false,0,"revisa");
   stepProfits[0]=0.01;stepProfits[1]=0.01;stepProfits[2]=0.01;stepProfits[3]=0.01;
   CheckMixed("basket zero steps","0.035",false,3,"Neto 0.03 | cierres 3",-1);
   CheckMixed("basket zero steps","0.03500001",false,4,"Neto 0.04",-1);
   stepProfits[0]=-10;stepProfits[1]=5;stepProfits[2]=5;stepProfits[3]=0.25;
   CheckMixed("basket split exits","0.245",false,4,"Neto 0.25");
   CheckMixed("basket split exits","0.245",false,4,"Neto 0.25",-1);
   // Each pair nets +0.05, including -0.10 gross, -0.20 swap and -0.30
   // entry cost offset by +0.65. Vary how actual fills report that total.
   string pairs[]={"basket offset identical","basket offset split","basket offset inverse","basket offset winner","basket offset unequal"};
   for(int i=0;i<ArraySize(pairs);i++)
      for(int side=-1;side<=1;side+=2)
      {
         CheckMixed(pairs[i],"0.045",false,2,"Neto 0.05 | cierres 2",side);
         CheckMixed(pairs[i],"0.04499999",false,0,"revisa",side);
         CheckMixed(pairs[i],"0.04500001",false,2,"Neto 0.05",side);
         CheckMixed(pairs[i],"0.05",false,2,"Neto 0.05",side);
      }
   CheckMixed("basket offset shortfall","0.045",false,2,"Neto 0.03 | objetivo pendiente");
   CheckMixed("basket offset shortfall","0.045",false,2,"Neto 0.03 | objetivo pendiente",-1);
   CheckMixed("basket","5",true,2,"Neto 10.00");
   for(int side=-1;side<=1;side+=2)
   {
      tradeSide=side;scopeSize=2;groupMode=percentTargetMode=true;savedAmountText="50";
      for(int i=0;i<3;i++)
      {
         lastClosed=0;requests=0;repeatedPosition=i==1;
         scenario=i==0?"unknown side":i==1?"duplicate live ticket":"duplicate live identifier";
         CloseManagedPositions(false);
         if(requests!=0)exitFailures++;
         Print(requests==0?"PASS ":"FAIL ",side>0?"BUY ":"SELL ",scenario," cannot size a percentage");
      }
   }
   for(int side=-1;side<=1;side+=2)
   {
      scenario="unknown side";tradeSide=breakEvenSide=side;scopeSize=2;
      currentStop=105-4*side;currentTarget=105+5*side;breakEvenShown=true;
      for(int i=0;i<2;i++)
      {
         requests=0;lastModified=0;breakEvenPrice=105-(i==0?3:5)*side;
         PositionRow rows[];BrokerRules rules;MqlTick quote;ManagementPreview be;
         int selected=PositionsForSide(rows,side);
         bool ready=PaperRules(rules) && Quote(_Symbol,quote);
         BuildManagementPreview(rows,selected,true,false,side,breakEvenPrice,quote,rules,ready,true,be);
         ApplyBreakEvenStops();
         bool ok=i==0?requests==1 && lastModified==1:requests==0;
         ok=ok && ready && selected<0 && be.canApply==(i==0);
         if(!ok)exitFailures++;
         Print(ok?"PASS ":"FAIL ",side>0?"BUY ":"SELL ",i==0?"verified tightening":"no retreat on incomplete scope");
      }
      breakEvenShown=false;
   }
   percentTargetMode=false;
   // A failed side read must not turn a second holding into a BUY.
   scenario="unknown side";tradeSide=1;groupMode=true;scopeSize=2;lastClosed=0;requests=0;
   CloseManagedPositions(true);CloseManagedPositions(true);
   bool scoped=requests==1 && lastClosed==1;
   if(!scoped)exitFailures++;
   Print(scoped?"PASS ":"FAIL ","explicit close excludes unreadable side");
   scopeSize=-1;
   for(int side=-1;side<=1;side+=2)
   {
      tradeSide=side;
      // Order 90 already closed 0.10 for 10. Only a new 0.10 exit
      // paying 30 can justify requesting 0.30 of the second position.
      CheckExit("duplicate exit",false);
      CheckExit("duplicate exit",false,true);
      CheckMixed("prior repeated order","60",false,0,"costes",side);
      CheckMixed("prior repeated deal","60",false,0,"costes",side);
      CheckMixed("prior repeated deal","60",true,2,"sin confirmar",side);
      CheckExit("prior stale pair",false);
      CheckExit("prior stale order only",false);
      CheckExit("prior stale deal only",false);
      CheckExit("prior stale pair",false,true);
      CheckExit("prior early order",false);
      CheckExit("prior early deal",false);
      CheckExit("prior fresh pair",true);
      CheckExit("prior fresh order only",true);
      CheckExit("prior fresh deal only",true);
      CheckExit("prior fresh split",true);
      CheckMixed("prior fresh pair","60",true,2,"Neto 130.00",side);
      CheckReducedPosition(side);
      CheckAmbiguousClose(side);
      for(int order=0;order<2;order++)
      {
         reversePositions=order==1;
         CheckManagedTarget(side,"duplicate live identifier",false,2,0);
         CheckManagedTarget(side,"opposite duplicate",false,2,0);
         CheckManagedTarget(side,"foreign duplicate",false,2,0);
         CheckManagedTarget(side,"unidentified foreign",false,2,1);
         CheckManagedTarget(side,"conflicting ticket",true,2,0);
         CheckManagedTarget(side,"duplicate live ticket",true,2,1);
         CheckManagedTarget(side,"duplicate live ticket",false,2,0);
         CheckManagedTarget(side,"ambiguous higher pair",false,3,0);
         CheckManagedTarget(side,"ambiguous higher pair",true,3,1);
         CheckManagedTarget(side,"unknown side",false,2,0);
         CheckManagedTarget(side,"unknown lower side",false,2,2);
         CheckManagedTarget(side,"scope",false,2,2);
         CheckTrailingIdentity(side,false);
         CheckTrailingIdentity(side,true);
      }
      reversePositions=false;
      CheckTrailingChange(side,false);
      CheckTrailingChange(side,true);
      CheckCloseScope(side,false);
      CheckCloseScope(side,true);
      CheckShortfall(side,"shortfall unknown",false,1);
      CheckShortfall(side,"shortfall unknown",true,0);
      for(int unit=0;unit<=1;unit++)
      {
         CheckShortfall(side,"shortfall lost",unit==1,1);
         CheckShortfall(side,"shortfall known",unit==1,2);
      }
   }
   Print("Exit fixture failures: ",exitFailures);
}
