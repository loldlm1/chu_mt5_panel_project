#property strict
#include <Trade/Trade.mqh>
// The connector and Guardian share a synthetic origin. No real
// pairing, device files, sender lock, account changes or HTTP in this test.
#include "../Experts/ChuSniper/JournalFacts.mqh"
bool reporting=false,lockAvailable=false,stateReadable=true,testerMode=false;
string fixtureOrigin=JOURNAL_TRUSTED_ORIGIN;
int lockOpens=0,lockCloses=0,deviceReads=0,httpCalls=0;
int FixtureOpen(string path,int flags){lockOpens++;return lockAvailable?71:INVALID_HANDLE;}
void FixtureClose(int handle){if(handle==71)lockCloses++;}
bool FixtureState(){deviceReads++;return stateReadable;}
bool FixtureExists(string path){return false;}
int FixtureInfo(ENUM_MQL_INFO_INTEGER key){return key==MQL_TESTER && testerMode?1:0;}
int heartbeatReply=401;
string refusalBody="";
string fixtureCode="";
bool FixtureDevice(string &device){device=journalDevice;return device!="";}
int FixtureHttp(string origin,string endpoint,string token,string body,string &response)
{
   httpCalls++;
   if(endpoint=="activate" || endpoint=="pair"){response=refusalBody;return heartbeatReply;}
   if(endpoint!="sync/heartbeat")return endpoint=="sync/events"?401:-1;
   response="{\"protocol\":1,\"ok\":true,\"session_id\":\"22222222-2222-4222-8222-222222222222\",\"license_seconds\":120}";
   if(refusalBody!="")response=refusalBody;
   return heartbeatReply;
}
bool FixturePacket(JournalPacket &packet){packet.endpoint="sync/events";return true;}
#define JournalEnabled reporting
#define JournalOrigin fixtureOrigin
#define JournalPairingCode fixtureCode
#define FileOpen FixtureOpen
#define FileClose FixtureClose
#define JournalLoadState FixtureState
#define FileIsExist FixtureExists
#define GuardianCurrentDevice FixtureDevice
#define JournalHttp FixtureHttp
#define JournalReadPacket FixturePacket
#define MQLInfoInteger FixtureInfo
#include "../Experts/ChuSniper/JournalConnector.mqh"
#undef MQLInfoInteger
#undef JournalEnabled
#undef JournalPairingCode
#undef FileOpen
#undef FileClose
#undef JournalLoadState
#undef FileIsExist
#undef GuardianCurrentDevice
#undef JournalHttp
#undef JournalReadPacket
#include "../Experts/ChuSniper/GuardianLease.mqh"
// Redirect all Guardian reads and the account mutex to this script's
// private scope, including on terminals with a retained protection marker.
string panelGuardianRoot="";
string FixtureGuardianRoot(){return panelGuardianRoot;}
#define GuardianAccountRoot FixtureGuardianRoot

// Simulate timer registration and keep chart settings unchanged. The script
// never installs the EA's event handlers or submits a broker action.
int timerCase=0,fastCalls=0,slowCalls=0,kills=0,settingCalls=0;
bool layersChanged=false;
int fixtureWidth=0,fixtureHeight=0;
int fixtureDigits=0;
bool simulatedQuote=false;
MqlTick fixtureQuote;
bool FixtureTick(const string symbol,MqlTick &quote)
{
   if(!simulatedQuote)return SymbolInfoTick(symbol,quote);
   quote=fixtureQuote;
   return symbol==_Symbol;
}
// Synthetic holdings for the header drag and group coverage checks.
// The real flat-account guard runs outside these aliases.
bool fixtureHolding=false;
long fixtureIdentifier=501;
ulong fixtureHistoryIdentifier=0;
bool fixtureGroup=false,fixtureUnknownSide=false,fixtureBothMatch=false;
ulong selectedHolding=0;
long fixtureSide=POSITION_TYPE_BUY;
double fixtureStop=0,fixtureTarget=0;
int FixturePositions(){return fixtureGroup?2:fixtureHolding?1:0;}
ulong FixtureTicket(const int index)
{
   selectedHolding=index>=0 && index<FixturePositions()?(ulong)(index+1):0;
   return selectedHolding;
}
bool FixtureSelectHolding(const ulong ticket)
{
   selectedHolding=ticket;
   return ticket>0 && ticket<=(ulong)FixturePositions();
}
// Never consult terminal history for the synthetic identifier.
bool FixturePositionHistory(const ulong identifier){fixtureHistoryIdentifier=identifier;return false;}
string FixtureSymbol(const ENUM_POSITION_PROPERTY_STRING key){return key==POSITION_SYMBOL?_Symbol:"";}
double FixtureAmount(const ENUM_POSITION_PROPERTY_DOUBLE key)
{
   if(fixtureGroup && (selectedHolding==1 || fixtureBothMatch))
   {
      if(key==POSITION_SL)return fixtureStop;
      if(key==POSITION_TP)return fixtureTarget;
   }
   return key==POSITION_VOLUME?0.01:key==POSITION_PRICE_OPEN?100:0;
}
bool FixtureProjection(const long chart,const int window,const datetime time,const double price,int &x,int &y)
{x=500;y=236;return true;}
long FixtureChart(const long chart,const ENUM_CHART_PROPERTY_INTEGER key,const int window=0)
{
   if(key==CHART_WIDTH_IN_PIXELS && fixtureWidth>0)return fixtureWidth;
   if(key==CHART_HEIGHT_IN_PIXELS && fixtureHeight>0)return fixtureHeight;
   return ChartGetInteger(chart,key,window);
}
string timerAlert="";
bool FixtureFast(const int ms){fastCalls++;return ms==250 && timerCase==0;}
bool FixtureSlow(const int seconds){slowCalls++;return seconds==1 && timerCase==1;}
void FixtureKill(){kills++;}
void FixtureAlert(const string message){timerAlert=message;}
bool FixtureSetting(const long chart,const ENUM_CHART_PROPERTY_INTEGER key,const long value)
{
   if(key==CHART_SHOW_OBJECT_DESCR || key==CHART_SHOW_TRADE_HISTORY || key==CHART_SHOW_TRADE_LEVELS)
      layersChanged=true;
   settingCalls++;return true;
}
bool FixtureSetting(const long chart,const ENUM_CHART_PROPERTY_INTEGER key,const int window,const long value)
{return FixtureSetting(chart,key,value);}
#define EventSetMillisecondTimer FixtureFast
#define EventSetTimer FixtureSlow
#define EventKillTimer FixtureKill
#define Alert FixtureAlert
#define ChartSetInteger FixtureSetting
#define ChartGetInteger FixtureChart
#define ChartTimePriceToXY FixtureProjection
#define SymbolInfoTick FixtureTick
#define _Digits fixtureDigits
#define PositionsTotal FixturePositions
#define PositionGetTicket FixtureTicket
#define PositionSelectByTicket FixtureSelectHolding
#define HistorySelectByPosition FixturePositionHistory
#define PositionGetString FixtureSymbol
#define PositionGetInteger FixturePositionValue
#define PositionGetDouble FixtureAmount
#define OnInit PanelFixtureInit
#define OnDeinit PanelFixtureDeinit
#define OnTick PanelFixtureTick
#define OnTimer PanelFixtureTimer
#define OnChartEvent PanelFixtureEvent
#define OnTradeTransaction PanelFixtureTransaction
#include "../Experts/Chu_Sniper_Manager.mq5"
#undef JournalOrigin
#undef EventSetMillisecondTimer
#undef EventSetTimer
#undef EventKillTimer
#undef Alert
#undef ChartSetInteger
#undef ChartGetInteger
#undef ChartTimePriceToXY
#undef _Digits
#undef SymbolInfoTick
#undef PositionsTotal
#undef PositionGetTicket
#undef PositionSelectByTicket
#undef HistorySelectByPosition
#undef PositionGetString
#undef PositionGetInteger
#undef PositionGetDouble
#undef OnInit
#undef OnDeinit
#undef OnTick
#undef OnTimer
#undef OnChartEvent
#undef OnTradeTransaction
#undef GuardianAccountRoot

