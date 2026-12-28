string PanelObjectName(string key){return panelObjectPrefix+key;}

// Cache properties written by the EA; native edit controls retain their input.
struct PanelObjectState
{
   string key,label;
   int x,y,w,h,font;
   bool visible;
   color bg,fg;
};
PanelObjectState panelObjects[];

// Native trade arrows are drawn in creation order, including their text.
// Refresh only our visible controls, in panel order, without recreating
// objects or changing chart history and trade level visibility.
int historyArrowCount=0;
void RefreshPanelLayer()
{
   if(chartLeftPressed && !chartLineDragging && panelGesture==0)return;
   int buys=ObjectsTotal(0,0,OBJ_ARROW_BUY),sells=ObjectsTotal(0,0,OBJ_ARROW_SELL);
   if(buys<0 || sells<0 || buys+sells==historyArrowCount)return;
   historyArrowCount=buys+sells;
   if(historyArrowCount==0)return;
   for(int i=0;i<ArraySize(panelObjects);i++)
   {
      if(!panelObjects[i].visible)continue;
      string name=PanelObjectName(panelObjects[i].key);
      if(!ObjectSetInteger(0,name,OBJPROP_TIMEFRAMES,OBJ_NO_PERIODS))continue;
      if(!ObjectSetInteger(0,name,OBJPROP_TIMEFRAMES,OBJ_ALL_PERIODS))
         panelObjects[i].visible=false; // restore on the next full redraw
   }
}

