#property strict

// Exercise only the actual panel's preview/scope clicks and rendered captions.
// Do not install the EA's event handlers on the script's chart.
#define OnInit PanelFixtureInit
#define OnDeinit PanelFixtureDeinit
#define OnTick PanelFixtureTick
#define OnTimer PanelFixtureTimer
#define OnChartEvent PanelFixtureEvent
#define OnTradeTransaction PanelFixtureTransaction
#include "../Experts/Chu_Sniper_Manager.mq5"
#undef OnInit
#undef OnDeinit
#undef OnTick
#undef OnTimer
#undef OnChartEvent
#undef OnTradeTransaction

int statusFailures=0;
void Check(const bool matched,const string label)
{
   if(!matched)statusFailures++;
   Print(matched?"PASS ":"FAIL ",label);
}
void CheckDismissal(const bool tp,const string action,const bool warning)
{
   string tag=tp?"TP":"BE";
   string pending=tag+" SELL proyectado: pendiente de aplicar";
   string alert="ALERTA: pendiente eliminada; Guardian bloqueo reemplazo";
   breakEvenSide=-1;takeProfitSide=-1;
   breakEvenShown=!tp;takeProfitShown=tp;
   csmPanelStatus=warning?alert:pending;
   ObjectSetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP,"Guardian | "+pending);
   if(action=="refresh")RenderPanel();
   else
   {
      string key=action=="scope"?"scope":tp?"tp":"be";
      string name=PanelObjectName(key);
      long x=ObjectGetInteger(0,name,OBJPROP_XDISTANCE)+2;
      double y=(double)ObjectGetInteger(0,name,OBJPROP_YDISTANCE)+2;
      PanelFixtureEvent(CHARTEVENT_OBJECT_CLICK,x,y,name);
   }
   string status=ObjectGetString(0,PanelObjectName("status"),OBJPROP_TEXT);
   string tooltip=ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP);
   string expected=warning?alert:"Proyeccion "+tag+" cancelada";
   Check(status==expected && tooltip==expected && !breakEvenShown && !takeProfitShown,
         tag+" "+action+(warning?" keeps warning":" removes pending status"));
}
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      StringLen(ChartGetString(0,CHART_EXPERT_NAME))>0 || JournalEnabled)
   {Print("SKIP panel status: use a free chart on a connected flat hedging demo");return;}
   panelObjectPrefix=StringFormat("CSM_QA_%I64u_",GetMicrosecondCount());
   ResetPanelOperationalState();
   RenderPanel();
   for(int i=0;i<2;i++)
   {
      CheckDismissal(i==1,"cancel",false);
      CheckDismissal(i==1,"scope",false);
      CheckDismissal(i==1,"refresh",false);
      CheckDismissal(i==1,"cancel",true);
      CheckDismissal(i==1,"refresh",true);
   }
   ObjectsDeleteAll(0,panelObjectPrefix);
   Print("Panel status fixture failures: ",statusFailures);
}
