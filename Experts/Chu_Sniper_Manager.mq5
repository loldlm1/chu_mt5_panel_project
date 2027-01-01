#property strict
#property version "0.210"
#include <Trade/Trade.mqh>
#include "ChuSniper/State.mqh"
#include "ChuSniper/LicenseRuntime.mqh"
#include "ChuSniper/ChartStyle.mqh"
#include "ChuSniper/ChartObjects.mqh"
#include "ChuSniper/Positions.mqh"
#include "ChuSniper/BrokerConstraints.mqh"
#include "ChuSniper/JournalConnector.mqh"
#include "ChuSniper/GuardianOrders.mqh"
#include "ChuSniper/Orders.mqh"
#include "ChuSniper/TradeManagement.mqh"
#include "ChuSniper/Panel.mqh"
#include "ChuSniper/ChartInteraction.mqh"
#include "ChuSniper/PanelPersistence.mqh"

int OnInit()
{
#ifdef CHU_JOURNAL_QA
   if(!SupportedTradingAccount())return INIT_FAILED;
#endif
   if(!StartPanelTimer())return INIT_FAILED;
   trade.SetExpertMagicNumber(Magic);
   trade.SetTypeFillingBySymbol(_Symbol);
   ApplyPandoraChartStyle(ChartID());
   for(int i=0;i<ArraySize(trailingPositions);i++)trailingPositions[i].retryAfter=0;
   tradeExecutionEnabled=SupportedTradingAccount();
   ChuInitializeLicense(JournalEnabled);
   csmPanelStatus=chuLicenseStatus!=CHU_LICENSE_VALID?ChuLicenseCaption(chuLicenseStatus):
      (tradeExecutionEnabled?AccountModeCaption()+": selecciona Comprar o Vender":"Vista previa: requiere Demo/Real hedging");
   ObjectsDeleteAll(0,panelObjectPrefix);
   // OnInit may run again without a new EA instance; discard stale object caches.
   ArrayResize(panelObjects,0);ArrayResize(priceLevels,0);InvalidatePositionFeeCache();
   chartLeftPressed=false;suppressPanelClick=false;editingStopPoints=false;
   historyArrowCount=0;
   closeConfirmationDeadline=0;panelGesture=0;chartLineDragging=false;chartDragKey="";
   panelDirty=true;lastPanelRefresh=0;lastQuickQuoteRefresh=0;lastBEProjectionRefresh=0;lastTPProjectionRefresh=0;
   LoadPanelState();
   InitializeChartInteraction();
   JournalInit();
   GuardianClientInit();
   RenderPanel();
   return INIT_SUCCEEDED;
}
void OnDeinit(const int reason)
{
   if(!panelTimerActive)return;
   EventKillTimer();panelTimerActive=false;
   GuardianClientShutdown();
   JournalShutdown();
   if(chartLineDragging) CancelChartDrag();
   FinishPanelGesture();
   CapturePanelInputs();
   SavePanelState();
   RestoreChartInteraction();
   ObjectsDeleteAll(0,panelObjectPrefix);
}
void OnTick(){RefreshQuickQuotes();}
void OnTimer()
{
   ChuRefreshLicense();
   ulong now=GetTickCount64();
   if(chartLineDragging && now-chartDragLastEvent>20000) CancelChartDrag();
   if(panelGesture!=0 && now-panelGestureLastEvent>20000) FinishPanelGesture();
   // Keep server-side stop management active even during a chart gesture.
   UpdateTrailingStops();
   // A Manager drag owns the pointer. Lift the existing controls only,
   // without rebuilding the draft or interrupting the drag.
   if(historyArrowCount<0 && (chartLineDragging || panelGesture!=0))
   {
      RefreshPanelLayer();
      ChartRedraw();
   }
   if(chartLineDragging)
   {
      // Quotes/positions may change even when the pointer is stationary.
      RefreshManagementProjectionDuringDrag();
      return;
   }
   if(panelGesture!=0) return; // No full periodic repaint during a live gesture.
   if(panelDirty || now-lastPanelRefresh>=750) RenderPanel();
   if(panelStateReady && now-lastStateSave>=5000) SavePanelState();
   GuardianKnownConnectorFailure();
   GuardianRecoverOnTimer(now);
   GuardianFlushDeferredAudit();
   GuardianObserveExternal(now);
   GuardianPublishConsumption(now);
   if(!JournalSyncReady(now)){GuardianKnownConnectorFailure();return;}
   if(GuardianRefresh(now)) return;
   if(GuardianFlushAudit(now)) return;
   JournalTimer();
   GuardianKnownConnectorFailure();
}
void OnChartEvent(const int id,const long &lp,const double &dp,const string &sp)
{
   if(id==CHARTEVENT_MOUSE_MOVE)
   {
      HandleChartMouseMove((int)lp,(int)dp,sp);
      return;
   }
   if(id==CHARTEVENT_CHART_CHANGE){historyArrowCount=-1;panelDirty=true;return;}
   if(StringFind(sp,panelObjectPrefix)!=0) return;
   string k=StringSubstr(sp,StringLen(panelObjectPrefix));
   if(id==CHARTEVENT_OBJECT_DRAG) return; // Custom gestures own previews and pending edits.
   if(id==CHARTEVENT_OBJECT_ENDEDIT)
   {
      string previousStatus=csmPanelStatus;
      if(k=="points")
      {
         editingStopPoints=false;
         double points=stopDistancePoints;
         if(!ReadPanelDecimal("points",points))
         {
            SetPanelInputText("points",DoubleToString(stopDistancePoints,16),true);
            csmPanelStatus="SL invalido: valor anterior conservado";RenderAfterPanelEdit(previousStatus);return;
         }
         // Use the retained precise numeric value when the caption is unchanged.
         stopDistancePoints=points;fixedStopMode=true;
         SetPanelInputText("points",DoubleToString(points,16));
         if(orderPrepared)
         {
            plannedStopLoss=points==0?0:csmPlannedEntry-tradeSide*points*_Point;
            if(riskRewardMode)
               plannedTakeProfit=points==0?0:csmPlannedEntry+tradeSide*MathAbs(csmPlannedEntry-plannedStopLoss)*rewardRiskRatio;
            else SeedManualTargetIfAbsent();
         }
         if(points==0) csmPanelStatus="SIN SL | riesgo no limitado por SL";
      }
      if(k=="riskval" || k=="amount" || k=="ratio")
      {
         double value=0;
         if(!ReadPanelDecimal(k,value) || (k=="ratio" && value<=0))
         {
            SetPanelInputText(k,PanelInputRaw(k),true);
            csmPanelStatus="Valor invalido: anterior conservado";RenderAfterPanelEdit(previousStatus);return;
         }
         SetPanelInputText(k,DoubleToString(value,16));
         if(k=="ratio")
         {
            rewardRiskRatio=value;riskRewardMode=true;
            if(orderPrepared) plannedTakeProfit=stopDistancePoints==0?0:NormalizeTradePrice(csmPlannedEntry+tradeSide*MathAbs(csmPlannedEntry-plannedStopLoss)*rewardRiskRatio);
         }
      }
      if(orderPrepared && (k=="points" || k=="ratio"))
      {
         bool adjusted=false;AdaptManualPlan(riskRewardMode,adjusted);
      }
      RenderAfterPanelEdit(previousStatus);return;
   }
   if(id!=CHARTEVENT_OBJECT_CLICK || chartLineDragging || panelGesture!=0 || suppressPanelClick) return;
   if(PriceLevelSlot(k)>=0 || !PanelControlVisible(k)) return;
   if(k=="title" || k=="resize" || k=="bg" || k=="quickInfo" || k=="beinfo" || k=="tpinfo" ||
      k=="tpcoverage" || k=="tpnet")
   {
      ObjectSetInteger(0,sp,OBJPROP_STATE,false);
      return;
   }
   if(k=="minimize")
   {
      ObjectSetInteger(0,sp,OBJPROP_STATE,false);
      panelMinimized=!panelMinimized;closeConfirmationDeadline=0;RenderPanel();return;
   }
   if(k=="quickBuy" || k=="quickSell")
   {
      if(!PanelHit(k,(int)lp,(int)dp)) return;
      closeConfirmationDeadline=0;
      ObjectSetInteger(0,sp,OBJPROP_STATE,false);
      SubmitQuickMarket(k=="quickBuy"?1:-1);
      RenderPanel();return;
   }
   if(k=="points"){editingStopPoints=true;return;}
   ObjectSetInteger(0,sp,OBJPROP_STATE,false);
   if(k!="close") closeConfirmationDeadline=0;
   if(k=="buy" || k=="sell")
   {
      int direction=k=="buy"?1:-1;
      if(!PanelHit(k,(int)lp,(int)dp)) return;
      if(orderPrepared && tradeSide==direction) CancelOrderDraft();
      else
      {
         if(breakEvenShown && breakEvenSide!=direction) breakEvenShown=false;
         if(takeProfitShown && takeProfitSide!=direction) takeProfitShown=false;
         PrepareOrder(direction);
      }
   }
   if(k=="scope"){groupMode=!groupMode;breakEvenShown=false;takeProfitShown=false;}
   if(k=="mode")
   {
      pendingOrderMode=!pendingOrderMode;
      if(orderPrepared && pendingOrderMode)
      {
         MqlTick q;BrokerRules b;
         if(SymbolInfoTick(_Symbol,q) && ValidBrokerQuote(q) && ReadBrokerRules(b))
         {
            double entry=NormalizeTradePrice((tradeSide>0?q.ask:q.bid)+tradeSide*InitialPendingOffset(b));
            double delta=entry-csmPlannedEntry;
            double nextSL=plannedStopLoss>0?NormalizeTradePrice(plannedStopLoss+delta):0;
            double nextTP=plannedTakeProfit>0?NormalizeTradePrice(plannedTakeProfit+delta):0;
            if((plannedStopLoss>0 && nextSL<=0) || (plannedTakeProfit>0 && nextTP<=0))
            {pendingOrderMode=false;csmPanelStatus="Entrada proyectada invalida";}
            else {csmPlannedEntry=entry;plannedStopLoss=nextSL;plannedTakeProfit=nextTP;}
         }
         else {pendingOrderMode=false;csmPanelStatus="Sin cotizacion o reglas";}
      }
   }
   if(k=="percent" && riskMode!=0){riskMode=0;SetPanelInputText("riskval","1");}
   if(k=="money" && riskMode!=1){riskMode=1;SetPanelInputText("riskval","200");}
   if(k=="lot" && riskMode!=2){riskMode=2;SetPanelInputText("riskval",DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),16));}
   if(k=="tpMode")
   {
      riskRewardMode=!riskRewardMode;
      if(orderPrepared)
      {
         if(riskRewardMode)
            plannedTakeProfit=stopDistancePoints==0?0:NormalizeTradePrice(csmPlannedEntry+tradeSide*MathAbs(csmPlannedEntry-plannedStopLoss)*rewardRiskRatio);
         else SeedManualTargetIfAbsent();
      }
   }
   if(orderPrepared && (k=="mode" || k=="tpMode"))
   {
      bool adjusted=false;AdaptManualPlan(k=="tpMode" && riskRewardMode,adjusted);
   }
   if(k=="trail"){trailingMode=(trailingMode+1)%2;ArrayResize(trailingPositions,0);}
   if(k=="units") {percentTargetMode=!percentTargetMode;SetPanelInputText("amount",percentTargetMode?"50":"100");}
   if(k=="be")
   {
      if(!PanelHit(k,(int)lp,(int)dp)) return;
      if(breakEvenShown) breakEvenShown=false;
      else
      {
         // A sole held direction takes precedence. Never invert a prepared order.
         bool complete=false;
         int direction=ResolveBEActivationSide(tradeSide,complete);
         PositionRow rows[];
         int count=direction==0?0:CollectManagedPositionsForSide(rows,direction);
         if(!complete || count<0)csmPanelStatus="BE: alcance sin verificar";
         else if(count>0)
         {
            double level=CalculateBreakEvenPrice(rows,direction);
            if(MathIsValidNumber(level) && level>0 && level!=EMPTY_VALUE)
            {
               breakEvenSide=direction;breakEvenPrice=level;breakEvenShown=true;
               if(!orderPrepared) tradeSide=direction;
               csmPanelStatus=PendingProjectionStatus(false);
            }
            else csmPanelStatus="BE: nivel no disponible";
         }
         else csmPanelStatus="BE: no hay posiciones elegibles";
      }
   }
   if(k=="tp")
   {
      if(!PanelHit(k,(int)lp,(int)dp)) return;
      if(takeProfitShown) takeProfitShown=false;
      else
      {
         bool complete=false;
         int direction=ResolveBEActivationSide(tradeSide,complete);
         PositionRow rows[];
         int count=direction==0?0:CollectManagedPositionsForSide(rows,direction);
         if(!complete || count<0)csmPanelStatus="TP: alcance sin verificar";
         else if(count>0)
         {
            double level=CalculateBreakEvenPrice(rows,direction);
            if(MathIsValidNumber(level) && level>0 && level!=EMPTY_VALUE)
            {
               takeProfitSide=direction;takeProfitPrice=level;takeProfitShown=true;
               if(!orderPrepared) tradeSide=direction;
               csmPanelStatus=PendingProjectionStatus(true);
            }
            else csmPanelStatus="TP: nivel no disponible";
         }
         else csmPanelStatus="TP: no hay posiciones elegibles";
      }
   }
   if(k=="send" || k=="apply" || k=="applyTP" || k=="realize" || k=="close")
   {
      if(!TradePermissionsAllowed())
      {closeConfirmationDeadline=0;csmPanelStatus="Trading no permitido: requiere hedging y permisos";}
      else if(k=="send") SubmitOrder();
      else if(k=="apply")
      {
         if(PanelHit(k,(int)lp,(int)dp)) ApplyPreviewedBE();
      }
      else if(k=="applyTP")
      {
         if(PanelHit(k,(int)lp,(int)dp) && ManagementApplyEnabled(true)) ApplyTakeProfitTargets();
      }
      else if(k=="realize") CloseManagedPositions(false);
      else CloseManagedPositions(true);
   }
   RenderPanel();
}

void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result)
{
   // SL-only modifications do not change the entry commissions.
   if(trans.type==TRADE_TRANSACTION_DEAL_ADD || trans.type==TRADE_TRANSACTION_DEAL_UPDATE ||
      trans.type==TRADE_TRANSACTION_DEAL_DELETE)
   {
      InvalidatePositionFeeCache();
      historyArrowCount=-1;
   }
   // Broker history corrections can invalidate a previously verified origin.
   if(trans.type==TRADE_TRANSACTION_DEAL_UPDATE || trans.type==TRADE_TRANSACTION_DEAL_DELETE)
      ArrayResize(initialRiskCache,0);
   panelDirty=true;
   JournalCapture(trans);
}