void ForgetPanelObject(const string key)
{
   for(int i=ArraySize(panelObjects)-1;i>=0;i--)
      if(panelObjects[i].key==key)
      {
         ObjectDelete(0,PanelObjectName(key));
         for(int j=i;j<ArraySize(panelObjects)-1;j++) panelObjects[j]=panelObjects[j+1];
         ArrayResize(panelObjects,ArraySize(panelObjects)-1);
         return;
      }
}
// At the six-point floor a resize can change row height without changing
// point size. Use the same face for measuring and drawing the status.
string PanelMessageFont(const int points,const int height)
{
   if(PanelTheme!=PANEL_PANDORA || height<13)return "Arial";
   static int measuredPoints=0;
   static uint lineHeight=0;
   if(measuredPoints!=points)
   {
      uint width=0,measured=0;
      if(!TextSetFont("Trebuchet MS",-10*points) || !TextGetSize("Ag",width,measured) || !measured)return "Arial";
      lineHeight=measured;
      measuredPoints=points;
   }
   return (int)lineHeight<=height?"Trebuchet MS":"Arial";
}
void DrawPanelObjectRaw(string key,ENUM_OBJECT type,int x,int y,int w,int h,string label,color bg,color fg,int font=10,bool visible=true)
{
   string n=PanelObjectName(key);
   int slot=-1;
   for(int i=0;i<ArraySize(panelObjects);i++)
      if(panelObjects[i].key==key){slot=i;break;}
   bool fresh=slot<0;
   if(fresh)
   {
      if(ObjectFind(0,n)<0 && !ObjectCreate(0,n,type,0,0,0)) return;
      slot=ArraySize(panelObjects);ArrayResize(panelObjects,slot+1);
      panelObjects[slot].key=key;
      ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,n,OBJPROP_ZORDER,type==OBJ_RECTANGLE_LABEL?10:100);
      ObjectSetInteger(0,n,OBJPROP_BACK,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   }
   if(type!=OBJ_RECTANGLE_LABEL && PanelTheme==PANEL_PANDORA)
   {
      bool message=key=="status" || key=="journal";
      if(fresh || (message && (panelObjects[slot].h!=h || panelObjects[slot].font!=font)))
         ObjectSetString(0,n,OBJPROP_FONT,message?PanelMessageFont(font,h):"Trebuchet MS");
   }
   if(type!=OBJ_RECTANGLE_LABEL && (fresh || panelObjects[slot].font!=font)) ObjectSetInteger(0,n,OBJPROP_FONTSIZE,font);
   if(fresh || panelObjects[slot].visible!=visible) ObjectSetInteger(0,n,OBJPROP_TIMEFRAMES,visible?OBJ_ALL_PERIODS:OBJ_NO_PERIODS);
   if(fresh || panelObjects[slot].x!=x) ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   if(fresh || panelObjects[slot].y!=y) ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   if(fresh || panelObjects[slot].w!=w) ObjectSetInteger(0,n,OBJPROP_XSIZE,w);
   if(fresh || panelObjects[slot].h!=h) ObjectSetInteger(0,n,OBJPROP_YSIZE,h);
   if(fresh || panelObjects[slot].fg!=fg) ObjectSetInteger(0,n,OBJPROP_COLOR,fg);
   if(fresh || panelObjects[slot].bg!=bg)
   {
      ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bg);
      ObjectSetInteger(0,n,OBJPROP_BORDER_COLOR,bg);
      if(key=="bg") ObjectSetInteger(0,n,OBJPROP_COLOR,PanelBorder());
   }
   if(fresh || (type!=OBJ_EDIT && panelObjects[slot].label!=label)) ObjectSetString(0,n,OBJPROP_TEXT,label);
   panelObjects[slot].x=x;panelObjects[slot].y=y;
   panelObjects[slot].w=w;panelObjects[slot].h=h;
   panelObjects[slot].bg=bg;panelObjects[slot].fg=fg;panelObjects[slot].label=label;
   panelObjects[slot].font=font;panelObjects[slot].visible=visible;
}
bool UpdatePanelCaption(const string key,const string caption)
{
   for(int i=0;i<ArraySize(panelObjects);i++)
   {
      if(panelObjects[i].key!=key || !panelObjects[i].visible) continue;
      if(panelObjects[i].label==caption) return false;
      ObjectSetString(0,PanelObjectName(key),OBJPROP_TEXT,caption);
      panelObjects[i].label=caption;
      return true;
   }
   return false;
}
bool PanelControlVisible(const string key)
{
   for(int i=0;i<ArraySize(panelObjects);i++) if(panelObjects[i].key==key) return panelObjects[i].visible;
   return false;
}
bool PanelHit(const string key,const int x,const int y)
{
   for(int i=0;i<ArraySize(panelObjects);i++)
      if(panelObjects[i].key==key && panelObjects[i].visible)
         return x>=panelObjects[i].x && x<panelObjects[i].x+panelObjects[i].w && y>=panelObjects[i].y && y<panelObjects[i].y+panelObjects[i].h;
   return false;
}
bool PointOnPanel(const int x,const int y)
{
   for(int i=0;i<ArraySize(panelObjects);i++)
      if(panelObjects[i].visible && x>=panelObjects[i].x && x<panelObjects[i].x+panelObjects[i].w &&
         y>=panelObjects[i].y && y<panelObjects[i].y+panelObjects[i].h) return true;
   return false;
}
bool CompactPanelControl(const string key)
{
   return key=="bg" || key=="title" || key=="minimize" || key=="quickBuy" ||
          key=="quickSell" || key=="quickInfo" || key=="status" || key=="journal";
}
int PanelButtonFont(const bool quick=false)
{
   return (int)MathMax(6,MathMin(quick?34:22,MathRound((quick?16:10)*panelDrawScale)));
}
void DrawPanelObject(string key,ENUM_OBJECT type,int x,int y,int w,int h,string label,color bg,color fg)
{
   bool visible=!panelMinimized || CompactPanelControl(key);
   bool quick=(key=="quickBuy" || key=="quickSell");
   int font=PanelButtonFont(quick);
   int top=(int)MathRound(y*panelDrawScale),height=(int)MathMax(1,MathRound(h*panelDrawScale));
   if(key=="status" || key=="journal")PanelMessageBounds(key,top,height);
   DrawPanelObjectRaw(key,type,panelX+(int)MathRound(x*panelDrawScale),panelY+top,
      (int)MathMax(1,MathRound(w*panelDrawScale)),height,
      label,key=="bg"?PanelBackground():PanelAccent(bg),PanelInk(bg,fg),font,visible);
}
void DrawPanelButton(string k,int x,int y,int w,string s,color c=CSM_PANEL_NAVY){DrawPanelObject(k,OBJ_BUTTON,x,y,w,25,s,c,c==highlightColor?clrBlack:textColor);}
double ParsePanelNumber(string s)
{
   StringReplace(s,",",".");
   return StringToDouble(s);
}
// StringToDouble alone maps malformed text to zero, which must never opt in
// to an unprotected entry. Accept only a finite, explicit decimal.
bool ParseNonnegativePanelDecimal(string text,double &value)
{
   StringTrimLeft(text);StringTrimRight(text);
   StringReplace(text,",",".");
   bool digit=false,point=false,nonzero=false;
   for(int i=0;i<StringLen(text);i++)
   {
      ushort c=StringGetCharacter(text,i);
      if(c>='0' && c<='9'){digit=true;if(c!='0') nonzero=true;}
      else if(c=='.' && !point) point=true;
      else return false;
   }
   if(!digit) return false;
   value=StringToDouble(text);
   // A saved or typed positive decimal must survive the state round trip.
   return MathIsValidNumber(value) && value>=0 && value!=EMPTY_VALUE &&
          (!nonzero || StringToDouble(DoubleToString(value,16))>0);
}
string TrimPanelDecimal(string text)
{
   while(StringLen(text)>0 && StringSubstr(text,StringLen(text)-1)=="0")
      text=StringSubstr(text,0,StringLen(text)-1);
   if(StringLen(text)>0 && StringSubstr(text,StringLen(text)-1)==".")
      text=StringSubstr(text,0,StringLen(text)-1);
   return text=="-0"?"0":text;
}
string PanelNumberText(const double value)
{
   if(!MathIsValidNumber(value)) return "--";
   if(value>0 && value<0.005) return "<0.01";
   return TrimPanelDecimal(DoubleToString(value,2));
}
// Editable values and order sizes must never display a different valid lot.
// Ignore only the floating-point noise from the 16-place state round trip.
// Raw values remain available to calculations when the caption is untouched.
string PanelDecimalText(const double value)
{
   if(!MathIsValidNumber(value)) return "--";
   string text=DoubleToString(value,2);
   double tolerance=4*DBL_EPSILON*MathAbs(value);
   for(int digits=3;digits<=16 && MathAbs(StringToDouble(text)-value)>tolerance;digits++)
      text=DoubleToString(value,digits);
   return TrimPanelDecimal(text);
}
string PanelInputRaw(const string key)
{
   if(key=="riskval") return savedRiskText;
   if(key=="points") return savedPointsText;
   if(key=="ratio") return savedRatioText;
   if(key=="amount") return savedAmountText;
   return "";
}
void RememberPanelInput(const string key,const string raw)
{
   if(key=="riskval") savedRiskText=raw;
   if(key=="points") savedPointsText=raw;
   if(key=="ratio") savedRatioText=raw;
   if(key=="amount") savedAmountText=raw;
}
void SetPanelPrecisionHint(const string key,const double value)
{
   string caption=PanelDecimalText(value);
   string hint=caption==PanelNumberText(value)?"\n":"Valor exacto: "+caption;
   ObjectSetString(0,PanelObjectName(key),OBJPROP_TOOLTIP,hint);
}
void DrawPanelInput(string k,int x,int y,int w,string s)
{
   bool fresh=true;
   for(int i=0;i<ArraySize(panelObjects);i++) if(panelObjects[i].key==k){fresh=false;break;}
   double value=ParsePanelNumber(s);
   DrawPanelObject(k,OBJ_EDIT,x,y,w,25,PanelDecimalText(value),CSM_PANEL_NAVY,textColor);
   if(fresh) SetPanelPrecisionHint(k,value);
}
string PanelInputText(string k){return ObjectGetString(0,PanelObjectName(k),OBJPROP_TEXT);}
bool ReadPanelDecimal(const string key,double &value)
{
   string caption=PanelInputText(key),raw=PanelInputRaw(key);
   double precise=0;
   if(raw!="" && ParseNonnegativePanelDecimal(raw,precise) && caption==PanelDecimalText(precise))
      value=precise;
   else if(!ParseNonnegativePanelDecimal(caption,value)) return false;
   if(key!="riskval" || riskMode!=2) return true;
   // ENDEDIT commits 16 fractional places before either sizing path runs.
   double saved=StringToDouble(DoubleToString(value,16));
   // Compare the caption to the original too. Two successive roundings can
   // each be within tolerance yet together turn an off-step lot into a valid one.
   return SameBrokerVolume(value,saved) &&
          SameBrokerVolume(value,StringToDouble(PanelDecimalText(saved)));
}
double PanelInputNumber(string k)
{
   // Only ENDEDIT validates the native edit buffer. A timer, action or
   // reinitialization may run while the user is still typing.
   return ParsePanelNumber(PanelInputRaw(k));
}
void SetPanelInputText(string k,string s,const bool rejected=false)
{
   double value=ParsePanelNumber(s);
   string caption=PanelDecimalText(value);
   RememberPanelInput(k,s);
   if(PanelInputText(k)!=caption) ObjectSetString(0,PanelObjectName(k),OBJPROP_TEXT,caption);
   // An action warning can own the status row. Keep the failed edit on the
   // field until its next commit, including a correction to the same value.
   ObjectSetInteger(0,PanelObjectName(k),OBJPROP_BORDER_COLOR,rejected?highlightColor:PanelAccent(CSM_PANEL_NAVY));
   if(rejected)ObjectSetString(0,PanelObjectName(k),OBJPROP_TOOLTIP,"Valor invalido: anterior conservado "+caption);
   else SetPanelPrecisionHint(k,value);
   // Only retire stale field feedback. A more recent broker or Guardian
   // warning must survive a correction or a sizing-mode switch.
   if(csmPanelStatus=="Valor invalido: anterior conservado" ||
      (k=="points" && (csmPanelStatus=="SL invalido: valor anterior conservado" ||
                        (value>0 && csmPanelStatus=="SIN SL | riesgo no limitado por SL"))))
      csmPanelStatus="Valores actualizados";
}

