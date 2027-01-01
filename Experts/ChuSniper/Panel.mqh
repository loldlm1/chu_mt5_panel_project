// Reserve the same row for every connector state, so a change of status
// cannot move a trade control under the pointer.
int JournalRowHeight(){return journalShowRole?29:0;}
int JournalRowY(){return (panelMinimized?123:413)+CSM_QUICK_EXTRA;}
struct ProjectionRect {int x,y,w,h;};
ProjectionRect beProjectionRect,tpProjectionRect;
int projectionFallbackMask=0;
int PanelHeightForFallback(const int mask)
{
   return (panelMinimized?126:417)+CSM_QUICK_EXTRA+JournalRowHeight()+
          ((mask&1)!=0?29:0)+((mask&2)!=0?29:0);
}
int PanelBaseHeight(){return PanelHeightForFallback(projectionFallbackMask);}
// Native six-point buttons need 11 pixels for Arial and 13 for Trebuchet MS.
// Keep the trading rows and drag target sizes fixed. Use the actual rounded
// gaps before moving a fallback caption into its own bottom padding.
struct MessageRows {int status,journal,height,end;};
void LayoutMessageRows(const double scale,const int mask,MessageRows &rows)
{
   int base=(int)MathMax(1,MathRound(25*scale));
   int count=journalShowRole?2:1;
   int fallbacks=((mask&1)!=0?1:0)+((mask&2)!=0?1:0);
   int previous=(int)MathRound((JournalRowY()-58)*scale)+base;
   int bottom=(int)MathRound(PanelHeightForFallback(mask)*scale);
   int available=bottom-previous-fallbacks*base;
   int boundary=mask?(int)MathRound((JournalRowY()+JournalRowHeight())*scale):bottom;
   rows.height=(int)MathMax(base,MathMin(11,available/count));
   int normal=(int)MathRound((JournalRowY()-29)*scale);
   rows.status=(int)MathMax(previous,MathMin(normal,boundary-count*rows.height));
   rows.journal=(int)MathMax(rows.status+rows.height,
      MathMin(MathRound(JournalRowY()*scale),boundary-rows.height));
   rows.end=(journalShowRole?rows.journal:rows.status)+rows.height;
}
void PanelMessageBounds(const string key,int &top,int &height)
{
   MessageRows rows;
   LayoutMessageRows(panelDrawScale,projectionFallbackMask,rows);
   top=key=="journal"?rows.journal:rows.status;
   height=rows.height;
}
string QuickQuoteCaption(const bool buy,const MqlTick &quote,const bool available)
{
   string side=buy?"BUY":"SELL";
   if(!available)return side+"  --";
   double price=buy?quote.ask:quote.bid;
   return side+"  "+(MathIsValidNumber(price)?DoubleToString(price,_Digits):"--");
}
// Quote-only update: no position/history queries or full layout on every tick.
void RefreshQuickQuotes()
{
   ulong now=GetTickCount64();
   if(chartLineDragging || panelGesture!=0 || now-lastQuickQuoteRefresh<100) return;
   lastQuickQuoteRefresh=now;
   MqlTick quote;
   bool available=SymbolInfoTick(_Symbol,quote) && quote.bid>0 && quote.ask>=quote.bid;
   bool sellChanged=UpdatePanelCaption("quickSell",QuickQuoteCaption(false,quote,available));
   bool buyChanged=UpdatePanelCaption("quickBuy",QuickQuoteCaption(true,quote,available));
   if(sellChanged || buyChanged) ChartRedraw();
}
// Prefer the v0.16 chart-side caption immediately above the price line.
// If space is constrained, the dedicated panel fallback keeps each drag handle accessible.
bool ProjectionRectsOverlap(const ProjectionRect &a,const ProjectionRect &b)
{
   return a.x<b.x+b.w && a.x+a.w>b.x && a.y<b.y+b.h && a.y+a.h>b.y;
}
void ProjectionFallback(const int row,const ProjectionRect &panel,const double scale,const int mask,ProjectionRect &r)
{
   int y=JournalRowY()+JournalRowHeight()+row*29;
   MessageRows messages;
   LayoutMessageRows(scale,mask,messages);
   r.x=panel.x+(int)MathRound(8*scale);
   r.w=(int)MathMax(1,MathRound(444*scale));
   r.h=(int)MathMax(1,MathRound(25*scale));
   r.y=panel.y+(int)MathMax(MathRound(y*scale),messages.end+row*r.h);
}
bool PlaceChartProjection(const double level,const int cw,const int ch,const ProjectionRect &panel,
                          const ProjectionRect &other,const bool avoidOther,ProjectionRect &r)
{
   int px=0,py=0;
   if(cw<=0 || ch<25 || !ChartTimePriceToXY(0,0,iTime(_Symbol,_Period,0),level,px,py) ||
      py<0 || py>=ch) return false;
   r.w=(int)MathMin(405,cw);r.h=25;
   int right=panel.x+panel.w+8,left=panel.x-r.w-8;
   int xs[3];xs[0]=right;xs[1]=left;xs[2]=(int)MathMax(0,MathMin(panel.x,cw-r.w));
   // Search above first, then a nearby lower slot; only accept a fully visible
   // rectangle that touches neither the panel nor the other caption.
   for(int step=0;step<5;step++)
   {
      int ys[2];ys[0]=py-27-step*29;ys[1]=py+4+step*29;
      for(int j=0;j<2;j++)
         for(int k=0;k<3;k++)
         {
            r.x=xs[k];r.y=ys[j];
            if(r.x<0 || r.y<0 || r.x+r.w>cw || r.y+r.h>ch) continue;
            if(ProjectionRectsOverlap(r,panel) || (avoidOther && ProjectionRectsOverlap(r,other))) continue;
            return true;
         }
   }
   return false;
}
// Try the smallest footer first. Each candidate has its final panel geometry,
// so external captions never overlap a subsequently expanded background.
// A TP-only fallback occupies row zero even when BE floats outside.
void ClampPanelGeometry()
{
   int cw=(int)ChartGetInteger(0,CHART_WIDTH_IN_PIXELS),ch=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS,0);
   panelScale=MathMax(0.65,MathMin(2.0,panelScale));
   // MT5 can report a much smaller viewport while this chart is inactive.
   int wantedX=panelGesture==1?panelX:preferredPanelX;
   int wantedY=panelGesture==1?panelY:preferredPanelY;
   int active=(breakEvenShown?1:0)|(takeProfitShown?2:0);
   for(int mask=0;mask<=3;mask++)
   {
      if((mask&active)!=mask) continue;
      int height=PanelHeightForFallback(mask);
      double scale=panelScale;
      if(cw>0 && ch>0)
         scale=MathMax(0.01,MathMin(scale,MathMin((double)cw/460,(double)ch/height)));
      ProjectionRect panel,be,tp;
      ZeroMemory(be);ZeroMemory(tp);
      panel.w=(int)MathRound(460*scale);panel.h=(int)MathRound(height*scale);
      panel.x=(int)MathMax(0,MathMin(wantedX,cw>0?MathMax(0,cw-panel.w):wantedX));
      panel.y=(int)MathMax(0,MathMin(wantedY,ch>0?MathMax(0,ch-panel.h):wantedY));
      bool beInside=(mask&1)!=0,tpInside=(mask&2)!=0;
      if(beInside) ProjectionFallback(0,panel,scale,mask,be);
      if(tpInside) ProjectionFallback(beInside?1:0,panel,scale,mask,tp);
      if(breakEvenShown && !beInside &&
         !PlaceChartProjection(breakEvenPrice,cw,ch,panel,tp,tpInside,be)) continue;
      if(takeProfitShown && !tpInside &&
         !PlaceChartProjection(takeProfitPrice,cw,ch,panel,be,breakEvenShown,tp)) continue;
      projectionFallbackMask=mask;
      panelDrawScale=scale;panelX=panel.x;panelY=panel.y;
      beProjectionRect=be;tpProjectionRect=tp;
      return;
   }
}
// Clicking and dragging a caption selects its own projection, even at equal prices.
ManagementPreview bePreview,tpPreview;
string ManagementApplyCaption(const ManagementPreview &v,const bool isTP)
{
   string tag=isTP?"TP":"BE";
   if(!v.active) return "Aplicar "+tag;
   if(v.total<0) return v.canApply?"Aplicar "+tag:tag+" no disp.";
   if(v.total>0 && v.exact==v.total) return tag+" aplicado";
   if(v.total>0 && v.exact+v.adapted==v.total) return tag+" adaptado";
   if(v.canApply)
   {
      int covered=v.exact+v.adapted;
      return covered>0?StringFormat("Aplicar %d/%d",covered,v.total):"Aplicar "+tag;
   }
   if(!v.known || v.total==0) return tag+" no disp.";
   if(isTP && (v.requested<=0 || (v.subset!=EMPTY_VALUE && v.subset<=0))) return tag+" no rentable";
   if(v.exact+v.adapted>0) return tag+" parcial";
   return tag+" bloqueado";
}
color ManagementApplyColor(const ManagementPreview &v,const bool isTP)
{
   if(v.active && v.total>0 && v.exact+v.adapted==v.total) return C'39,86,66';
   if(v.canApply) return isTP?infoColor:highlightColor;
   return CSM_PANEL_NAVY;
}
string ManagementPreviewDetail(const ManagementPreview &v)
{
   if(!v.active) return "Proyeccion desactivada";
   string detail=v.total<0?"Alcance sin verificar":StringFormat("Exactos %d | Adaptados %d | Validas %d/%d | Cambios %d | Freeze %d | Otros %d | Desconocidos %d",
                       v.exact,v.adapted,v.valid,v.total,v.changes,v.frozen,v.invalid,v.unknown);
   if(!v.permitted) detail+=" | Trading no permitido";
   else if(v.improvementsOnly && v.canApply) detail+=" | Solo mejoras de SL";
   else if(!v.known) detail+=" | Datos no disponibles";
   else if(v.requested!=EMPTY_VALUE && v.subset!=EMPTY_VALUE && (v.requested<0 || v.subset<=0)) detail+=" | Revisar rentabilidad";
   return detail;
}
void DrawManagementApply(const bool isTP,const int x,const int y,const ManagementPreview &v)
{
   string key=isTP?"applyTP":"apply";
   DrawPanelButton(key,x,y,106,ManagementApplyCaption(v,isTP),ManagementApplyColor(v,isTP));
   ObjectSetString(0,PanelObjectName(key),OBJPROP_TOOLTIP,ManagementPreviewDetail(v));
   ObjectSetInteger(0,PanelObjectName(key),OBJPROP_STATE,false);
}
void ReadManagementPreview(PositionRow &rows[],const int count,const bool isTP,ManagementPreview &v)
{
   BrokerRules b;MqlTick q={};
   bool rulesKnown=ReadBrokerRules(b);
   SymbolInfoTick(_Symbol,q);
   BuildManagementPreview(rows,count,isTP?takeProfitShown:breakEvenShown,isTP,
                          isTP?takeProfitSide:breakEvenSide,isTP?takeProfitPrice:breakEvenPrice,
                          q,b,rulesKnown,TradePermissionsAllowed(),v);
}
// Informational fields occupy the same right-hand columns as units/amount.
// "Validas" is the executable subset; "cubiertas" is actual exact/adapted
// coverage, including exact-but-frozen tickets that cannot fund a new plan.
void DrawTPMetrics(const int x,const int y,const ManagementPreview &v)
{
   int covered=v.exact+v.adapted;
   string coverage=v.total<0?"No disponible":"--",profit="--";
   if(v.active && v.total>0)
   {
      if(covered>0) coverage=StringFormat("%d/%d cubiertas",covered,v.total);
      else if(v.known) coverage=StringFormat("%d/%d validas",v.valid,v.total);
      else coverage="No disponible";
      if(v.subset!=EMPTY_VALUE && v.known)
         profit=StringFormat("%+.2f %s",v.subset,AccountInfoString(ACCOUNT_CURRENCY));
   }
   color coverageInk=covered>0 && covered==v.total?buyColor:(v.active && v.known && v.valid<v.total?highlightColor:textColor);
   color profitInk=v.known && v.subset!=EMPTY_VALUE?(v.subset>0?buyColor:v.subset<0?sellColor:textColor):textColor;
   // Raw foreground retains meaningful positive/negative colors in either theme.
   bool visible=!panelMinimized;
   int font=(int)MathMax(6,MathMin(22,MathRound(10*panelDrawScale)));
   int top=panelY+(int)MathRound(y*panelDrawScale),h=(int)MathMax(1,MathRound(25*panelDrawScale));
   DrawPanelObjectRaw("tpcoverage",OBJ_BUTTON,panelX+(int)MathRound((x+222)*panelDrawScale),top,
      (int)MathMax(1,MathRound(108*panelDrawScale)),h,coverage,PanelAccent(CSM_PANEL_NAVY),coverageInk,font,visible);
   DrawPanelObjectRaw("tpnet",OBJ_BUTTON,panelX+(int)MathRound((x+334)*panelDrawScale),top,
      (int)MathMax(1,MathRound(110*panelDrawScale)),h,profit,PanelAccent(CSM_PANEL_NAVY),profitInk,font,visible);
   string detail=ManagementPreviewDetail(v);
   ObjectSetString(0,PanelObjectName("tpcoverage"),OBJPROP_TOOLTIP,detail);
   ObjectSetString(0,PanelObjectName("tpnet"),OBJPROP_TOOLTIP,
      "P/L neto estimado del subconjunto valido a niveles efectivos (no garantizado) | "+detail);
   ObjectSetInteger(0,PanelObjectName("tpcoverage"),OBJPROP_STATE,false);
   ObjectSetInteger(0,PanelObjectName("tpnet"),OBJPROP_STATE,false);
}
void RefreshManagementApply(const bool isTP,PositionRow &rows[],const int count)
{
   // Existing expanded row coordinates; hidden by DrawPanelObject in compact mode.
   int y=(isTP?326:297)+CSM_QUICK_EXTRA;
   if(isTP)
   {
      ReadManagementPreview(rows,count,true,tpPreview);
      DrawManagementApply(true,120,y,tpPreview);
      DrawTPMetrics(8,y,tpPreview);
   }
   else {ReadManagementPreview(rows,count,false,bePreview);DrawManagementApply(false,120,y,bePreview);}
}
bool ManagementApplyEnabled(const bool isTP){return isTP?tpPreview.canApply:bePreview.canApply;}
void ApplyPreviewedBE()
{
   if(ManagementApplyEnabled(false))ApplyBreakEvenStops(bePreview.improvementsOnly);
}
string ScopeCaption(const PositionRow &rows[],const bool complete)
{
   if(!complete)return _Symbol+" "+(tradeSide>0?"Compras":"Ventas")+" | Alcance y flotante sin verificar";
   double floating=FloatingProfit(rows);
   string net=floating==EMPTY_VALUE?"sin verificar":StringFormat("%+.2f",floating);
   return StringFormat("%s %s | %d posiciones | Flotante %s",_Symbol,tradeSide>0?"Compras":"Ventas",ArraySize(rows),net);
}
void RenderManagementProjection(PositionRow &rows[],const bool isTP)
{
   int direction=isTP?takeProfitSide:breakEvenSide;
   double level=isTP?takeProfitPrice:breakEvenPrice;
   string tag=isTP?"TP":"BE",side=direction>0?"BUY":"SELL";
   double floating=FloatingProfit(rows);
   double at=ArraySize(rows)>0 && floating!=EMPTY_VALUE?ProfitAtPriceLevel(rows,level,direction):EMPTY_VALUE;
   double bal=AccountInfoDouble(ACCOUNT_BALANCE);
   string preview=at==EMPTY_VALUE?tag+" "+side+": estimacion no disponible":
      StringFormat("%s %s proy. %+.2f %s (%+.2f%%) | Retroceso %.2f",tag,side,at,
                   AccountInfoString(ACCOUNT_CURRENCY),bal>0?at*100/bal:0,MathMax(0,floating-at));
   ProjectionRect r;
   if(isTP) r=tpProjectionRect;else r=beProjectionRect;
   color ink=at==EMPTY_VALUE||MathAbs(at)<0.005?clrSilver:at>0?(isTP?infoColor:highlightColor):sellColor;
   string key=isTP?"tpinfo":"beinfo";
   DrawPanelObjectRaw(key,OBJ_BUTTON,r.x,r.y,r.w,r.h,preview,PanelAccent(CSM_PANEL_NAVY),ink,
      (int)MathMax(6,MathMin(10,MathRound(r.h*0.4))));
   ObjectSetInteger(0,PanelObjectName(key),OBJPROP_STATE,false);
}
// Refresh each visible side once. The floating row and both captions
// must agree when a fee disappears or becomes available during a drag.
void RefreshProjectionSide(const int direction)
{
   PositionRow rows[];
   int count=CollectManagedPositionsForSide(rows,direction,true);
   if(direction==tradeSide)DrawPanelButton("scopeinfo",8,268+CSM_QUICK_EXTRA,444,ScopeCaption(rows,count>=0));
   if(breakEvenShown && breakEvenSide==direction)
   {
      RenderManagementProjection(rows,false);
      RefreshManagementApply(false,rows,count);
   }
   if(takeProfitShown && takeProfitSide==direction)
   {
      RenderManagementProjection(rows,true);
      RefreshManagementApply(true,rows,count);
   }
}
void RefreshManagementProjectionDuringDrag(const bool force=false)
{
   if(!chartLineDragging) return;
   bool isTP=chartDragKey=="ManagedTP";
   if(isTP?!takeProfitShown:(chartDragKey!="BE" || !breakEvenShown)) return;
   ulong now=GetTickCount64(),last=isTP?lastTPProjectionRefresh:lastBEProjectionRefresh;
   if(!force && now-last<100) return;
   if(isTP) lastTPProjectionRefresh=now;else lastBEProjectionRefresh=now;
   // Keep the drag refresh bounded. A rare geometry change that moves or
   // rescales the panel requires rebuilding its existing controls once.
   int oldMask=projectionFallbackMask,oldX=panelX,oldY=panelY;
   double oldScale=panelDrawScale;
   ClampPanelGeometry();
   if(oldX!=panelX || oldY!=panelY || MathAbs(oldScale-panelDrawScale)>1e-10 ||
      (oldMask!=projectionFallbackMask && MathRound(25*panelDrawScale)<11))
   {
      RenderPanel();
      return;
   }
   if(oldMask!=projectionFallbackMask)
      DrawPanelObject("bg",OBJ_RECTANGLE_LABEL,0,0,460,PanelBaseHeight(),"",PanelBackground(),PanelBorder());
   InvalidatePositionFeeCache();
   RefreshProjectionSide(tradeSide);
   if((breakEvenShown && breakEvenSide!=tradeSide) || (takeProfitShown && takeProfitSide!=tradeSide))
      RefreshProjectionSide(-tradeSide);
   ChartRedraw();
}
// A missing response cannot prove that the broker rejected a request.
// Keep the same evidence threshold as the durable Guardian reservation.
string BrokerFailureHeadline(const string action,const bool rejected,const bool replaced)
{
   string prefix=replaced?"ALERTA: eliminada; ":"ALERTA: ";
   return prefix+(rejected?"rechazo de "+action:action+" sin confirmar; revisa broker");
}
string BrokerFailureStatus(const string action,const MqlTradeResult &result,const ulong replaced=0)
{
   string status=BrokerFailureHeadline(action,GuardianDefiniteReject(result),replaced>0);
   if(replaced>0)status+=StringFormat(" (#%I64u)",replaced);
   return status+StringFormat(" (%u)",result.retcode)+(StringLen(result.comment)>0?" "+result.comment:"");
}
bool PanelStatusFits(const string text,const int width)
{
   uint pixels=0,height=0;
   int points=PanelButtonFont(),top=0,rowHeight=0;
   PanelMessageBounds("status",top,rowHeight);
   string font=PanelMessageFont(points,rowHeight);
   return TextSetFont(font,-10*points) && TextGetSize(text,pixels,height) &&
          (int)pixels+6<=(int)MathRound(width*panelDrawScale);
}
string PanelAlertCaption(const string alert,const int width)
{
   if(PanelStatusFits(alert,width))return alert;
   // BrokerFailureStatus puts the ticket, code and broker comment last.
   // Keep the entire outcome when only those details need the tooltip.
   int suffix=StringFind(alert," (");
   string core=suffix<0?alert:StringSubstr(alert,0,suffix);
   if(suffix>=0 && PanelStatusFits(core,width))return core;
   if(core==BrokerFailureHeadline("reemplazo",false,true))
      return "ALERTA: eliminada; nueva sin confirmar";
   if(core==BrokerFailureHeadline("reemplazo",true,true))
      return "ALERTA: eliminada; nueva rechazada";
   // Match only the Manager's outcome, never the broker's comment.
   if(StringFind(core,"ALERTA: pendiente eliminada; Guardian bloqueo")==0)
      return "ALERTA: eliminada; nueva bloqueada";
   if(StringFind(core,"ALERTA: #")==0 && StringFind(core,"eliminada; licencia no valida")>0)
      return "ALERTA: eliminada; nueva NO creada";
   if(StringFind(core,"ALERTA: cancelacion no reconciliada")==0)
      return "ALERTA: baja incierta; nueva NO creada";
   if(StringFind(core,"ALERTA: reemplazo con SL/TP")==0)
      return "ALERTA: fallo SL/TP en reemplazo";
   int advice=StringFind(core,"; revisa ");
   string summary=advice<0?core:StringSubstr(core,0,advice);
   if(!PanelStatusFits(summary,width))StringReplace(summary," a mercado "," ");
   return summary;
}
// A BE result carries the first refusal immediately after the covered count.
// Only recognize Manager prefixes, never quoted text in a broker comment.
int PanelGuardianResult(const string action)
{
   if(StringFind(action,"Guardian: ")==0)return 0;
   if(StringFind(action,"BE BUY ")!=0 && StringFind(action,"BE SELL ")!=0)return -1;
   int split=StringFind(action," | ");
   return split>0 && StringFind(action," | Guardian: ")==split?split+3:-1;
}
// Shortest actionable part of a Manager result. Never interpret broker
// comments as evidence of a changed outcome.
string PanelActionSummary(const string action,const bool standalone)
{
   if(StringFind(action,"Pendiente conservada:")==0)return "Pendiente conservada";
   int rejection=StringFind(action,": rechazo previo ");
   if(rejection>=0)
   {
      int code=rejection+StringLen(": rechazo previo ");
      int end=StringFind(action," ",code);
      return "rechazo previo "+StringSubstr(action,code,end<0?-1:end-code);
   }
   int partial=StringFind(action," parcial: ");
   if(partial>0)
   {
      int adjustment=StringFind(action," | ",partial);
      return StringSubstr(action,partial+1,adjustment<0?-1:adjustment-partial-1);
   }
   if(StringFind(action,"SL/TP no verificado")>=0)
   {
      if(standalone && StringFind(action,": aceptada; SL/TP")>0)return "aceptada; SL/TP no verificado";
      if(standalone && StringFind(action,"Reemplazo aceptado:")==0)return "aceptado; SL/TP no verificado";
      return "SL/TP no verificado";
   }
   if(StringFind(action,"niveles no verificados")>=0)
      return standalone?"aceptada; niveles no verificados":"niveles no verificados";
   if(StringFind(action,"confirma de nuevo")>=0)return "confirma de nuevo";
   if(StringFind(action,"SIN SL")>=0)return "SIN SL";
   int split=StringFind(action," | ");
   if(split<0)return "";
   string first=StringSubstr(action,0,split);
   if(PanelGuardianResult(action)>0)
   {
      int counts=StringFind(action," | ",split+3);
      return counts<0?action:StringSubstr(action,0,counts);
   }
   if(StringFind(action," | revisar")>=0)return first+" | revisar";
   if(StringFind(action," | objetivo pendiente")>=0)return first+" | objetivo pendiente";
   int issues=StringFind(action," | incidencias ");
   if(issues>=0)return first+StringSubstr(action,issues);
   return "";
}
string PanelStatusCaption(const string guardian,const string action,const string detail,const int width)
{
   if(StringFind(action,"ALERTA:")==0)return PanelAlertCaption(action,width);
   bool version=StringFind(guardian,"Guardian: v")==0;
   if(version && PanelGuardianResult(action)==0)
   {
      string prior=" | ultimo: "+StringSubstr(action,StringLen("Guardian: "));
      if(PanelStatusFits(guardian+prior,width))return guardian+prior;
      if(PanelStatusFits("Guardian: vigente"+prior,width))return "Guardian: vigente"+prior;
      if(PanelStatusFits("Vigente"+prior,width))return "Vigente"+prior;
      return "ultimo: "+StringSubstr(action,StringLen("Guardian: "));
   }
   if(PanelStatusFits(detail,width))return detail;
   if(version || guardian=="")
   {
      if(action=="" || (version && action==AccountModeCaption()+": selecciona Comprar o Vender"))return guardian;
      if(version && PanelStatusFits(action,width))return action;
      string result=PanelActionSummary(action,true);
      if(PanelGuardianResult(action)>0 && !PanelStatusFits(result,width))
         StringReplace(result," | Guardian: "," | ");
      return result==""?action:result;
   }
   string summary=PanelActionSummary(action,false);
   string warning=guardian;
   int reference=StringFind(guardian," CSG-");
   if(reference>0 && (summary!="" || !PanelStatusFits(guardian,width)))
      warning=StringSubstr(guardian,0,reference);
   if(summary=="")return warning;
   if(PanelStatusFits(warning+" | "+summary,width))return warning+" | "+summary;
   string shortWarning=StringSubstr(warning,StringLen("Guardian: "));
   if(PanelStatusFits(shortWarning+" | "+summary,width))return shortWarning+" | "+summary;
   if(shortWarning=="reserva pendiente" && StringFind(summary,"parcial: ")==0)
   {
      string brief="reserva | "+summary;
      if(PanelStatusFits(brief,width))return brief;
      return "reserva | parcial: revisar";
   }
   return warning;
}
void DrawPanelStatus(const int x,const int y,const string guardianCaption)
{
   // MT5 can truncate button text before the end of a reservation reference.
   // Keep the new alert visible and both complete messages in the tooltip.
   string detail=csmPanelStatus;
   if(guardianCaption!="" && guardianCaption!=csmPanelStatus)detail=guardianCaption+" | "+csmPanelStatus;
   int width=panelMinimized?444:415;
   string visible=PanelStatusCaption(guardianCaption,csmPanelStatus,detail,width);
   DrawPanelButton("status",x,y,width,visible);
   ObjectSetString(0,PanelObjectName("status"),OBJPROP_TOOLTIP,detail);
}
string PendingProjectionStatus(const bool tp)
{
   return (tp?"TP "+TPSideCaption():"BE "+BESideCaption())+" proyectado: pendiente de aplicar";
}
// Scope changes and disappearing positions can dismiss a preview without a
// button click. Replace only its own pending hint, never a later alert.
void RefreshProjectionStatus()
{
   if(!breakEvenShown && csmPanelStatus==PendingProjectionStatus(false))
      csmPanelStatus="Proyeccion BE cancelada";
   else if(!takeProfitShown && csmPanelStatus==PendingProjectionStatus(true))
      csmPanelStatus="Proyeccion TP cancelada";
}
void DrawPanelTitle(const int x,const int y)
{
   string title="Chu Sniper | v0.21.0 | "+AccountModeCaption()+" | "+ChuLicenseCaption(chuLicenseStatus)+(SupportedTradingAccount()?"":" (solo vista)");
   // The six-point font floor stops shrinking before the chart does.
   if(panelDrawScale<0.55)StringReplace(title," | "," ");
   DrawPanelButton("title",x,y,407,title);
   ObjectSetString(0,PanelObjectName("title"),OBJPROP_TOOLTIP,title+(panelTimerSlow?" | Timer 1 s":""));
}
void RenderPanel()
{
   PositionRow rows[];
   if(breakEvenShown || takeProfitShown || panelDirty)InvalidatePositionFeeCache();
   int count=CollectManagedPositions(rows,true);
   PositionRow beRows[],tpRows[];
   int beCount=0,tpCount=0;
   if(breakEvenShown)
   {
      if(breakEvenSide==tradeSide){ArrayCopy(beRows,rows);beCount=count;}
      else beCount=CollectManagedPositionsForSide(beRows,breakEvenSide,true);
      if(beCount==0) breakEvenShown=false;
   }
   if(takeProfitShown)
   {
      if(breakEvenShown && takeProfitSide==breakEvenSide){ArrayCopy(tpRows,beRows);tpCount=beCount;}
      else if(takeProfitSide==tradeSide){ArrayCopy(tpRows,rows);tpCount=count;}
      else tpCount=CollectManagedPositionsForSide(tpRows,takeProfitSide,true);
      if(tpCount==0) takeProfitShown=false;
   }
   ClampPanelGeometry();
   int x=8,y=7;
   DrawPanelObject("bg",OBJ_RECTANGLE_LABEL,0,0,460,PanelBaseHeight(),"",PanelBackground(),PanelBorder());
   DrawPanelTitle(x,y);
   DrawPanelButton("minimize",x+412,y,32,panelMinimized?"+":"-");
   y+=29;
   MqlTick quickQuote;
   bool hasQuote=SymbolInfoTick(_Symbol,quickQuote) && quickQuote.bid>0 && quickQuote.ask>=quickQuote.bid;
   DrawPanelObject("quickSell",OBJ_BUTTON,x,y,219,CSM_QUICK_HEIGHT,QuickQuoteCaption(false,quickQuote,hasQuote),chuLicenseStatus==CHU_LICENSE_VALID?sellColor:CSM_PANEL_NAVY,textColor);
   DrawPanelObject("quickBuy",OBJ_BUTTON,x+225,y,219,CSM_QUICK_HEIGHT,QuickQuoteCaption(true,quickQuote,hasQuote),chuLicenseStatus==CHU_LICENSE_VALID?buyColor:CSM_PANEL_NAVY,textColor);
   y+=CSM_QUICK_HEIGHT+4;
   // Draw inputs before the quick summary, even if hidden in compact mode.
   DrawPanelInput("riskval",x+319,123+CSM_QUICK_EXTRA,125,savedRiskText);
   DrawPanelInput("points",x+110,152+CSM_QUICK_EXTRA,77,savedPointsText);
   DrawPanelInput("ratio",x+347,152+CSM_QUICK_EXTRA,97,savedRatioText);
   DrawPanelInput("amount",x+334,297+CSM_QUICK_EXTRA,110,savedAmountText);
   string riskCaption=riskMode==0?"% cuenta":riskMode==1?AccountInfoString(ACCOUNT_CURRENCY):"lotes";
   string quickInfo=stopDistancePoints==0?
      StringFormat("SIN SL | riesgo no limitado | lote %s %s",riskMode==2?"fijo":"min.",
                   PanelDecimalText(riskMode==2?PanelInputNumber("riskval"):SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN))):
      StringFormat("Rapido: %s %s | SL %s pts | R:B %s",PanelDecimalText(PanelInputNumber("riskval")),riskCaption,PanelDecimalText(stopDistancePoints),PanelDecimalText(rewardRiskRatio));
   DrawPanelButton("quickInfo",x,y,444,quickInfo,stopDistancePoints==0?highlightColor:CSM_PANEL_NAVY);
   y+=29;
   // Direction is retained when the draft is canceled. Active drafts use side ink.
   DrawPanelButton("buy",x,y,105,tradeSide>0?(orderPrepared?"X Comprar":"Comprar *"):"Comprar",
                   tradeSide>0?(orderPrepared?buyColor:highlightColor):CSM_PANEL_NAVY);
   DrawPanelButton("sell",x+110,y,105,tradeSide<0?(orderPrepared?"X Vender":"Vender *"):"Vender",
                   tradeSide<0?(orderPrepared?sellColor:highlightColor):CSM_PANEL_NAVY);
   DrawPanelButton("scope",x+220,y,110,groupMode?"Grupo":"Individual",highlightColor);
   DrawPanelButton("mode",x+335,y,109,pendingOrderMode?"Pendiente":"Mercado",highlightColor);
   y+=29;
   DrawPanelButton("percent",x,y,103,"% cuenta",riskMode==0?highlightColor:CSM_PANEL_NAVY);
   DrawPanelButton("money",x+107,y,102,"Dinero",riskMode==1?highlightColor:CSM_PANEL_NAVY);
   DrawPanelButton("lot",x+213,y,102,"Lote fijo",riskMode==2?highlightColor:CSM_PANEL_NAVY);
   // riskval is drawn above.
   y+=29;
   DrawPanelButton("stoplabel",x,y,105,"Stop (puntos)");
   // points is drawn above.
   DrawPanelButton("tpMode",x+192,y,149,riskRewardMode?"Take profit R:B":"Take profit Manual",highlightColor);
   // ratio is drawn above.
   y+=29;
   MqlTick q;
   ENUM_ORDER_TYPE type=SelectedOrderDirection();
   double lot=0,loss=0;
   bool valid=orderPrepared && SymbolInfoTick(_Symbol,q) && BuildOrderPlan(q,type,lot,loss);
   if(!orderPrepared)
   {
      ForgetPriceLevel("Entrada");
      ForgetPriceLevel("Stop loss");
      ForgetPriceLevel("Take profit");
   }
   if(orderPrepared)
   {
      if(pendingOrderMode) DrawPriceLevel("Entrada",csmPlannedEntry,buyColor,true);
      else ForgetPriceLevel("Entrada");
      if(plannedStopLoss>0) DrawPriceLevel("Stop loss",plannedStopLoss,sellColor,true);
      else ForgetPriceLevel("Stop loss");
      if(plannedTakeProfit>0) DrawPriceLevel("Take profit",plannedTakeProfit,infoColor,true);
      else ForgetPriceLevel("Take profit");
      // The input remains the requested distance; the preview shows the effective SL.
      // Rendering does not change the operator's settings.
   }
   string draftCaption=valid?(stopDistancePoints==0?
      StringFormat("SIN SL | lote %s | riesgo no limitado",PanelDecimalText(lot)):
      StringFormat("Lote %s | SL %s pts | Riesgo %.2f %s",PanelDecimalText(lot),PanelNumberText(MathAbs(csmPlannedEntry-plannedStopLoss)/_Point),loss,AccountInfoString(ACCOUNT_CURRENCY))):
      (orderPrepared?(stopDistancePoints==0?"SIN SL | lote/niveles invalidos":"Niveles/riesgo invalidos; revisa o confirma ajuste"):"Prepara la orden y ajusta los niveles");
   DrawPanelButton("preview",x,y,444,draftCaption,orderPrepared && stopDistancePoints==0?highlightColor:CSM_PANEL_NAVY);
   y+=29;
   DrawPanelButton("send",x,y,444,chuLicenseStatus==CHU_LICENSE_VALID?(orderPrepared?"Confirmar "+OrderTypeCaption(type):"Confirmar orden"):ChuLicenseCaption(chuLicenseStatus),valid && chuLicenseStatus==CHU_LICENSE_VALID?buyColor:CSM_PANEL_NAVY);
   y+=29;
   string trailCaption=trailingMode?StringFormat("Trailing 1R | sin SL %d | desconocido %d",trailingNoSL,trailingUnknown):"Trailing: Apagado";
   if(panelTimerSlow)trailCaption="Timer 1 s | "+trailCaption;
   DrawPanelButton("trail",x,y,444,trailCaption,trailingMode?highlightColor:CSM_PANEL_NAVY);
   y+=29;
   DrawPanelButton("scopeinfo",x,y,444,ScopeCaption(rows,count>=0));
   y+=29;
   ReadManagementPreview(beRows,beCount,false,bePreview);
   ReadManagementPreview(tpRows,tpCount,true,tpPreview);
   DrawPanelButton("be",x,y,108,breakEvenShown?"X BE "+BESideCaption():"Break-even",breakEvenShown?highlightColor:CSM_PANEL_NAVY);
   DrawManagementApply(false,x+112,y,bePreview);
   DrawPanelButton("units",x+222,y,108,percentTargetMode?"% flotante":"Dinero",highlightColor);
   // amount is drawn above.
   y+=29;
   DrawPanelButton("tp",x,y,108,takeProfitShown?"X TP "+TPSideCaption():"Take profit",takeProfitShown?infoColor:CSM_PANEL_NAVY);
   DrawManagementApply(true,x+112,y,tpPreview);
   DrawTPMetrics(x,y,tpPreview);
   y+=29;
   DrawPanelButton("realize",x,y,218,"Realizar ganancia",infoColor);
   DrawPanelButton("close",x+222,y,222,closeConfirmationDeadline>GetTickCount64()?"Confirmar cerrar todo":"Cerrar todo",sellColor);
   y+=29;
   RefreshProjectionStatus();
   DrawPanelStatus(x,y,GuardianStatusCaption());
   DrawPanelButton("resize",428,y,24,"//");
   if(journalShowRole)
   {
      string hint,role=JournalRoleCaption(hint);
      DrawPanelButton("journal",x,JournalRowY(),444,role);
      ObjectSetString(0,PanelObjectName("journal"),OBJPROP_TOOLTIP,hint);
   }
   else ForgetPanelObject("journal");
   if(breakEvenShown)
   {
      bool fresh=PriceLevelSlot("BE")<0;
      DrawPriceLevel("BE",breakEvenPrice,highlightColor,true);
      if(fresh) ObjectSetString(0,PanelObjectName("BE"),OBJPROP_TOOLTIP,"BE "+BESideCaption()+" proyectado; arrastra linea o resumen");
      RenderManagementProjection(beRows,false);
   }
   else {ForgetPriceLevel("BE");ForgetPanelObject("beinfo");}
   if(takeProfitShown)
   {
      bool fresh=PriceLevelSlot("ManagedTP")<0;
      DrawPriceLevel("ManagedTP",takeProfitPrice,infoColor,true);
      if(fresh)
      {
         ObjectSetString(0,PanelObjectName("ManagedTP"),OBJPROP_TOOLTIP,"TP "+TPSideCaption()+" proyectado; arrastra linea o resumen");
         ObjectSetInteger(0,PanelObjectName("ManagedTP"),OBJPROP_WIDTH,3);
         ObjectSetInteger(0,PanelObjectName("ManagedTP"),OBJPROP_STYLE,STYLE_SOLID);
      }
      RenderManagementProjection(tpRows,true);
   }
   else {ForgetPriceLevel("ManagedTP");ForgetPanelObject("tpinfo");}
   RenderBrokerPendingLines();
   RefreshPanelLayer();
   lastPanelRefresh=GetTickCount64();panelDirty=false;
   ChartRedraw();
}

// Editing a number is not an acknowledgement of an unresolved broker result.
// A zero stop still has its own persistent, highlighted risk banner.
void RenderAfterPanelEdit(const string previousStatus)
{
   if(StringFind(previousStatus,"ALERTA:")==0 || PanelGuardianResult(previousStatus)>=0 ||
      StringFind(previousStatus,"Cierre enviado;")==0 || StringFind(previousStatus,"no verificad")>=0 ||
      StringFind(previousStatus,"revisa broker")>=0)
      csmPanelStatus=previousStatus;
   RenderPanel();
}