long FixturePositionValue(const ENUM_POSITION_PROPERTY_INTEGER key)
{
   if(key==POSITION_IDENTIFIER)return selectedHolding==2?502:fixtureIdentifier;
   if(key==POSITION_TYPE && selectedHolding==2 && fixtureUnknownSide)SetUserError(42);
   return key==POSITION_MAGIC?(long)Magic:fixtureSide;
}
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
void CheckOtherProjection(const bool cancelTP)
{
   // After an Apply the line can remain visible, even for adapted levels.
   // Draw only the footer so the flat fixture need not invent live holdings.
   breakEvenShown=cancelTP;takeProfitShown=!cancelTP;
   string tag=cancelTP?"TP":"BE";
   csmPanelStatus=tag+" SELL proyectado: pendiente de aplicar";
   RefreshProjectionStatus();
   DrawPanelStatus(8,400,"");
   Check(PanelInputText("status")=="Proyeccion "+tag+" cancelada" &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==PanelInputText("status"),
         tag+" dismissal does not assume the remaining line is unapplied");
   breakEvenShown=false;takeProfitShown=false;
}
void EditField(const string key,const string text)
{
   string name=PanelObjectName(key);
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   long x=0;double y=0;
   PanelFixtureEvent(CHARTEVENT_OBJECT_ENDEDIT,x,y,name);
}
void CheckRejectedLot(const string text)
{
   string field=PanelObjectName("riskval");
   EditField("riskval","0.015");
   EditField("riskval",text);
   Check(PanelInputText("riskval")=="0.015" && PanelInputNumber("riskval")==0.015 &&
         ObjectGetInteger(0,field,OBJPROP_BORDER_COLOR)==highlightColor &&
         StringFind(ObjectGetString(0,field,OBJPROP_TOOLTIP),"invalido")>=0,
         "unrepresentable fixed lot rejected "+text);
   EditField("riskval","0.01");
   Check(PanelInputText("riskval")=="0.01" && PanelInputNumber("riskval")==0.01 &&
         ObjectGetInteger(0,field,OBJPROP_BORDER_COLOR)==PanelAccent(CSM_PANEL_NAVY) &&
         StringFind(ObjectGetString(0,field,OBJPROP_TOOLTIP),"invalido")<0,
         "valid fixed lot corrects "+text);
}
void CheckNumericFields()
{
   csmPanelStatus="";
   riskMode=2;
   CheckRejectedLot("0.00999999999999996");
   CheckRejectedLot("0,01000000000000004");
   CheckRejectedLot("0.11000000000000014");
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
void CheckUncommittedEdits()
{
   riskMode=2;
   EditField("points","5000");EditField("riskval","0.02");EditField("amount","50");
   // Native edit text is observable before ENDEDIT. An interrupted edit
   // must not change the summary, the saved preferences or the next action.
   ObjectSetString(0,PanelObjectName("riskval"),OBJPROP_TEXT,"0.03");
   ObjectSetString(0,PanelObjectName("amount"),OBJPROP_TEXT,"5");
   RenderPanel();
   Check(StringFind(PanelInputText("quickInfo"),"0.02 lotes")>=0 &&
         PanelInputNumber("amount")==50,"unfinished fields preserve committed sizing and exit target");
   panelStateFile=StringFormat("SJ007_T02_Panel_%I64u_%I64u.txt",GetTickCount64(),GetMicrosecondCount());
   if(FileIsExist(panelStateFile) || FileIsExist(panelStateFile+".tmp"))
   {Check(false,"existing state fixture");return;}
   Print("Panel status fixture file: ",panelStateFile);
   activePanelScope=CurrentPanelScope();panelStateReady=true;
   SavePanelState();
   int handle=FileOpen(panelStateFile,FILE_READ|FILE_TXT|FILE_ANSI);
   string fields[];
   int count=handle==INVALID_HANDLE?0:StringSplit(FileReadString(handle),'|',fields);
   if(handle!=INVALID_HANDLE)FileClose(handle);
   Check(count>=24 && StringToDouble(fields[21])==0.02 && StringToDouble(fields[22])==50,
         "periodic save ignores unfinished edits");
   ObjectSetString(0,PanelObjectName("riskval"),OBJPROP_TEXT,"-");
   ObjectSetString(0,PanelObjectName("amount"),OBJPROP_TEXT,"");
   CapturePanelInputs();
   ObjectsDeleteAll(0,panelObjectPrefix);ArrayResize(panelObjects,0);
   LoadPanelState();RenderPanel();
   Check(PanelInputText("riskval")=="0.02" && PanelInputText("amount")=="50",
         "same-scope reinit ignores invalid edit buffers");
   EditField("riskval","0.03");EditField("amount","5");
   Check(StringFind(PanelInputText("quickInfo"),"0.03 lotes")>=0 && PanelInputNumber("amount")==5,
         "completed edits update sizing and exit target");
   panelStateReady=false;
}
void CheckZeroStopSize()
{
   riskMode=2;
   double minimum=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),lot=0,loss=0;
   EditField("riskval",DoubleToString(minimum,8));
   MqlTick quote;
   if(!SymbolInfoTick(_Symbol,quote)){Check(false,"quote needed for sizing");return;}
   double entry=NormalizeTradePrice(quote.ask);
   Check(CalculateOrderSize(1,false,quote,entry,0,0,lot,loss,true) && lot==minimum,
         "zero-stop preview uses committed minimum fixed size");
   ObjectSetString(0,PanelObjectName("riskval"),OBJPROP_TEXT,"-");
   Check(CalculateOrderSize(1,false,quote,entry,0,0,lot,loss,true) && lot==minimum,
         "zero-stop preview ignores unfinished fixed size");
   EditField("riskval","0");
   Check(!CalculateOrderSize(1,false,quote,entry,0,0,lot,loss,true),
         "zero-stop preview rejects committed zero fixed size");
}
void CheckRestoredNumbers(const string points,const string risk,const string amount,const bool valid,
                          const string ratio="2")
{
   ResetPanelOperationalState();
   string record="CSM170|12|20|1|0|1|2|0|1|0|0|0|1|0|0|"+points+"|"+ratio+"|0|0|0|0|"+risk+"|"+amount+"|0|1|1|0|0";
   RestorePanelRecord(record);
   bool restored=riskMode==2 && stopDistancePoints==StringToDouble(points) &&
      PanelInputNumber("riskval")==0.02 && PanelInputNumber("amount")==50;
   Check(valid?restored:(riskMode==0 && stopDistancePoints==250 && !orderPrepared),
         "saved fields "+points+" / "+ratio+" / "+risk+" / "+amount);
}
void CheckResponse(const string action,const uint code,const ulong order,const ulong deal,
                   const bool rejected,const ulong replaced=0)
{
   MqlTradeResult response={};
   response.retcode=code;response.order=order;response.deal=deal;
   response.comment="Synthetic broker response with additional detail";
   csmPanelStatus=BrokerFailureStatus(action,response,replaced);
   RenderPanel();
   string status=PanelInputText("status");
   string tooltip=ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP);
   bool unknown=StringFind(status,"sin confirmar")>=0 && StringFind(status,"revisa broker")>=0;
   bool refusal=StringFind(status,"rechazo")>=0 || StringFind(status,"NO creada")>=0;
   Check(StringFind(tooltip,status)==0 && StringFind(tooltip,response.comment)>=0 &&
         StringFind(status,action)>=0 && unknown==!rejected && refusal==rejected &&
         (replaced==0 || (StringFind(status,"eliminada")>=0 && StringFind(tooltip,"#42")>=0)) &&
         (rejected || StringFind(status,"NO creada")<0),
         StringFormat("%s %u %s",action,code,rejected?"rejected":"unconfirmed"));
   if(replaced>0 && code==TRADE_RETCODE_TIMEOUT)
   {
      string guardian="Guardian: reserva pendiente CSG-01234567890123456789012345";
      DrawPanelStatus(8,400,guardian);
      string alert=PanelInputText("status");
      string detail=ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP);
      Check(StringFind(alert,"reemplazo sin confirmar")>=0 && StringFind(detail,guardian)>=0 &&
            StringFind(detail,"#42")>=0,"uncertainty visible alongside pending reservation details");
   }
}
void CheckLicenseTransition(const bool compact)
{
   // Post-verification claims and a local clock sample, no actual key.
   panelMinimized=compact;
   chuVerified=CHU_LICENSE_VALID;chuClaims.account=0;chuClaims.issued=100;chuClaims.expires=200;
   ChuRefreshLicenseAt(99);
   csmPanelStatus=ChuLicenseCaption(chuLicenseStatus);
   RenderPanel();
   string layout=compact?"compact":"expanded";
   Check(PanelInputText("status")=="License Not Yet Valid" && PanelInputText("send")=="License Not Yet Valid",
         layout+" before issue");
   ChuRefreshLicenseAt(100);RenderPanel();
   Check(StringFind(PanelInputText("title"),"Licensed")>=0 && StringFind(PanelInputText("send"),"Confirmar")==0 &&
         PanelInputText("status")=="Licensed" && ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)=="Licensed",
         layout+" issue without ticks");
   ChuRefreshLicenseAt(200);RenderPanel();
   Check(PanelInputText("status")=="License Expired" && PanelInputText("send")=="License Expired",
         layout+" expiry without ticks");
   csmPanelStatus="ALERTA: revisa broker";
   ChuRefreshLicenseAt(100);RenderPanel();
   Check(PanelInputText("status")=="ALERTA: revisa broker",layout+" activation preserves alert");
}
void CheckNarrowTitle(const ChuLicenseStatus status,const string expected)
{
   panelMinimized=false;panelDrawScale=0.40;chuLicenseStatus=status;
   DrawPanelTitle(8,7);
   string title=PanelInputText("title");
   Check(StringFind(title,"Chu Sniper v")==0 && StringFind(title," DEMO "+expected)>=0 &&
         StringFind(ObjectGetString(0,PanelObjectName("title"),OBJPROP_TOOLTIP),expected)>=0,
         "narrow title keeps identity and "+expected);
}
void CheckStartup(const int mode)
{
   timerCase=mode;timerAlert="";fastCalls=0;slowCalls=0;kills=0;settingCalls=0;
   activePanelScope=CurrentPanelScope();
   string marker=PanelObjectName("held");
   if(mode==2)ObjectCreate(0,marker,OBJ_LABEL,0,0,0);
   savedRiskText="0.37";
   int startup=PanelFixtureInit();
   if(mode==2)
   {
      PanelFixtureDeinit(REASON_INITFAILED);
      Check(startup==INIT_FAILED && fastCalls==1 && slowCalls==1 && kills==0 && settingCalls==0 &&
            StringFind(timerAlert,"MT5")>=0 && ObjectFind(0,marker)>=0 && savedRiskText=="0.37",
            "both timers failed leaves chart and settings untouched");
      ObjectDelete(0,marker);
      return;
   }
   bool ok=startup==INIT_SUCCEEDED && fastCalls==1 && slowCalls==mode && settingCalls>0 &&
      (mode==1?StringFind(timerAlert,"1 s")>=0:timerAlert=="") &&
      (StringFind(PanelInputText("trail"),"1 s")>=0)==(mode==1);
   if(mode==1)
   {
      ok=ok && StringFind(PanelInputText("title"),"License Required")>=0;
      csmPanelStatus="ALERTA: revisa broker";panelMinimized=true;RenderPanel();
      ok=ok && PanelInputText("status")=="ALERTA: revisa broker" &&
         StringFind(ObjectGetString(0,PanelObjectName("title"),OBJPROP_TOOLTIP),"1 s")>=0;
      panelMinimized=false;
   }
   PanelFixtureDeinit(REASON_CHARTCHANGE);
   Check(ok && kills==1,mode==1?"visible one second fallback":"normal timer only");
}
long ControlPosition(const string key,const ENUM_OBJECT_PROPERTY_INTEGER property)
{return ObjectGetInteger(0,PanelObjectName(key),property);}
void DragControl(const string key,const int dx,const int dy)
{
   int x=(int)ControlPosition(key,OBJPROP_XDISTANCE)+3;
   int y=(int)ControlPosition(key,OBJPROP_YDISTANCE)+3;
   HandleChartMouseMove(x,y,"1");
   HandleChartMouseMove(x+dx,y+dy,"1");
   HandleChartMouseMove(x+dx,y+dy,"0");
}
void CheckLayout()
{
   ResetPanelOperationalState();
   ArrayResize(panelObjects,0);ArrayResize(priceLevels,0);
   fixtureWidth=678;fixtureHeight=472;
   RenderPanel();
   DragControl("title",62,4);
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==74 && ControlPosition("bg",OBJPROP_YDISTANCE)==24,
         "deliberate move changes the visible panel position");
   fixtureHeight=148;RenderPanel();
   Check(ControlPosition("bg",OBJPROP_YDISTANCE)==0 && ControlPosition("bg",OBJPROP_YSIZE)<=148,
         "small inactive viewport still fits the panel");
   panelStateFile=StringFormat("SJ007_T02_Panel_%I64u_%I64u.txt",GetTickCount64(),GetMicrosecondCount());
   if(FileIsExist(panelStateFile) || FileIsExist(panelStateFile+".tmp"))
   {Check(false,"existing layout fixture");return;}
   Print("Panel status fixture file: ",panelStateFile);
   panelStateReady=true;SavePanelState();panelStateReady=false;
   int f=FileOpen(panelStateFile,FILE_READ|FILE_TXT|FILE_ANSI);
   string record=f==INVALID_HANDLE?"":FileReadString(f);
   if(f!=INVALID_HANDLE)FileClose(f);
   Check(StringFind(record,"CSM170|74|24|")==0,"inactive save retains the chosen offset");
   fixtureHeight=472;RenderPanel();
   Check(ControlPosition("bg",OBJPROP_YDISTANCE)==24,"reactivation restores the chosen offset");
   ResetPanelOperationalState();RestorePanelRecord(record);RenderPanel();
   Check(ControlPosition("bg",OBJPROP_YDISTANCE)==24,"disk recovery restores the chosen offset");
   fixtureHeight=148;RenderPanel();
   DragControl("title",20,0);
   fixtureHeight=472;RenderPanel();
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==94 && ControlPosition("bg",OBJPROP_YDISTANCE)==24,
         "horizontal move preserves a temporarily constrained vertical offset");
   fixtureWidth=150;RenderPanel();
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==0 && ControlPosition("bg",OBJPROP_XSIZE)<=150,
         "preferred horizontal offset never pushes the panel offscreen");
   fixtureWidth=678;RenderPanel();
   DragControl("resize",46,44);
   Check(ControlPosition("bg",OBJPROP_YDISTANCE)==0 && ControlPosition("bg",OBJPROP_YSIZE)<=472,
         "deliberate enlargement remains visible");
   panelMinimized=true;RenderPanel();
   Check(ControlPosition("bg",OBJPROP_YDISTANCE)==24 && ControlPosition("bg",OBJPROP_XDISTANCE)==94,
         "compact view uses preferred coordinates when they fit");
   panelMinimized=false;RenderPanel();
   DragControl("resize",-46,-44);
   Check(ControlPosition("bg",OBJPROP_YDISTANCE)==24 && ControlPosition("bg",OBJPROP_XDISTANCE)==94,
         "shrinking an expanded panel recovers both offsets");
   fixtureWidth=0;fixtureHeight=0;
}
void CheckGroupCoverage(const int direction)
{
   ResetPanelOperationalState();
   fixtureGroup=true;groupMode=true;
   fixtureSide=direction>0?POSITION_TYPE_BUY:POSITION_TYPE_SELL;
   tradeSide=breakEvenSide=takeProfitSide=direction;
   breakEvenShown=takeProfitShown=true;
   double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   breakEvenPrice=fixtureStop=NormalizeTradePrice((1000-10*direction)*tick);
   takeProfitPrice=fixtureTarget=NormalizeTradePrice((1000+10*direction)*tick);
   string side=direction>0?"BUY ":"SELL ";
   fixtureUnknownSide=true;
   RenderPanel();
   Check(PanelInputText("apply")=="BE no disp." && PanelInputText("applyTP")=="TP no disp." &&
         PanelInputText("tpcoverage")=="No disponible" &&
         StringFind(ObjectGetString(0,PanelObjectName("apply"),OBJPROP_TOOLTIP),"Alcance sin verificar")>=0,
         side+"matched subset cannot confirm group coverage");
   fixtureUnknownSide=false;
   RenderPanel();
   Check(PanelInputText("tpcoverage")=="1/2 cubiertas" && PanelInputText("tpnet")=="--",
         side+"verified partial coverage despite missing fees");
   fixtureBothMatch=true;
   RenderPanel();
   Check(PanelInputText("apply")=="BE aplicado" && PanelInputText("applyTP")=="TP aplicado" &&
         PanelInputText("tpcoverage")=="2/2 cubiertas" && PanelInputText("tpnet")=="--",
         side+"verified complete coverage despite missing fees");
   tradeSide=-direction;RenderPanel();
   chartLineDragging=true;chartDragKey=direction>0?"ManagedTP":"BE";
   fixtureUnknownSide=true;
   RefreshManagementProjectionDuringDrag(true);
   Check(PanelInputText("apply")=="BE no disp." && PanelInputText("applyTP")=="TP no disp." &&
         PanelInputText("tpcoverage")=="No disponible" &&
         StringFind(ObjectGetString(0,PanelObjectName("tpcoverage"),OBJPROP_TOOLTIP),"Alcance sin verificar")>=0,
         side+"pinned projections lose group coverage while dragging");
   fixtureUnknownSide=false;
   RefreshManagementProjectionDuringDrag(true);
   Check(PanelInputText("apply")=="BE aplicado" && PanelInputText("applyTP")=="TP aplicado" &&
         PanelInputText("tpcoverage")=="2/2 cubiertas",side+"pinned projections recover during drag");
   chartLineDragging=false;chartDragKey="";
   fixtureGroup=fixtureBothMatch=false;fixtureSide=POSITION_TYPE_BUY;
   RenderPanel();
   Check(!breakEvenShown && !takeProfitShown && PanelInputText("tpcoverage")=="--",
         side+"verified empty selection dismisses projections");
}
void CheckProjectionDrag()
{
   ResetPanelOperationalState();fixtureWidth=1000;fixtureHeight=472;
   RenderPanel();DragControl("title",62,4);
   fixtureHolding=true;breakEvenShown=true;breakEvenPrice=100;
   fixtureIdentifier=0;fixtureHistoryIdentifier=0;
   RenderPanel();
   Check(breakEvenShown && fixtureHistoryIdentifier==0 &&
         StringFind(PanelInputText("scopeinfo"),"Alcance y flotante sin verificar")>=0 &&
         StringFind(PanelInputText("beinfo"),"estimacion no disponible")>=0,
         "unidentified holding keeps manual BE without a verified scope");
   fixtureIdentifier=501;
   RenderPanel();
   Check(breakEvenShown && fixtureHistoryIdentifier==501 &&
         StringFind(PanelInputText("scopeinfo"),"1 posiciones | Flotante sin verificar")>=0 &&
         StringFind(PanelInputText("beinfo"),"estimacion no disponible")>=0,
         "unavailable opening costs suppress floating and restored BE estimates");
   chartLineDragging=true;chartDragKey="BE";
   RefreshManagementProjectionDuringDrag(true);
   Check(breakEvenShown && StringFind(PanelInputText("beinfo"),"estimacion no disponible")>=0,
         "drag keeps manual BE without an unverified profit figure");
   chartLineDragging=false;chartDragKey="";
   Check(ControlPosition("bg",OBJPROP_YDISTANCE)==24 && ControlPosition("bg",OBJPROP_YSIZE)==442 &&
         ControlPosition("beinfo",OBJPROP_XDISTANCE)>534,"BE caption initially fits beside panel");
   DragControl("title",126,0);
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==200 && ControlPosition("bg",OBJPROP_YDISTANCE)==1 &&
         ControlPosition("bg",OBJPROP_YSIZE)==471,"horizontal movement places BE in footer");
   panelStateFile=StringFormat("SJ007_T02_Panel_%I64u_%I64u.txt",GetTickCount64(),GetMicrosecondCount());
   if(FileIsExist(panelStateFile) || FileIsExist(panelStateFile+".tmp"))
   {Check(false,"existing projection fixture");return;}
   Print("Panel status fixture file: ",panelStateFile);
   panelStateReady=true;SavePanelState();panelStateReady=false;
   int f=FileOpen(panelStateFile,FILE_READ|FILE_TXT|FILE_ANSI);
   string record=f==INVALID_HANDLE?"":FileReadString(f);
   if(f!=INVALID_HANDLE)FileClose(f);
   Check(StringFind(record,"CSM170|200|24|")==0,"footer leaves the untouched axis intact on disk");
   fixtureHolding=false;RenderPanel();
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==200 && ControlPosition("bg",OBJPROP_YDISTANCE)==24,
         "dismissing BE recovers Y after horizontal drag");
   int x=(int)ControlPosition("title",OBJPROP_XDISTANCE)+3,y=(int)ControlPosition("title",OBJPROP_YDISTANCE)+3;
   HandleChartMouseMove(x,y,"1");fixtureWidth=520;
   HandleChartMouseMove(x,y-4,"1");HandleChartMouseMove(x,y-4,"0");
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==60 && ControlPosition("bg",OBJPROP_YDISTANCE)==20,
         "narrowing during vertical movement keeps the panel visible");
   fixtureWidth=1000;RenderPanel();
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==200 && ControlPosition("bg",OBJPROP_YDISTANCE)==20,
         "vertical drag preserves preferred X");
   HandleChartMouseMove(x,y-4,"1");fixtureHeight=443;
   HandleChartMouseMove(x+12,y-4,"1");
   panelGestureLastEvent=GetTickCount64()-20001;PanelFixtureTimer();
   HandleChartMouseMove(x+12,y-4,"0");fixtureHeight=472;RenderPanel();
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==212 && ControlPosition("bg",OBJPROP_YDISTANCE)==20,
         "interrupted drag retains only deliberate movement");
   ResetPanelOperationalState();
   RestorePanelRecord("CSM140|-5|999999|1|0|1|2|0|1|0|0|0|1|0|0|250|2|0|0|0|0|0.02|50|0");
   RenderPanel();
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==0 && ControlPosition("bg",OBJPROP_YDISTANCE)==30 &&
         PanelInputNumber("riskval")==0.02,"out-of-bounds legacy offsets remain visible");
   ResetPanelOperationalState();RestorePanelRecord("CSM140|broken");RenderPanel();
   Check(ControlPosition("bg",OBJPROP_XDISTANCE)==12 && ControlPosition("bg",OBJPROP_YDISTANCE)==20,
         "invalid legacy record leaves defaults intact");
   fixtureWidth=0;fixtureHeight=0;
}
string JournalHelp(){return ObjectGetString(0,PanelObjectName("journal"),OBJPROP_TOOLTIP);}
void CheckHeartbeatRecovery()
{
   // Refusals persist a Guardian denial. Isolate that record from the
   // independent clean-chart test and keep the permission key synthetic.
   string previous=panelGuardianRoot;
   panelGuardianRoot=previous+"admission\\";
   guardianRoot=panelGuardianRoot;
   journalRoot="panel-test-"+JournalUInt(GetMicrosecondCount());
   journalDevice="11111111-1111-4111-8111-111111111111";
   journalSession="22222222-2222-4222-8222-222222222222";
   journalActivated=true;heartbeatReply=200;
   ArrayResize(journalQueueFiles,1);journalQueueFiles[0]="synthetic.packet";
   JournalHeartbeat(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"historial pendiente")>=0 && StatusFits("journal") &&
         StringFind(JournalHelp(),"History pending")>=0,
         "admission does not confirm an outstanding import");
   heartbeatReply=-1;JournalHeartbeat(30000);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"sin contacto")>=0 && StringFind(JournalHelp(),"120")>=0 &&
         StringFind(JournalHelp(),"Retrying")>=0 && StringFind(JournalHelp(),"red")>=0 &&
         ArraySize(journalQueueFiles)==1 && journalQueueFiles[0]=="synthetic.packet" && !JournalOnlineFresh(),
         "a missed reply withdraws permission and retains evidence for retry");
   heartbeatReply=200;JournalHeartbeat(35000);
   journalCursor=(long)TimeCurrent();ArrayResize(journalQueueFiles,0);
   JournalHeartbeat(65000);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"contacto reciente")>=0 && JournalOnlineFresh() &&
         StringFind(JournalHelp(),"Recent heartbeat")>=0,
         "a matching heartbeat restores recent contact");
   heartbeatReply=429;JournalHeartbeat(95000);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"5/5")>=0 && StringFind(JournalHelp(),"Choose one")>=0 &&
         GuardianDenied(guardianRoot) && !journalStorageFailed && !JournalOnlineFresh(),
         "capacity refusal records the denial and explains how to switch");
   heartbeatReply=423;JournalHeartbeat(110000);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"pausa")>=0 && !JournalOnlineFresh(),
         "a deliberate pause is distinct from losing contact");
   ArrayResize(journalQueueFiles,1);journalQueueFiles[0]="synthetic.packet";
   heartbeatReply=403;refusalBody="{\"detail\":\"license_expired\"}";
   JournalHeartbeat(125000);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"licencia caducada")>=0 && StringFind(JournalHelp(),"License expired")>=0 &&
         !JournalOnlineFresh() && !journalRevoked,"expiry calls for renewal without revoking the device");
   refusalBody="{\"detail\":\"license_revoked\"}";
   JournalHeartbeat(240000);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"licencia revocada")>=0 && StringFind(JournalHelp(),"License revoked")>=0 &&
         !JournalOnlineFresh() && !journalRevoked && ArraySize(journalQueueFiles)==1,"license revocation keeps queued facts");
   heartbeatReply=401;refusalBody="{\"detail\":\"account_archived\"}";
   JournalHeartbeat(360000);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"cuenta archivada")>=0 && StringFind(JournalHelp(),"Restore")>=0,
         "archive calls for restoration");
   journalRevoked=false;refusalBody="{\"detail\":\"device_revoked\"}";
   JournalHeartbeat(480000);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"dispositivo revocado")>=0 && StringFind(JournalHelp(),"Reconcile")>=0 &&
         journalRevoked,"device revocation calls for reconciliation");
   refusalBody="";
   panelGuardianRoot=previous;
   guardianRoot=previous;
}
void CheckPendingRecovery()
{
   JournalResetActivation();
   journalToken=journalCodeHash="";
   StringInit(fixtureCode,43,'a');
   heartbeatReply=401;refusalBody="{\"detail\":\"account_archived\"}";
   JournalStartActivation(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"cuenta archivada")>=0 &&
         StringFind(JournalHelp(),"Restaura")>=0 && StringFind(JournalHelp(),"new code")>=0,
         "archive before activation calls for restoration and a fresh code");
   journalPending="pending";journalAccessHint="";
   JournalPair(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"cuenta archivada")>=0 &&
         StringFind(JournalHelp(),"codigo nuevo")>=0 && StringFind(JournalHelp(),"Restore")>=0,
         "archive before pairing calls for restoration and a fresh code");
   heartbeatReply=409;refusalBody="{\"detail\":\"invalid_history_start\"}";
   journalPending="";
   JournalStartActivation(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"fecha inicial")>=0 &&
         StringFind(JournalHelp(),"initial date")>=0 && StringFind(JournalHelp(),"1970-01-03")>=0,
         "invalid initial date before activation calls for correction in Journal");
   journalPending="pending";journalAccessHint="";
   JournalPair(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"fecha inicial")>=0 &&
         StringFind(JournalHelp(),"3000-12-31")>=0 && !journalActivated,
         "pending device can retry after date correction");
   refusalBody="{\"detail\":\"Account identity or currency mismatch\"}";
   JournalPair(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"cuenta y moneda")>=0 &&
         StringFind(JournalHelp(),"broker, server, login and currency")>=0,
         "identity conflict explains what to check in both languages");
   heartbeatReply=403;refusalBody="{\"detail\":\"license_revoked\"}";
   journalPending="";
   JournalStartActivation(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"licencia revocada")>=0 &&
         StringFind(JournalHelp(),"Renew")>=0 && StringFind(JournalHelp(),"new code")>=0 && !journalActivated,
         "revocation before activation requires renewal before a fresh code");
   journalPending="pending";
   JournalPair(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"licencia revocada")>=0 &&
         StringFind(JournalHelp(),"Renueva")>=0 && StringFind(JournalHelp(),"codigo nuevo")>=0 &&
         !journalResumePending && !journalActivated,"revocation during pairing keeps the renewal remedy");
   refusalBody="{\"detail\":\"license_expired\"}";
   JournalPair(0);RenderPanel();
   Check(StringFind(JournalHelp(),"License expired")>=0 && StringFind(JournalHelp(),"codigo nuevo")>=0,
         "an expired license requires renewal before replacing the unfinished code");
   refusalBody="{\"detail\":\"private-value\"}";
   JournalPair(0);RenderPanel();
   Check(StringFind(JournalHelp(),"online license")>=0 && StringFind(JournalHelp(),"private-value")<0 &&
         StringFind(PanelInputText("journal"),"private-value")<0,"an unknown refusal never displays the server reply");
   heartbeatReply=426;refusalBody="";
   JournalPair(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"actualiza Manager")>=0 &&
         StringFind(JournalHelp(),"Install")>=0 && StringFind(JournalHelp(),"Journal > MT5")>=0,
         "unsupported build directs both languages to the approved download");
   heartbeatReply=401;refusalBody="{\"detail\":\"Generate a new pairing code\"}";
   JournalPair(0);JournalPair(0);RenderPanel();
   Check(StringFind(PanelInputText("journal"),"genera otro codigo")>=0 &&
         StringFind(JournalHelp(),"new code")>=0 && StringFind(JournalHelp(),"JournalPairingCode")>=0,
         "expired attempt offers a new code in both languages after checking for a lost reply");
   fixtureCode=refusalBody="";
}
void CheckSecondary()
{
   reporting=true;testerMode=true;JournalInit();RenderPanel();
   Check(!PanelControlVisible("journal") && lockOpens==0,"tester never claims an account sender");
   testerMode=false;
   fixtureOrigin="http://example.invalid";JournalInit();RenderPanel();
   Check(StringFind(PanelInputText("journal"),"origen")>=0 && StringFind(JournalHelp(),"Check account")>=0 &&
         lockOpens==0 && deviceReads==0,
         "invalid origin never implies a live sender");
   fixtureOrigin="https://earlier.invalid";JournalInit();RenderPanel();
   Check(StringFind(PanelInputText("journal"),"origen")>=0 && StringFind(JournalHelp(),"No cambies")>=0 &&
         StringFind(JournalHelp(),"original service")>=0 && StringFind(JournalHelp(),JOURNAL_TRUSTED_ORIGIN)<0 &&
         lockOpens==0 && deviceReads==0 && httpCalls==0,
         "earlier service requires its matching build without switching queues");
   fixtureOrigin=JOURNAL_TRUSTED_ORIGIN;
   JournalInit();JournalTimer();
   string scope=JournalHash(journalIdentity+"|"+fixtureOrigin);
   string key=JournalPermissionKey("11111111-1111-4111-8111-111111111111");
#ifdef CHU_JOURNAL_QA
   Check(journalRoot=="CSM_QA\\CSJ\\sync-"+scope+"\\" &&
         journalIdeaRoot=="CSM_QA\\CSJ\\acct-"+journalIdentity+"\\ideas\\" &&
         StringFind(key,"CSQ.")==0,"loopback sync, ideas and permissions are isolated");
#else
   Check(journalRoot=="CSJ\\sync-"+scope+"\\" &&
         journalIdeaRoot=="CSJ\\acct-"+journalIdentity+"\\ideas\\" &&
         StringFind(key,"CSJ.")==0,"standard profile keeps existing records and permissions");
#endif
   chuLicenseStatus=CHU_LICENSE_MISSING;csmPanelStatus="License Required";RenderPanel();
   Check(lockOpens==1 && deviceReads==0 && httpCalls==0,"secondary never loads credentials or sends");
   Check(PanelControlVisible("journal") && StringFind(PanelInputText("journal"),"no envia")>=0 &&
      StringFind(PanelInputText("journal"),"emisor")>=0 && PanelInputText("status")=="License Required",
      "secondary identifies its role without replacing license state");
   fixtureWidth=572;fixtureHeight=179;
   string known=panelGuardianRoot;
   panelGuardianRoot="";RenderPanel();
   Check(StatusFits() && StatusFits("journal") && PanelInputText("journal")=="Journal: no envia | revisa emisor" &&
         PanelInputText("status")=="Guardian: bloqueado | License Required",
         "narrow standby and blocked license messages remain readable together");
   panelGuardianRoot=known;fixtureWidth=fixtureHeight=0;
   string help=JournalHelp();
   Check(StringFind(help,"JournalEnabled")>=0 && StringFind(help,"F7")>=0 &&
      StringFind(help,"false")>=0 && StringFind(help,"true")>=0 && StringFind(help,"permisos")>=0,
      "secondary explains recovery without assuming the lock is held");
   lockAvailable=true;JournalTimer();
   Check(lockOpens==1 && deviceReads==0 && httpCalls==0,"released lock never starts a standby sender");
   fixtureWidth=460;fixtureHeight=560;fixtureHolding=true;
   breakEvenShown=true;breakEvenSide=1;breakEvenPrice=100;RenderPanel();
   Check(PanelControlVisible("beinfo") && ControlPosition("beinfo",OBJPROP_YDISTANCE)>=
         ControlPosition("journal",OBJPROP_YDISTANCE)+ControlPosition("journal",OBJPROP_YSIZE),
         "projection footer leaves sender role unobstructed");
   fixtureHolding=false;breakEvenShown=false;
   for(int mode=0;mode<2;mode++)
   {
      panelMinimized=mode==1;fixtureWidth=260;fixtureHeight=220;panelTimerSlow=true;
      csmPanelStatus="ALERTA: revisa broker";RenderPanel();
      DrawPanelStatus(8,409,"Guardian: reserva pendiente");
      long top=ControlPosition("journal",OBJPROP_YDISTANCE);
      long bottom=top+ControlPosition("journal",OBJPROP_YSIZE);
      Check(PanelControlVisible("journal") && StringFind(PanelInputText("journal"),"no envia")>=0 &&
            top>=ControlPosition("status",OBJPROP_YDISTANCE)+ControlPosition("status",OBJPROP_YSIZE) &&
            bottom<=fixtureHeight && bottom<=ControlPosition("bg",OBJPROP_YDISTANCE)+ControlPosition("bg",OBJPROP_YSIZE) &&
            PanelInputText("status")=="ALERTA: revisa broker" &&
            StringFind(ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP),"reserva pendiente")>=0 &&
            StringFind(ObjectGetString(0,PanelObjectName("title"),OBJPROP_TOOLTIP),"Timer 1 s")>=0,
            mode?"compact role preserves alerts":"small role preserves alerts");
   }
   panelMinimized=false;fixtureWidth=fixtureHeight=0;panelTimerSlow=false;
   JournalShutdown();reporting=false;JournalInit();RenderPanel();
   Check(!PanelControlVisible("journal") && lockCloses==0 && lockOpens==1,"disabled connector leaves no secondary notice");
   reporting=true;JournalInit();RenderPanel();
   Check(lockOpens==2 && deviceReads==1 && httpCalls==0 &&
         StringFind(PanelInputText("journal"),"emisor local")>=0 && JournalHelp()!=help &&
         StringFind(PanelInputText("journal"),"conectado")==-1,
         "explicit restart acquires sender and clears the previous notice");
   JournalHeartbeat(0);RenderPanel();
   Check(httpCalls==1 && journalRevoked && StringFind(PanelInputText("journal"),"acceso rechazado")>=0 &&
         StringFind(JournalHelp(),"revocacion")>=0 && StringFind(JournalHelp(),"concilia")>=0 &&
         StringFind(JournalHelp(),"F7")>=0,"token rejection explains reconciliation before re-pairing");
   Check(StringFind(JournalHelp(),"Archivada")>=0 && StringFind(JournalHelp(),"restaura")>=0 &&
         StringFind(JournalHelp(),"sin codigo")>=0,"archive permits same-device recovery before considering replacement");
   JournalShutdown();JournalInit();RenderPanel();
   Check(!journalRevoked && StringFind(PanelInputText("journal"),"emisor local")>=0 &&
         StringFind(JournalHelp(),"revocacion")==-1,"new initialization clears rejected access guidance");
   ArrayResize(journalQueueFiles,1);journalQueueFiles[0]="synthetic.packet";
   JournalSendQueued(0);RenderPanel();
   Check(httpCalls==2 && journalRevoked && ArraySize(journalQueueFiles)==1 &&
         journalQueueFiles[0]=="synthetic.packet" && StringFind(JournalHelp(),"Archivada")>=0,
         "event denial retains packet and gives the same archive guidance");
   JournalShutdown();stateReadable=false;JournalInit();RenderPanel();
   Check(journalStorageFailed && StringFind(PanelInputText("journal"),"archivos")>=0 &&
         StringFind(JournalHelp(),"Conserva")>=0,"storage failure preserves files and clears token notice");
   Check(!JournalSyncReady(0) && !JournalHeartbeat(0) && httpCalls==2,
         "unavailable storage stops all heartbeats");
   JournalShutdown();stateReadable=true;JournalInit();journalRejected=true;RenderPanel();
   Check(StringFind(PanelInputText("journal"),"cola")>=0 && StringFind(JournalHelp(),"Conserva")>=0,
         "permanent packet rejection calls for queue recovery");
   journalRejected=false;CheckHeartbeatRecovery();CheckPendingRecovery();
   JournalShutdown();reporting=false;JournalInit();RenderPanel();
   Check(lockCloses==4 && !PanelControlVisible("journal") && !journalRejected && !journalRevoked,
         "only acquired locks closed and opt-out resets errors");
}
void CheckIsolatedGuardian()
{
   string known=panelGuardianRoot;
   panelGuardianRoot="";csmPanelStatus="License Required";RenderPanel();
   Check(PanelInputText("status")=="Guardian: bloqueado | License Required",
         "unavailable account keeps both protection and license visible");
   panelGuardianRoot=known+"retained\\";
   if(GuardianReservationPath()!=panelGuardianRoot+"reservation" || FileIsExist(panelGuardianRoot+"mode"))
   {Check(false,"unsafe Guardian panel fixture");return;}
   Print("Panel Guardian fixture folder: ",panelGuardianRoot);
   bool written=GuardianWriteRecord(panelGuardianRoot+"mode","unknown");
   csmPanelStatus="License Required";RenderPanel();
   Check(written && PanelInputText("status")=="Guardian: bloqueado | License Required",
         "isolated retained marker preserves combined protection and licensing");
   panelGuardianRoot=known;RenderPanel();
   Check(PanelInputText("status")=="License Required","isolated clean chart has no retained status");
}
bool QuickQuotesMatch(const string bid,const string ask)
{
   string sell=PanelInputText("quickSell"),buy=PanelInputText("quickBuy");
   Print("Synthetic quick captions: ",sell," / ",buy);
   return sell=="SELL  "+bid && buy=="BUY  "+ask;
}
void CheckQuickQuotes()
{
   simulatedQuote=true;
   fixtureDigits=5;fixtureQuote.bid=1.08321;fixtureQuote.ask=1.08329;
   panelMinimized=false;RenderPanel();
   Check(QuickQuotesMatch("1.08321","1.08329"),
         "quick quotes distinguish five-digit bid and ask on the full panel");
   panelMinimized=true;RenderPanel();
   Check(QuickQuotesMatch("1.08321","1.08329") &&
         ControlPosition("quickSell",OBJPROP_XDISTANCE)+ControlPosition("quickSell",OBJPROP_XSIZE)
         <=ControlPosition("quickBuy",OBJPROP_XDISTANCE),"compact quick quotes retain prices and separate controls");
   fixtureQuote.bid=1.08322;fixtureQuote.ask=1.08330;
   Sleep(125);PanelFixtureTick();
   Check(QuickQuotesMatch("1.08322","1.08330"),
         "quick quotes refresh on a one-point tick");
   fixtureDigits=2;fixtureQuote.bid=100.12;fixtureQuote.ask=100.13;RenderPanel();
   Check(QuickQuotesMatch("100.12","100.13"),
         "quick quotes preserve two-decimal prices");
   fixtureQuote.bid=0;fixtureQuote.ask=0;RenderPanel();
   Check(QuickQuotesMatch("--","--"),
         "unavailable quick quotes keep the placeholder");
   simulatedQuote=false;fixtureDigits=_Digits;panelMinimized=false;
}
bool StatusFits(const string key="status")
{
   string name=PanelObjectName(key),font=ObjectGetString(0,name,OBJPROP_FONT);
   int points=(int)ObjectGetInteger(0,name,OBJPROP_FONTSIZE);
   int w=(int)ControlPosition(key,OBJPROP_XSIZE),h=(int)ControlPosition(key,OBJPROP_YSIZE);
   uint width=0,height=0;
   bool measured=TextSetFont(font,-10*points) && TextGetSize(PanelInputText(key),width,height);
   PrintFormat("Status pixels %dx%d button %dx%d font %s %d",width,height,w,h,font,points);
   // Pixel comparisons against taller buttons showed ink loss even with a
   // nine-pixel Arial line box inside a ten-pixel native button.
   if(points==6 && h<(font=="Trebuchet MS"?13:11))return false;
   return measured && points>=6 && width>0 && (int)width+4<=w && (int)height<=h;
}
void CheckNarrowAlert(const string message,const string outcome,const string context)
{
   string reservation="Guardian: reserva pendiente CSG-01234567890123456789012345";
   csmPanelStatus=message;
   DrawPanelStatus(8,409,reservation);
   string visible=PanelInputText("status");
   Check(StatusFits() && StringFind(visible,"ALERTA:")==0 && StringFind(visible,outcome)>=0 &&
         StringFind(visible,context)>=0 &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==reservation+" | "+message,
         "narrow alert preserves "+context+" / "+outcome);
}
void CheckActionStatus(const string role,const string action,const string result,const string required="")
{
   csmPanelStatus=action;
   DrawPanelStatus(8,409,role);
   string visible=PanelInputText("status");
   Check(StatusFits() && StringFind(visible,result)>=0 && (required=="" || StringFind(visible,required)>=0) &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==role+" | "+action,
         "action status "+result+" "+required);
}
// Replay the two-ticket Apply result from Chu_Exit_Tests through the EA's
// end-edit handler. The grant remains current while the action is refused.
void CheckRefusedEdit(const string side,const string key,const string valid)
{
   string grant="Guardian: v7 vigente";
   string covered="BE "+side+" 1/2";
   string refusal=covered+" | Guardian: account_risk | bloqueos 1 | 0 ex / 0 ad / 1 ig / 0 no sup / 0 fr / 0 otros";
   string field=PanelObjectName(key);
   EditField(key,"10");
   string previous=PanelInputText(key);
   csmPanelStatus=refusal;
   EditField(key,"bad");
   DrawPanelStatus(8,409,grant);
   string status=PanelInputText("status");
   Check(StatusFits() && StringFind(status,covered)==0 && StringFind(status,"account_risk")>0 &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==grant+" | "+refusal &&
         PanelInputText(key)==previous && ObjectGetInteger(0,field,OBJPROP_BORDER_COLOR)==highlightColor &&
         StringFind(ObjectGetString(0,field,OBJPROP_TOOLTIP),"invalido")>=0,
         covered+" refusal survives invalid "+key);
   EditField(key,valid);
   DrawPanelStatus(8,409,grant);
   Check(PanelInputText("status")==status && PanelInputText(key)==valid &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==grant+" | "+refusal &&
         ObjectGetInteger(0,field,OBJPROP_BORDER_COLOR)==PanelAccent(CSM_PANEL_NAVY) &&
         StringFind(ObjectGetString(0,field,OBJPROP_TOOLTIP),"invalido")<0,
         covered+" refusal survives corrected "+key);
}
void CheckStatusResize()
{
   // Keep the same native control throughout. At the six-point floor a
   // resize can change the available height without changing point size.
   string title=ObjectGetString(0,PanelObjectName("title"),OBJPROP_FONT);
   string status=PanelObjectName("status");
   string standby="Journal: no envia | revisa emisor";
   double scales[]={179.0/442.0,179.0/471.0,0.44,0.48,0.52,0.60,1.0,179.0/471.0};
   journalShowRole=true;
   for(int i=0;i<ArraySize(scales);i++)
   {
      panelDrawScale=scales[i];
      csmPanelStatus="DEMO: selecciona Comprar o Vender";
      DrawPanelStatus(8,JournalRowY()-29,"Guardian: bloqueado");
      DrawPanelButton("journal",8,JournalRowY(),444,standby);
      int points=(int)ObjectGetInteger(0,status,OBJPROP_FONTSIZE);
      uint w=0,h=0;
      bool measured=TextSetFont("Trebuchet MS",-10*points) && TextGetSize("Guardian: bloqueado",w,h);
      bool themeFits=measured && MathMax(13,h)<=ControlPosition("status",OBJPROP_YSIZE);
      string expected=PanelTheme==PANEL_PANDORA && themeFits?"Trebuchet MS":"Arial";
      Check(StatusFits() && ObjectGetString(0,status,OBJPROP_FONT)==expected &&
            ObjectGetString(0,PanelObjectName("title"),OBJPROP_FONT)==title &&
            StringFind(PanelInputText("status"),"Guardian: bloqueado")==0 &&
            ObjectGetString(0,status,OBJPROP_TOOLTIP)=="Guardian: bloqueado | "+csmPanelStatus,
            StringFormat("resize font theme %d step %d expects %s",(int)PanelTheme,i,expected));
      Check(StatusFits("journal") && ObjectGetString(0,PanelObjectName("journal"),OBJPROP_FONT)==expected &&
            PanelInputText("journal")==standby && ControlPosition("journal",OBJPROP_YDISTANCE)>=
            ControlPosition("status",OBJPROP_YDISTANCE)+ControlPosition("status",OBJPROP_YSIZE),
            StringFormat("resize Journal theme %d step %d expects %s",(int)PanelTheme,i,expected));
   }
   journalShowRole=false;
}
long ControlBottom(const string key)
{
   return ControlPosition(key,OBJPROP_YDISTANCE)+ControlPosition(key,OBJPROP_YSIZE);
}
void CheckMessageLayout(const bool role,const int mask,const bool compact,const int width)
{
   fixtureHolding=mask!=0;fixtureWidth=width;fixtureHeight=179;
   panelMinimized=compact;journalShowRole=role;
   breakEvenShown=(mask&1)!=0;takeProfitShown=(mask&2)!=0;
   breakEvenPrice=100;takeProfitPrice=102;
   csmPanelStatus="License Required";
   RenderPanel();
   string previous=compact?"quickInfo":"close";
   int base=(int)MathRound(25*panelDrawScale);
   long top=ControlPosition("status",OBJPROP_YDISTANCE);
   bool ok=projectionFallbackMask==mask && StatusFits() && ControlBottom(previous)<=top &&
      ControlPosition(previous,OBJPROP_YSIZE)==base &&
      ControlPosition(previous,OBJPROP_YDISTANCE)==panelY+(int)MathRound((compact?90:380)*panelDrawScale) &&
      PanelControlVisible("journal")==role && StringFind(PanelInputText("status"),"Guardian: bloqueado")==0;
   if(!compact)
      ok=ok && ControlPosition("resize",OBJPROP_YSIZE)==base &&
         ControlPosition("resize",OBJPROP_YDISTANCE)==panelY+(int)MathRound(409*panelDrawScale) &&
         ControlPosition("resize",OBJPROP_XDISTANCE)>=ControlPosition("status",OBJPROP_XDISTANCE)+ControlPosition("status",OBJPROP_XSIZE);
   if(role)
      ok=ok && StatusFits("journal") && ControlPosition("journal",OBJPROP_YDISTANCE)>=ControlBottom("status") &&
         (compact || ControlPosition("journal",OBJPROP_YDISTANCE)>=ControlBottom("resize"));
   long bottom=ControlBottom(role?"journal":"status");
   for(int i=0;i<2;i++)
   {
      if(!(mask&(1<<i)))continue;
      string key=i?"tpinfo":"beinfo";
      int x=(int)ControlPosition(key,OBJPROP_XDISTANCE),y=(int)ControlPosition(key,OBJPROP_YDISTANCE);
      ok=ok && y>=bottom && ControlPosition(key,OBJPROP_YSIZE)==base &&
         PanelHit(key,x,y) && PanelHit(key,x,y+base-1) && !PanelHit(key,x,y-1) && !PanelHit(key,x,y+base);
      bottom=ControlBottom(key);
   }
   if(!compact && mask==0)
      ok=ok && top==(role?155:166) && (!role || ControlPosition("journal",OBJPROP_YDISTANCE)==166);
   Check(ok && bottom<=ControlBottom("bg") && ControlBottom("bg")<=fixtureHeight,
         StringFormat("message rows width %d compact %d role %d projections %d",width,compact,role,mask));
}
void CheckStatusWidth()
{
   ResetPanelOperationalState();
   string known=panelGuardianRoot;
   panelGuardianRoot="";fixtureWidth=572;fixtureHeight=179;
   chuLicenseStatus=CHU_LICENSE_VALID;csmPanelStatus="DEMO: selecciona Comprar o Vender";
   RenderPanel();
   string detail="Guardian: bloqueado | DEMO: selecciona Comprar o Vender";
   Check(StatusFits() && ControlPosition("status",OBJPROP_XSIZE)==168 &&
         StringFind(PanelInputText("status"),"Guardian: bloqueado")==0 &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==detail,
         "expanded status shows the complete Guardian block and keeps the activation hint");
   journalShowRole=true;RenderPanel();
   Check(StatusFits() && ControlPosition("status",OBJPROP_XSIZE)==158 &&
         PanelInputText("status")=="Guardian: bloqueado" &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==detail,
         "Journal row preserves the entire blocked warning");
   csmPanelStatus="License Required";RenderPanel();
   Check(StatusFits() && PanelInputText("status")=="Guardian: bloqueado | License Required",
         "narrow panel keeps the license when both warnings fit");
   string reservation="Guardian: reserva pendiente CSG-01234567890123456789012345";
   DrawPanelStatus(8,409,reservation);
   Check(StatusFits() && PanelInputText("status")=="Guardian: reserva pendiente" &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==reservation+" | License Required",
         "narrow panel keeps the reservation warning and full reference in its tooltip");
   MqlTradeResult response={};
   response.retcode=TRADE_RETCODE_TIMEOUT;response.comment="Synthetic broker detail";
   CheckNarrowAlert(BrokerFailureStatus("reemplazo",response,42),"sin confirmar","eliminada");
   CheckNarrowAlert(BrokerFailureStatus("cancelacion",response),"sin confirmar","cancelacion");
   CheckNarrowAlert(BrokerFailureStatus("compra a mercado",response),"sin confirmar","compra");
   response.retcode=TRADE_RETCODE_REJECT;
   CheckNarrowAlert(BrokerFailureStatus("reemplazo",response,42),"rechaz","eliminada");
   CheckNarrowAlert("ALERTA: pendiente eliminada; Guardian bloqueo reemplazo","bloque","eliminada");
   CheckNarrowAlert("ALERTA: #42 eliminada; licencia no valida; nueva NO creada","NO creada","eliminada");
   CheckNarrowAlert("ALERTA: cancelacion no reconciliada; nueva NO creada","NO creada","incierta");
   CheckNarrowAlert("ALERTA: reemplazo con SL/TP distintos o ausentes","SL/TP","reemplazo");
   CheckNarrowAlert("ALERTA: neto sin confirmar; revisa historial","sin confirmar","neto");
   CheckNarrowAlert("ALERTA: broker sin SL/TP; revisa posicion!","sin SL/TP","broker");
   string current="Guardian: v2147483647 vigente";
   CheckActionStatus(current,"Guardian: configuration","configuration","vigente");
   CheckActionStatus(current,"Guardian: stop","ultimo","stop");
   CheckActionStatus(current,"Guardian: expired","vigente","expired");
   CheckActionStatus(current,"Guardian: bloqueado","vigente","bloqueado");
   CheckActionStatus(current,"compra a mercado: aceptada; SL/TP no verificado","SL/TP","no verificado");
   CheckActionStatus(current,"compra a mercado: aceptada; SL/TP no verificado | SL 1234 pts ajust.","aceptada","no verificado");
   CheckActionStatus(current,"Pendiente aceptada: niveles no verificados; revisar","niveles","no verificados");
   CheckActionStatus(current,"Pendiente aceptada: niveles no verificados; revisar","aceptada","no verificados");
   CheckActionStatus(current,"Reemplazo aceptado: SL/TP no verificado","SL/TP","no verificado");
   CheckActionStatus(current,"Broker ajusto niveles | SL 1234 pts | confirma de nuevo","confirma de nuevo");
   CheckActionStatus(current,"Revisa la orden | confirma de nuevo","confirma de nuevo");
   CheckActionStatus(current,"BUY: rechazo previo 10019 Synthetic broker rejection text","rechazo previo","10019");
   csmPanelStatus="BUY: rechazo previo 10019 aviso: aceptada; SL/TP no verificado";
   DrawPanelStatus(8,409,current);
   Check(StatusFits() && PanelInputText("status")=="rechazo previo 10019" &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==current+" | "+csmPanelStatus,
         "a quoted broker comment cannot add acceptance to a rejection");
   CheckActionStatus(current,"Pendiente conservada: prevalidacion 10019 Synthetic broker detail","Pendiente conservada");
   CheckActionStatus(current,"Pendiente conservada: Synthetic broker rejection text","Pendiente conservada");
   CheckActionStatus(current,"TP BUY 1/5 | fr 2 | otros 2 | revisar","TP BUY 1/5","revisar");
   CheckActionStatus(current,"Neto 25.00 | objetivo pendiente | revisa monto y lote","objetivo pendiente","25.00");
   CheckActionStatus(current,"Neto 25.00 | cierres 3 | abiertas 2 | incidencias 1","incidencias 1","25.00");
   CheckActionStatus(reservation,"BUY: aceptada; SL/TP no verificado","reserva","no verificado");
   CheckActionStatus("Guardian: bloqueado","Pendiente aceptada: niveles no verificados; revisar","bloqueado","no verificados");
   CheckActionStatus("Guardian: bloqueado","Revisa la orden | confirma de nuevo","bloqueado","confirma de nuevo");
   CheckActionStatus(current,"DEMO: selecciona Comprar o Vender","vigente","v2147483647");
   CheckActionStatus(reservation,"TP BUY 1/5 | fr 2 | otros 2 | revisar","reserva","revisar");
   CheckActionStatus("Guardian: bloqueado","Neto 25.00 | objetivo pendiente | revisa monto y lote","bloqueado","objetivo pendiente");
   csmPanelStatus="DEMO: selecciona Comprar o Vender";
   panelMinimized=true;RenderPanel();
   Check(StatusFits() && PanelInputText("status")==detail,"compact status retains the complete hint when it fits");
   string alert="ALERTA: BUY sin confirmar; revisa broker (0) Sin red";
   csmPanelStatus=alert;
   DrawPanelStatus(8,409,reservation);
   Check(StatusFits() && PanelInputText("status")==alert &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==reservation+" | "+alert,
         "compact alert retains broker detail and the full pending tooltip");
   csmPanelStatus="DEMO: selecciona Comprar o Vender";
   panelMinimized=false;journalShowRole=false;fixtureHeight=560;RenderPanel();
   Check(StatusFits() && PanelInputText("status")==detail,"ordinary status retains the complete hint when it fits");
   DrawPanelStatus(8,409,reservation);
   Check(StatusFits() && PanelInputText("status")==reservation,
         "ordinary panel retains a complete reference when it fits");
   fixtureWidth=150;fixtureHeight=220;panelMinimized=false;journalShowRole=true;RenderPanel();
   CheckActionStatus(current,"Guardian: configuration","ultimo","configuration");
   CheckActionStatus(current,"Reemplazo parcial: SL/TP no verificado","parcial","no verificado");
   CheckActionStatus(current,"Reemplazo parcial: SL/TP verificado","parcial","verificado");
   CheckActionStatus(current,"Sell Limit parcial: SL/TP no verificado","parcial","no verificado");
   CheckActionStatus(current,"compra a mercado parcial: SL/TP no verificado","parcial","no verificado");
   CheckActionStatus(current,"SELL parcial: SL/TP no verificado | SL 1234 pts ajust.","parcial","no verificado");
   CheckActionStatus(current,"ALERTA: parcial con fallo SL/TP","ALERTA: parcial","fallo SL/TP");
   CheckActionStatus(reservation,"BUY parcial: SL/TP no verificado","reserva","parcial");
   CheckActionStatus(current,"Buy Stop parcial: SL/TP verificado","parcial","verificado");
   CheckRefusedEdit("BUY","amount","15");
   CheckRefusedEdit("SELL","points","25");
   CheckRefusedEdit("BUY","riskval","1");
   CheckRefusedEdit("SELL","ratio","2");
   fixtureHeight=560;panelMinimized=true;RenderPanel();
   response.retcode=TRADE_RETCODE_TIMEOUT;response.comment="rechazo de reemplazo (mensaje sin verificar)";
   csmPanelStatus=BrokerFailureStatus("reemplazo",response,42);
   DrawPanelStatus(8,409,reservation);
   string narrow=PanelInputText("status");
   string actual=ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP);
   string prefix=reservation+" | ALERTA: eliminada; reemplazo sin confirmar; revisa broker (#42) (10012)";
   Check(StringFind(actual,prefix)==0 &&
         ControlPosition("status",OBJPROP_YDISTANCE)+ControlPosition("status",OBJPROP_YSIZE)
         <=ControlPosition("journal",OBJPROP_YDISTANCE),"critical details precede long comments without row overlap");
   response.comment="rechazo de reemplazo";
   csmPanelStatus=BrokerFailureStatus("reemplazo",response,42);
   DrawPanelStatus(8,409,reservation);
   Check(StatusFits() && StringFind(narrow,"eliminada")>=0 && StringFind(narrow,"sin confirmar")>=0 &&
         StringFind(narrow,"rechazo")<0 && PanelInputText("status")==narrow &&
         ObjectGetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP)==reservation+" | "+csmPanelStatus,
         "broker comments cannot turn an uncertain replacement into a rejection");
   CheckNarrowAlert(BrokerFailureStatus("compra a mercado",response),"sin confirmar","compra");
   CheckNarrowAlert("ALERTA: cancelacion no reconciliada; nueva NO creada","NO creada","incierta");
   panelMinimized=false;journalShowRole=false;
   CheckStatusResize();
   for(int role=0;role<2;role++)
   {
      for(int mask=0;mask<=3;mask++)CheckMessageLayout(role==1,mask,false,511);
      CheckMessageLayout(role==1,0,true,511);
      CheckMessageLayout(role==1,0,true,150);
   }
   panelMinimized=false;journalShowRole=false;
   panelGuardianRoot=known;fixtureWidth=fixtureHeight=0;
}
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      StringLen(ChartGetString(0,CHART_EXPERT_NAME))>0 || JournalEnabled)
   {Print("SKIP panel status: use a free chart on a connected flat hedging demo");return;}
   panelObjectPrefix=StringFormat("CSM_QA_%I64u_",GetMicrosecondCount());
   fixtureDigits=_Digits;
   panelGuardianRoot=StringFormat("SJ007_T02_PanelGuard_%I64u_%I64u\\",GetTickCount64(),GetMicrosecondCount());
   // Keep the full-caption controls independent of the host chart's size.
   fixtureWidth=572;fixtureHeight=560;
   ResetPanelOperationalState();
   RenderPanel();
   for(int i=0;i<2;i++)
   {
      CheckDismissal(i==1,"cancel",false);
      CheckDismissal(i==1,"scope",false);
      CheckDismissal(i==1,"refresh",false);
      CheckDismissal(i==1,"cancel",true);
      CheckDismissal(i==1,"refresh",true);
      CheckOtherProjection(i==1);
   }
   CheckNumericFields();
   CheckUncommittedEdits();
   CheckZeroStopSize();
   CheckRestoredNumbers("5000","0.02","50",true);
   CheckRestoredNumbers("0","0.02","50",true);
   CheckRestoredNumbers("0.00000000000000001","0.02","50",false);
   CheckRestoredNumbers("5000","0.02x","50",false);
   CheckRestoredNumbers("5000","0.02","50x",false);
   CheckRestoredNumbers("5000","0.02","50",false,"2x");
   CheckRestoredNumbers("5000","0.02","50",false,"0.00000000000000001");
   CheckResponse("reemplazo",TRADE_RETCODE_TIMEOUT,0,0,false,42);
   CheckResponse("reemplazo",0,0,0,false,42);
   CheckResponse("reemplazo",TRADE_RETCODE_REJECT,0,0,true,42);
   CheckResponse("reemplazo",TRADE_RETCODE_REJECT,7,0,false,42);
   CheckResponse("reemplazo",TRADE_RETCODE_REJECT,0,7,false,42);
   CheckResponse("cancelacion",TRADE_RETCODE_CONNECTION,0,0,false);
   CheckResponse("cambio",TRADE_RETCODE_TIMEOUT,0,0,false);
   CheckResponse("BUY",TRADE_RETCODE_TIMEOUT,0,0,false);
   CheckResponse("BUY",TRADE_RETCODE_INVALID_STOPS,0,0,true);
   CheckLicenseTransition(false);
   CheckLicenseTransition(true);
   CheckNarrowTitle(CHU_LICENSE_ACCOUNT,"Account Mismatch");
   CheckNarrowTitle(CHU_LICENSE_MISSING,"License Required");
   fixtureWidth=fixtureHeight=0;
   ResetPanelOperationalState();
   CheckStartup(0);CheckStartup(1);CheckStartup(2);CheckStartup(0);
   Check(!layersChanged,"startup preserves history, description and trade level preferences");
   CheckLayout();
   CheckGroupCoverage(1);CheckGroupCoverage(-1);
   CheckProjectionDrag();
   CheckSecondary();
   CheckIsolatedGuardian();
   CheckQuickQuotes();
   CheckStatusWidth();
   ObjectsDeleteAll(0,panelObjectPrefix);
   Print("Panel status fixture failures: ",statusFailures);
}