struct PriceLevelState
{
   string key;
   double price;
   color shade;
   bool draggable;
};
PriceLevelState priceLevels[];
int PriceLevelSlot(const string key)
{
   for(int i=0;i<ArraySize(priceLevels);i++) if(priceLevels[i].key==key) return i;
   return -1;
}
void ForgetPriceLevel(const string key)
{
   int slot=PriceLevelSlot(key);
   if(slot<0) return;
   ObjectDelete(0,PanelObjectName(key));
   for(int i=slot;i<ArraySize(priceLevels)-1;i++) priceLevels[i]=priceLevels[i+1];
   ArrayResize(priceLevels,ArraySize(priceLevels)-1);
}
void SetPriceLevel(const string key,const double price)
{
   int slot=PriceLevelSlot(key);
   if(slot<0) return;
   if(MathAbs(priceLevels[slot].price-price)<=_Point/10) return;
   priceLevels[slot].price=price;
   ObjectSetDouble(0,PanelObjectName(key),OBJPROP_PRICE,price);
}
void DrawPriceLevel(string key,double price,color shade,bool draggable)
{
   int slot=PriceLevelSlot(key);
   string object=PanelObjectName(key);
   if(slot<0)
   {
      if(ObjectFind(0,object)<0 && !ObjectCreate(0,object,OBJ_HLINE,0,0,price)) return;
      slot=ArraySize(priceLevels);ArrayResize(priceLevels,slot+1);
      priceLevels[slot].key=key;priceLevels[slot].price=price;
      priceLevels[slot].shade=shade;
      ObjectSetDouble(0,object,OBJPROP_PRICE,price);
      ObjectSetInteger(0,object,OBJPROP_COLOR,shade);
      ObjectSetInteger(0,object,OBJPROP_STYLE,STYLE_SOLID);
      ObjectSetInteger(0,object,OBJPROP_WIDTH,3);
      // Mouse hit priority alone does not keep new levels behind panel text.
      ObjectSetInteger(0,object,OBJPROP_BACK,true);
      // EA levels are handled exclusively by the mouse state machine.
      ObjectSetInteger(0,object,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,object,OBJPROP_SELECTED,false);
      ObjectSetInteger(0,object,OBJPROP_ZORDER,1);
      ObjectSetString(0,object,OBJPROP_TOOLTIP,key);
   }
   priceLevels[slot].draggable=draggable;
   if(priceLevels[slot].shade!=shade)
   {
      ObjectSetInteger(0,object,OBJPROP_COLOR,shade);
      priceLevels[slot].shade=shade;
   }
   if(!chartLineDragging || chartDragKey!=key) SetPriceLevel(key,price);
}
