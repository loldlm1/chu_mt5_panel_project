// Register before chart setup so a failed init has no state to unwind.
bool StartPanelTimer()
{
   panelTimerSlow=false;
   panelTimerActive=EventSetMillisecondTimer(250);
   if(panelTimerActive)return true;
   int fastError=GetLastError();
   panelTimerActive=EventSetTimer(1);
   panelTimerSlow=panelTimerActive;
   string message=panelTimerActive?
      "Chu Sniper: timer de 1 s. Trailing y actualizaciones mas lentos.":
      "Chu Sniper: sin timer. Panel y trailing inactivos. Gestiona la proteccion con los controles de MT5.";
   PrintFormat("%s (250 ms: %d, 1 s: %d)",message,fastError,panelTimerActive?0:GetLastError());
   Alert(message);
   return panelTimerActive;
}
// Mouse events own the entire custom gesture; native OBJECT_DRAG never commits.
void InitializeChartInteraction()
{
   previousMouseMoveEnabled=(bool)ChartGetInteger(0,CHART_EVENT_MOUSE_MOVE);
   chartMouseMoveConfigured=true;
   ChartSetInteger(0,CHART_EVENT_MOUSE_MOVE,true);
}
void SetChartScrollCaptured(const bool capture)
{
   if(capture && !chartMouseScrollCaptured)
   {
      previousChartMouseScroll=(bool)ChartGetInteger(0,CHART_MOUSE_SCROLL);
      chartMouseScrollCaptured=true;ChartSetInteger(0,CHART_MOUSE_SCROLL,false);
   }
   else if(!capture && chartMouseScrollCaptured)
   {
      ChartSetInteger(0,CHART_MOUSE_SCROLL,previousChartMouseScroll);chartMouseScrollCaptured=false;
   }
}
void SetTradeLevelDragCaptured(const bool capture)
{
   if(capture && !tradeLevelDragCaptured)
   {
      previousTradeLevelDrag=(bool)ChartGetInteger(0,CHART_DRAG_TRADE_LEVELS);
      tradeLevelDragCaptured=true;ChartSetInteger(0,CHART_DRAG_TRADE_LEVELS,false);ChartRedraw();
   }
   else if(!capture && tradeLevelDragCaptured)
   {
      ChartSetInteger(0,CHART_DRAG_TRADE_LEVELS,previousTradeLevelDrag);tradeLevelDragCaptured=false;ChartRedraw();
   }
}
void RestoreChartInteraction()
{
   SetChartScrollCaptured(false);SetTradeLevelDragCaptured(false);
   if(chartMouseMoveConfigured)
   {ChartSetInteger(0,CHART_EVENT_MOUSE_MOVE,previousMouseMoveEnabled);chartMouseMoveConfigured=false;}
}
bool MouseChartPrice(const int x,const int y,double &price)
{
   int window=0;datetime when=0;
   return ChartXYToTimePrice(0,x,y,window,when,price) && window==0;
}
string ChartLevelNearMouse(const int x,const int y)
{
   if(PointOnPanel(x,y)) return "";
   double price=0,offset=0;
   if(!MouseChartPrice(x,y,price) || !MouseChartPrice(x,y+7,offset)) return "";
   double tolerance=MathAbs(price-offset),best=tolerance,managedBest=tolerance;
   string closest="",managedClosest="";
   for(int i=0;i<ArraySize(priceLevels);i++)
   {
      if(!priceLevels[i].draggable) continue;
      string key=priceLevels[i].key;
      double distance=MathAbs(priceLevels[i].price-price);
      if(distance>tolerance) continue;
      if(key=="BE" || key=="ManagedTP")
      {
         if(distance<=managedBest){managedClosest=key;managedBest=distance;}
      }
      else if(distance<=best){closest=key;best=distance;}
   }
   // Never accidentally drag a broker pending entry underneath a management
   // projection. Separate caption handles disambiguate coincident BE/TP.
   return managedClosest!=""?managedClosest:closest;
}
void PreviewDraggedPrice(const double price)
{
   if(chartDragKey=="Entrada")
   {
      double nextSL=chartDragStartSL>0?NormalizeTradePrice(chartDragStartSL+price-chartDragStartPrice):0;
      double nextTP=chartDragStartTP>0?NormalizeTradePrice(chartDragStartTP+price-chartDragStartPrice):0;
      if((chartDragStartSL>0 && nextSL<=0) || (chartDragStartTP>0 && nextTP<=0)) return;
      csmPlannedEntry=price;
      plannedStopLoss=nextSL;plannedTakeProfit=nextTP;
      if(nextSL>0) SetPriceLevel("Stop loss",nextSL);
      if(nextTP>0) SetPriceLevel("Take profit",nextTP);
   }
   else if(chartDragKey=="Stop loss"){plannedStopLoss=price;fixedStopMode=false;riskRewardMode=false;}
   else if(chartDragKey=="Take profit"){plannedTakeProfit=price;riskRewardMode=false;}
   else if(chartDragKey=="BE") breakEvenPrice=price;
   else if(chartDragKey=="ManagedTP") takeProfitPrice=price;
   else if(StringFind(chartDragKey,"Pending_")==0)
   {
      double delta=price-chartDragStartPrice;
      if(chartDragStartSL>0) DrawPriceLevel("DragPendingSL",NormalizeTradePrice(chartDragStartSL+delta),sellColor,false);
      if(chartDragStartTP>0) DrawPriceLevel("DragPendingTP",NormalizeTradePrice(chartDragStartTP+delta),infoColor,false);
   }
   chartDragPrice=price;
   SetPriceLevel(chartDragKey,price);
   if(chartDragKey=="BE" || chartDragKey=="ManagedTP") RefreshManagementProjectionDuringDrag();
   ChartRedraw();
}
void ClearDragPreview()
{
   ForgetPriceLevel("DragPendingSL");ForgetPriceLevel("DragPendingTP");
   chartLineDragging=false;chartDragKey="";
   SetChartScrollCaptured(false);SetTradeLevelDragCaptured(false);
   panelDirty=true;
}
void CancelChartDrag()
{
   if(!chartLineDragging) return;
   PreviewDraggedPrice(chartDragStartPrice);
   if(chartDragKey=="BE" || chartDragKey=="ManagedTP") RefreshManagementProjectionDuringDrag(true);
   fixedStopMode=chartDragOriginalFixedStop;riskRewardMode=chartDragOriginalRiskReward;
   ClearDragPreview();
}
void FinishChartDrag()
{
   if(!chartLineDragging) return;
   string key=chartDragKey;
   double price=chartDragPrice,initial=chartDragStartPrice;
   bool changed=MathAbs(price-initial)>_Point/2;
   ClearDragPreview();
   if(!changed){fixedStopMode=chartDragOriginalFixedStop;riskRewardMode=chartDragOriginalRiskReward;}
   else if(key=="BE" && breakEvenShown)
   {
      // Releasing the projection is strictly visual. Only the Apply button
      // can invoke the existing per-ticket BE modification path.
      csmPanelStatus=PendingProjectionStatus(false);
   }
   else if(key=="ManagedTP" && takeProfitShown)
      csmPanelStatus=PendingProjectionStatus(true);
   else if(StringFind(key,"Pending_")==0)
      AdjustBrokerPendingOrder(key,price,initial,chartDragStartSL,chartDragStartTP);
   else if(key=="Entrada" || key=="Stop loss" || key=="Take profit")
   {
      bool adjusted=false;AdaptManualPlan(false,adjusted);
   }
   RenderPanel();
}
void FinishPanelGesture()
{
   if(panelGesture==0) return;
   // A changing footer or viewport can shift either axis without pointer
   // movement. Save only axes where the pointer and panel both moved.
   if(panelGesture==1)
   {
      if(panelGestureDeltaX!=0 && panelX!=panelGestureStartX)preferredPanelX=panelX;
      if(panelGestureDeltaY!=0 && panelY!=panelGestureStartY)preferredPanelY=panelY;
   }
   panelGesture=0;
   ObjectSetInteger(0,PanelObjectName("title"),OBJPROP_STATE,false);
   ObjectSetInteger(0,PanelObjectName("resize"),OBJPROP_STATE,false);
   SetChartScrollCaptured(false);SetTradeLevelDragCaptured(false);
   suppressPanelClick=true;panelDirty=true;
}
void HandleChartMouseMove(const int x,const int y,const string state)
{
   bool pressed=(((int)StringToInteger(state))&1)!=0;
   bool edge=pressed && !chartLeftPressed;
   chartLeftPressed=pressed;chartHoverAt=GetTickCount64();
   if(edge) suppressPanelClick=false;
   if(panelGesture!=0)
   {
      panelGestureLastEvent=chartHoverAt;
      if(panelGesture==1)
      {
         panelGestureDeltaX=x-panelGestureX;panelGestureDeltaY=y-panelGestureY;
         panelX=panelGestureStartX+panelGestureDeltaX;
         panelY=panelGestureStartY+panelGestureDeltaY;
      }
      else
      {
         // Uniform scale from diagonal pointer displacement.
         double dx=(double)(x-panelGestureX)/460,dy=(double)(y-panelGestureY)/PanelBaseHeight();
         panelScale=panelGestureStartScale+(dx+dy)/2;
      }
      RenderPanel();
      if(!pressed) FinishPanelGesture();
      return;
   }
   if(chartLineDragging)
   {
      chartDragLastEvent=chartHoverAt;
      double price=0;
      if(MouseChartPrice(x,y,price))
      {
         price=NormalizeTradePrice(price+chartDragMouseOffset);
         if(price>0 && MathAbs(price-chartDragPrice)>_Point/10) PreviewDraggedPrice(price);
      }
      if(!pressed)
      {
         FinishChartDrag();
         // Keep native trade drag blocked only while the cursor is over our UI.
         // A second drag at the same BE/SL price must not go to the broker level.
         SetTradeLevelDragCaptured(PointOnPanel(x,y) || ChartLevelNearMouse(x,y)!="");
      }
      return;
   }
   if(!pressed)
   {
      SetTradeLevelDragCaptured(PointOnPanel(x,y) || ChartLevelNearMouse(x,y)!="");
      return;
   }
   if(!edge) return;
   if(PanelHit("title",x,y) || PanelHit("resize",x,y))
   {
      panelGesture=PanelHit("resize",x,y)?2:1;
      panelGestureX=x;panelGestureY=y;
      panelGestureDeltaX=0;panelGestureDeltaY=0;
      panelGestureStartX=panelX;panelGestureStartY=panelY;
      panelGestureStartScale=panelDrawScale;
      panelGestureLastEvent=chartHoverAt;
      suppressPanelClick=true;
      SetTradeLevelDragCaptured(true);SetChartScrollCaptured(true);ChartRedraw();
      return;
   }
   string candidate=breakEvenShown && PanelHit("beinfo",x,y)?"BE":
                    takeProfitShown && PanelHit("tpinfo",x,y)?"ManagedTP":ChartLevelNearMouse(x,y);
   if(candidate=="") return;
   double mouse=0;
   int slot=PriceLevelSlot(candidate);
   if(slot<0 || !MouseChartPrice(x,y,mouse)) return;
   chartDragStartSL=plannedStopLoss;chartDragStartTP=plannedTakeProfit;
   if(StringFind(candidate,"Pending_")==0)
   {
      ulong ticket=(ulong)StringToInteger(StringSubstr(candidate,StringLen("Pending_")));
      if(!IsManagedPendingOrder(ticket)) return;
      if(MathAbs(OrderGetDouble(ORDER_PRICE_OPEN)-priceLevels[slot].price)>_Point/2)
      {panelDirty=true;return;}
      chartDragStartSL=OrderGetDouble(ORDER_SL);chartDragStartTP=OrderGetDouble(ORDER_TP);
      if(GetLastError()!=0){panelDirty=true;return;}
   }
   chartDragKey=candidate;chartDragStartPrice=priceLevels[slot].price;
   chartDragPrice=chartDragStartPrice;chartDragMouseOffset=chartDragStartPrice-mouse;
   chartDragOriginalFixedStop=fixedStopMode;chartDragOriginalRiskReward=riskRewardMode;
   chartDragLastEvent=chartHoverAt;chartLineDragging=true;suppressPanelClick=true;
   SetTradeLevelDragCaptured(true);SetChartScrollCaptured(true);
   if(chartDragKey=="BE" || chartDragKey=="ManagedTP") RefreshManagementProjectionDuringDrag(true);
   ChartRedraw();
}
