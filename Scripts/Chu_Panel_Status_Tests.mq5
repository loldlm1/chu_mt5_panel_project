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
void EditField(const string key,const string text)
{
   string name=PanelObjectName(key);
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   long x=0;double y=0;
   PanelFixtureEvent(CHARTEVENT_OBJECT_ENDEDIT,x,y,name);
}
void CheckNumericFields()
{
   csmPanelStatus="";
   riskMode=2;
   EditField("riskval","0.015");
   Check(PanelInputText("riskval")=="0.015" && PanelInputNumber("riskval")==0.015,
         "off-step lot is never shown as a different lot");
   Check(StringFind(PanelInputText("quickInfo"),"0.015 lotes")>=0,"quick summary retains precise size");
   EditField("riskval",PanelInputText("riskval"));
   Check(PanelInputNumber("riskval")==0.015,"unchanged field preserves exact size");
   EditField("riskval","0.02");
   Check(PanelInputNumber("riskval")==0.02,"valid lot replaces prior rounded display");
   riskMode=1;
   EditField("riskval","0.76");
   Check(PanelInputText("riskval")=="0.76" && StringFind(PanelInputText("quickInfo"),"0.76 ")>=0,
         "cash field and summary have no binary rounding residue");
   EditField("riskval","0.123456789");
   Check(PanelInputText("riskval")=="0.123456789","small meaningful decimal places retained");
   EditField("points","-1");
   Check(stopDistancePoints==250 && StringFind(PanelInputText("status"),"SL invalido")==0,"invalid stop preserved");
   EditField("points","250.125");
   Check(PanelInputText("points")=="250.125" && StringFind(PanelInputText("status"),"invalido")<0,
         "corrected fractional stop retires its warning");
   EditField("ratio","0");
   EditField("ratio","2,125");
   Check(PanelInputText("ratio")=="2.125" && StringFind(PanelInputText("status"),"invalido")<0,
         "corrected comma ratio retires its warning");
   EditField("amount","0.015");
   EditField("amount","0.02");
   Check(PanelInputNumber("amount")==0.02,"realized target accepts explicit correction");
   EditField("points","0");
   EditField("points","5000");
   Check(StringFind(PanelInputText("status"),"SIN SL")<0,"positive stop retires no-SL notice");
   EditField("points","0.00000000000000001");
   Check(stopDistancePoints==5000 && PanelInputText("points")=="5000","positive stop cannot round into zero");
   string warning="ALERTA: pendiente eliminada; Guardian bloqueo reemplazo";
   csmPanelStatus=warning;
   EditField("amount","15");
   Check(PanelInputText("status")==warning,"valid numeric edit keeps later alert");
   EditField("points","-1");
   EditField("points","5000");
   Check(PanelInputText("status")==warning,"failed and corrected stop keeps broker alert");
   csmPanelStatus="Guardian: reserva pendiente";
   EditField("amount","bad");
   EditField("amount","0.125");
   Check(PanelInputText("status")=="Guardian: reserva pendiente","invalid amount preserves Guardian notice");
   EditField("points","0");
   Check(StringFind(PanelInputText("quickInfo"),"SIN SL")==0 && PanelInputText("status")=="Guardian: reserva pendiente",
         "no-SL banner remains alongside Guardian notice");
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
   CheckNumericFields();
   ObjectsDeleteAll(0,panelObjectPrefix);
   Print("Panel status fixture failures: ",statusFailures);
}
