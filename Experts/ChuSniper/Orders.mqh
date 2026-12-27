ENUM_ORDER_TYPE PendingOrderType(const bool buy,const double entry,const MqlTick &quote)
{
   if(buy) return entry>quote.ask?ORDER_TYPE_BUY_STOP:ORDER_TYPE_BUY_LIMIT;
   return entry<quote.bid?ORDER_TYPE_SELL_STOP:ORDER_TYPE_SELL_LIMIT;
}

string OrderTypeCaption(ENUM_ORDER_TYPE t)
{
   switch(t)
   {
      case ORDER_TYPE_BUY_STOP:return "Buy Stop";
      case ORDER_TYPE_BUY_LIMIT:return "Buy Limit";
      case ORDER_TYPE_SELL_STOP:return "Sell Stop";
      case ORDER_TYPE_SELL_LIMIT:return "Sell Limit";
      default:return tradeSide>0?"compra a mercado":"venta a mercado";
   }
}
// Shared exact sizing from the effective stop. No group exposure ceiling.
bool CalculateOrderSize(const int direction,const bool pending,const MqlTick &q,
                        const double entry,const double stop,const double target,double &lot,double &loss,
                        const bool intentionalNoSL=false)
{
   BrokerRules b;
   if(!ReadBrokerRules(b) || !ValidBrokerQuote(q)) return false;
   ENUM_ORDER_TYPE side=direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
   ENUM_ORDER_TYPE type=pending?PendingOrderType(direction>0,entry,q):side;
   double opening=direction>0?q.ask:q.bid;
   double reference=pending?entry:(direction>0?q.bid:q.ask);
   if(!EntryTypeAllowed(type,b,!intentionalNoSL,target>0) || !OnBrokerGrid(entry,b) ||
      (intentionalNoSL?stop!=0:(!OnBrokerGrid(stop,b) || direction*(entry-stop)<=0 ||
       direction*(reference-stop)<b.stopGap-1e-9)) ||
      (intentionalNoSL && target==0?false:(!OnBrokerGrid(target,b) || direction*(target-entry)<=0 ||
       direction*(target-reference)<b.stopGap-1e-9)) ||
      (pending && PendingOutward(type)*(entry-opening)<b.stopGap-1e-9)) return false;
   if(intentionalNoSL)
   {
      // A percentage/cash budget cannot size an unprotected position.
      double desired=b.minVolume;
      if(riskMode==2 && !ParseNonnegativePanelDecimal(PanelInputRaw("riskval"),desired)) return false;
      double max=RemainingDirectionalVolume(direction,b);
      if(!MathIsValidNumber(desired) || desired<=0) return false;
      lot=NormalizeDouble(MathFloor(desired/b.stepVolume+1e-9)*b.stepVolume,8);
      loss=EMPTY_VALUE;
      return lot>=b.minVolume-1e-9 && lot<=max+1e-9 && SameBrokerVolume(lot,desired);
   }
   double one=0;
   if(!OrderCalcProfit(side,_Symbol,1,entry,stop,one) || !MathIsValidNumber(one) || one>=0) return false;
   double budget=PanelInputNumber("riskval");
   if(riskMode==0) budget*=AccountInfoDouble(ACCOUNT_BALANCE)/100;
   if(!MathIsValidNumber(budget) || budget<=0) return false;
   double max=RemainingDirectionalVolume(direction,b);
   double desired=riskMode==2?budget:MathMin(max,budget/-one);
   lot=NormalizeDouble(MathFloor(desired/b.stepVolume+1e-9)*b.stepVolume,8);
   loss=-one*lot;
   return lot>=b.minVolume-1e-9 && lot<=max+1e-9 && MathIsValidNumber(loss) &&
          (riskMode==2?SameBrokerVolume(lot,budget):loss<=budget+1e-8);
}
bool BuildOrderPlan(MqlTick &q, ENUM_ORDER_TYPE &type,double &lot,double &loss)
{
   type=SelectedOrderDirection();
   if(!pendingOrderMode) csmPlannedEntry=NormalizeTradePrice(tradeSide>0?q.ask:q.bid);
   if(pendingOrderMode) type=PendingOrderType(tradeSide>0,csmPlannedEntry,q);
   if(stopDistancePoints==0 && (riskRewardMode?plannedTakeProfit!=0:plannedTakeProfit<=0)) return false;
   return CalculateOrderSize(tradeSide,pendingOrderMode,q,csmPlannedEntry,plannedStopLoss,plannedTakeProfit,lot,loss,stopDistancePoints==0);
}
// Explicit preparation/edit/confirm only. Rendering never moves locked SL/TP.
bool AdaptManualPlanAtQuote(const bool rebuildRatio,const MqlTick &q,const BrokerRules &b,
                            ENUM_ORDER_TYPE &type,bool &adjusted)
{
   adjusted=false;
   if(!orderPrepared || !ValidBrokerQuote(q)) return false;
   type=pendingOrderMode?PendingOrderType(tradeSide>0,csmPlannedEntry,q):SelectedOrderDirection();
   double entry=csmPlannedEntry,sl=plannedStopLoss,tp=plannedTakeProfit;
   if(!ConstrainEntryPlan(tradeSide,type,q,b,riskRewardMode,rewardRiskRatio,rebuildRatio,entry,sl,tp,stopDistancePoints==0))
   {csmPanelStatus="No hay niveles validos del broker";return false;}
   adjusted=(pendingOrderMode && PriceChanged(entry,csmPlannedEntry,b)) ||
      PriceChanged(sl,plannedStopLoss,b) || PriceChanged(tp,plannedTakeProfit,b);
   csmPlannedEntry=entry;plannedStopLoss=sl;plannedTakeProfit=tp;
   if(adjusted) csmPanelStatus=sl==0?"Broker ajusto niveles | SIN SL":
      "Broker ajusto niveles | SL "+PanelNumberText(MathAbs(entry-sl)/_Point)+" pts";
   return true;
}
bool AdaptManualPlan(const bool rebuildRatio,bool &adjusted)
{
   adjusted=false;
   BrokerRules b;MqlTick q;ENUM_ORDER_TYPE type;
   if(!ReadBrokerRules(b) || !SymbolInfoTick(_Symbol,q) || !ValidBrokerQuote(q))
   {csmPanelStatus="Sin cotizacion o reglas del broker";return false;}
   return AdaptManualPlanAtQuote(rebuildRatio,q,b,type,adjusted);
}
bool BuildProtectedRequest(const ENUM_ORDER_TYPE type,const double entry,const double sl,
                           const double tp,const double lot,const string comment,MqlTradeRequest &request,const bool intentionalNoSL=false)
{
   BrokerRules b;
   if(!TradePermissionsAllowed() || !ReadBrokerRules(b) || !EntryTypeAllowed(type,b,!intentionalNoSL,tp>0) ||
      !OnBrokerGrid(entry,b) || (intentionalNoSL?sl!=0:!OnBrokerGrid(sl,b)) ||
      (!(intentionalNoSL && tp==0) && !OnBrokerGrid(tp,b)) || !MathIsValidNumber(lot) || lot<=0)
   {csmPanelStatus="Broker: permisos o niveles invalidos";return false;}
   ENUM_ORDER_TYPE_FILLING fill;
   if(!SelectEntryFilling(type,b,fill)){csmPanelStatus="Broker: filling no soportado";return false;}
   bool pending=PendingEntryType(type);
   request.action=pending?TRADE_ACTION_PENDING:TRADE_ACTION_DEAL;
   request.symbol=_Symbol;request.magic=Magic;request.type=type;request.volume=lot;
   request.price=entry;request.sl=sl;request.tp=tp;request.deviation=10;
   request.type_filling=fill;request.type_time=ORDER_TIME_GTC;
   // Persist explicit absence in the order's comment so pending edits cannot
   // mistake unexpected missing protection for an intentional zero.
   request.comment=intentionalNoSL?(tp==0?"Chu Sniper NS0":"Chu Sniper NS1"):comment;
   return true;
}
// Match the returned order or deal's position identifier; never guess from last ticket.
// 1: requested protection verified; -1: missing; -2: different; 0: unknown.
int ProtectionMatch(const double sl,const double tp,const MqlTradeRequest &request)
{
   if((request.sl>0 && sl<=0) || (request.tp>0 && tp<=0)) return -1;
   if(!MathIsValidNumber(sl) || !MathIsValidNumber(tp) || sl<0 || tp<0 ||
      (request.sl==0 && sl!=0) || (request.tp==0 && tp!=0)) return -2;
   BrokerRules b;
   if(!ReadBrokerRules(b)) return 0;
   if(PriceChanged(sl,request.sl,b) || PriceChanged(tp,request.tp,b)) return -2;
   return 1;
}
// A delayed position is unverified. A contradictory position also
// invalidates attribution, even if its reported SL and TP look right.
bool EntryPositionProtection(const MqlTradeRequest &request,const ulong deal,const ulong order,
                             const ulong identifier,const double entered,int &protection)
{
   protection=0;
   if(!HistoryDealSelect(deal))return true;
   if((ulong)HistoryDealGetInteger(deal,DEAL_ORDER)!=order ||
      (ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID)!=identifier ||
      !SameBrokerVolume(HistoryDealGetDouble(deal,DEAL_VOLUME),entered))return false;
   for(int i=0;i<PositionsTotal();i++)
   {
      if(!PositionGetTicket(i) || (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=identifier)continue;
      bool buy=JournalBuyOrder(request.type);
      if(PositionGetString(POSITION_SYMBOL)!=request.symbol || (ulong)PositionGetInteger(POSITION_MAGIC)!=request.magic ||
         PositionGetInteger(POSITION_TYPE)!=(buy?POSITION_TYPE_BUY:POSITION_TYPE_SELL) ||
         !BrokerPositionVolume(order,identifier,entered,PositionGetDouble(POSITION_VOLUME),buy))return false;
      protection=ProtectionMatch(PositionGetDouble(POSITION_SL),PositionGetDouble(POSITION_TP),request);
      break;
   }
   return true;
}
bool MatchingPendingEntry(const MqlTradeRequest &request)
{
   return OrderGetString(ORDER_SYMBOL)==request.symbol && (ulong)OrderGetInteger(ORDER_MAGIC)==request.magic &&
      OrderGetInteger(ORDER_TYPE)==request.type && SameBrokerVolume(OrderGetDouble(ORDER_VOLUME_INITIAL),request.volume);
}
// Validate identity before recording classic tickets. The same pending
// request can produce both a position and a remainder on either send path.
int VerifyEntryProtection(const MqlTradeRequest &request,const MqlTradeResult &result,
                          MqlTradeResult &observed,bool &partial,const ulong original=0)
{
   bool pending=PendingEntryType(request.type);
   partial=pending && result.retcode==TRADE_RETCODE_DONE_PARTIAL;
   ulong order=result.order;
   bool filled=result.deal>0 && HistoryDealSelect(result.deal);
   if(filled)
   {
      order=(ulong)HistoryDealGetInteger(result.deal,DEAL_ORDER);
      if(order==0 || (result.order>0 && result.order!=order) ||
         HistoryDealGetString(result.deal,DEAL_SYMBOL)!=request.symbol ||
         (ulong)HistoryDealGetInteger(result.deal,DEAL_MAGIC)!=request.magic ||
         HistoryDealGetInteger(result.deal,DEAL_ENTRY)!=DEAL_ENTRY_IN ||
         HistoryDealGetInteger(result.deal,DEAL_TYPE)!=(JournalBuyOrder(request.type)?DEAL_TYPE_BUY:DEAL_TYPE_SELL))return 0;
   }
   if(order==0 || order==original)return 0;
   double fillVolume=filled?HistoryDealGetDouble(result.deal,DEAL_VOLUME):0;
   if(filled && (!MathIsValidNumber(fillVolume) || fillVolume<=0 || fillVolume>request.volume))return 0;
   if(pending && filled && !SameBrokerVolume(fillVolume,request.volume))partial=true;
   ulong identifier=filled?(ulong)HistoryDealGetInteger(result.deal,DEAL_POSITION_ID):0;
   int remaining=0,position=0;
   bool active=pending && OrderSelect(order);
   bool consistent=true;
   if(active)
   {
      if(!MatchingPendingEntry(request))return 0;
      ulong linked=(ulong)OrderGetInteger(ORDER_POSITION_ID);
      long state=OrderGetInteger(ORDER_STATE);
      double volume=OrderGetDouble(ORDER_VOLUME_CURRENT);
      partial=partial || state==ORDER_STATE_PARTIAL || result.deal>0 || volume<request.volume;
      if(filled && !BrokerPositionLink(linked,identifier))return 0;
      remaining=ProtectionMatch(OrderGetDouble(ORDER_SL),OrderGetDouble(ORDER_TP),request);
      consistent=volume>0 &&
         (partial?state==ORDER_STATE_PARTIAL && volume<request.volume && filled &&
             SameBrokerVolume(volume+fillVolume,request.volume):
             state==ORDER_STATE_PLACED && SameBrokerVolume(volume,request.volume));
      if(filled)
      {
         if(!EntryPositionProtection(request,result.deal,order,identifier,fillVolume,position))return 0;
         // A second fill, removal or edit may race the position read.
         if(!OrderSelect(order))consistent=false;
         else
         {
            if(!MatchingPendingEntry(request) || (ulong)OrderGetInteger(ORDER_POSITION_ID)!=linked)return 0;
            if(OrderGetInteger(ORDER_STATE)!=state || !SameBrokerVolume(OrderGetDouble(ORDER_VOLUME_CURRENT),volume))
               consistent=false;
            int latest=ProtectionMatch(OrderGetDouble(ORDER_SL),OrderGetDouble(ORDER_TP),request);
            if(latest!=1)remaining=latest;
         }
      }
   }
   else
   {
      // A late deal may still be attributed via its matching filled order
      // history. A bare response ID is not a verified classic mapping.
      if(HistoryOrderSelect(order))
      {
         if(HistoryOrderGetString(order,ORDER_SYMBOL)!=request.symbol ||
            (ulong)HistoryOrderGetInteger(order,ORDER_MAGIC)!=request.magic || HistoryOrderGetInteger(order,ORDER_TYPE)!=request.type ||
            !SameBrokerVolume(HistoryOrderGetDouble(order,ORDER_VOLUME_INITIAL),request.volume))return 0;
         if(!filled)
         {
            if(HistoryOrderGetInteger(order,ORDER_STATE)==ORDER_STATE_FILLED)observed.order=order;
            return 0;
         }
         if(!BrokerPositionLink((ulong)HistoryOrderGetInteger(order,ORDER_POSITION_ID),identifier) ||
            HistoryOrderGetInteger(order,ORDER_STATE)==ORDER_STATE_REJECTED)return 0;
      }
      if(!filled || identifier==0 || !EntryPositionProtection(request,result.deal,order,identifier,fillVolume,position))return 0;
   }
   observed.order=order;
   if(filled)observed.deal=result.deal;
   if(remaining<0)return remaining;
   if(position<0)return position;
   if(!consistent)return 0;
   if(partial)return remaining==1 && position==1?1:0;
   return active?remaining:position;
}
string PartialPendingStatus(const string caption,const int protection,const bool noStop)
{
   if(protection<0)return "ALERTA: parcial con fallo SL/TP";
   return caption+" parcial: "+(protection==0?"SL/TP no verificado":noStop?"SIN SL":"SL/TP verificado");
}
bool SendProtectedEntry(MqlTradeRequest &request,const string caption,const double loss,const bool adjusted)
{
   MqlTradeCheckResult check={};MqlTradeResult result={};
   if(!TradePermissionsAllowed()){csmPanelStatus="Trading no permitido";return false;}
   if(!OrderCheck(request,check) || check.retcode!=0)
   {csmPanelStatus=StringFormat("%s: rechazo previo %u %s",caption,check.retcode,check.comment);return false;}
   if(!ChuRequireEntryLicense()) return false;
   GuardianAttempt guard;
   if(!GuardianBegin(request,guard)) return false;
   GuardianTagRequest(request,guard);
   if(!GuardianReadyToSend(request,guard)) return false;
   bool sent=OrderSend(request,result);
   GuardianFinish(guard,sent,result);
   bool accepted=sent && (result.retcode==TRADE_RETCODE_DONE || result.retcode==TRADE_RETCODE_DONE_PARTIAL ||
                          result.retcode==TRADE_RETCODE_PLACED);
   if(!accepted)
   {
      csmPanelStatus=BrokerFailureStatus(caption,result);
      Print("CSM: ",csmPanelStatus);return false;
   }
   MqlTradeResult observed={};bool partial=false;
   int protection=VerifyEntryProtection(request,result,observed,partial);
   if(partial)csmPanelStatus=PartialPendingStatus(caption,protection,request.sl==0);
   else if(protection==-1) csmPanelStatus="ALERTA: broker sin SL/TP; revisa posicion!";
   else if(protection==-2) csmPanelStatus="ALERTA: SL/TP difieren; revisa broker";
   else if(protection==0) csmPanelStatus=caption+": aceptada; SL/TP no verificado";
   else if(request.sl==0)
      csmPanelStatus=caption+": SIN SL | riesgo no limitado";
   else csmPanelStatus=caption+(result.retcode==TRADE_RETCODE_PLACED?": pendiente protegida":
                                  result.retcode==TRADE_RETCODE_DONE_PARTIAL?": parcial protegida":": protegida")+
       " | Riesgo est. "+PanelNumberText(loss);
   if(adjusted && protection>=0 && request.sl>0) csmPanelStatus+=" | SL "+PanelNumberText(MathAbs(request.price-request.sl)/_Point)+" pts ajust.";
   PrintFormat("CSM: %s order=%I64u deal=%I64u retcode=%u SL=%s TP=%s",
               csmPanelStatus,result.order,result.deal,result.retcode,DoubleToString(request.sl,_Digits),DoubleToString(request.tp,_Digits));
   if(!guard.protectedMode) JournalAcceptedEntry(request,observed);
   return true;
}
// One market request per deliberate click; draft and management side stay intact.
void SubmitQuickMarket(const int direction)
{
   if(!ChuRequireEntryLicense()) return;
   string side=direction>0?"BUY":"SELL";
   if(!TradePermissionsAllowed()){csmPanelStatus=side+": trading no permitido";return;}
   BrokerRules b;MqlTick q;
   if(!ReadBrokerRules(b) || !SymbolInfoTick(_Symbol,q) || !ValidBrokerQuote(q) ||
      !MathIsValidNumber(stopDistancePoints) || stopDistancePoints<0 || rewardRiskRatio<=0)
   {csmPanelStatus=side+": cotizacion o SL/R:B invalido";return;}
   ENUM_ORDER_TYPE type=direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
   double entry=NormalizeTradePrice(direction>0?q.ask:q.bid);
   bool noSL=stopDistancePoints==0;
   double sl=noSL?0:entry-direction*stopDistancePoints*_Point;
   double tp=noSL?0:entry+direction*stopDistancePoints*_Point*rewardRiskRatio;
   double originalSL=sl,originalTP=tp;
   if(!ConstrainEntryPlan(direction,type,q,b,true,rewardRiskRatio,true,entry,sl,tp,noSL))
   {csmPanelStatus=side+": no hay niveles validos";return;}
   double lot=0,loss=0;
   if(!CalculateOrderSize(direction,false,q,entry,sl,tp,lot,loss,noSL))
   {csmPanelStatus=side+": riesgo/lote o limites invalidos";return;}
   MqlTradeRequest request={};
   if(!BuildProtectedRequest(type,entry,sl,tp,lot,"Chu Sniper Quick",request,noSL)) return;
   SendProtectedEntry(request,side,loss,PriceChanged(sl,originalSL,b)||PriceChanged(tp,originalTP,b));
}
bool TradeResultCompleted()
{
   uint code=trade.ResultRetcode();
   return code==TRADE_RETCODE_DONE || code==TRADE_RETCODE_DONE_PARTIAL || code==TRADE_RETCODE_NO_CHANGES;
}
// Cancel only an unsubmitted draft; never touch broker orders or management projections.
void CancelOrderDraft()
{
   orderPrepared=false;fixedStopMode=false;
   csmPlannedEntry=0;plannedStopLoss=0;plannedTakeProfit=0;
   ForgetPriceLevel("Entrada");ForgetPriceLevel("Stop loss");ForgetPriceLevel("Take profit");
   csmPanelStatus="Proyeccion cancelada";
}
double InitialPendingOffset(const BrokerRules &b)
{
   return stopDistancePoints>0?stopDistancePoints*_Point:b.stopGap+b.tick;
}
double InitialManualTarget(const int direction,const double entry,const MqlTick &q,const BrokerRules &b,const bool pending)
{
   double ref=pending?entry:(direction>0?q.bid:q.ask);
   double target=direction>0?MathMax(entry+b.tick,ref+b.stopGap+b.tick):
                             MathMin(entry-b.tick,ref-b.stopGap-b.tick);
   return BrokerGrid(target,b,direction);
}
void SeedManualTargetIfAbsent()
{
   if(!orderPrepared || riskRewardMode || plannedTakeProfit>0) return;
   MqlTick q;BrokerRules b;
   if(SymbolInfoTick(_Symbol,q) && ValidBrokerQuote(q) && ReadBrokerRules(b))
      plannedTakeProfit=InitialManualTarget(tradeSide,csmPlannedEntry,q,b,pendingOrderMode);
}
void PrepareOrder(int dir)
{
   MqlTick q;BrokerRules b;
   if(!SymbolInfoTick(_Symbol,q) || !ValidBrokerQuote(q) || !ReadBrokerRules(b))
   {csmPanelStatus="Sin cotizacion o reglas";return;}
   if(tradeSide!=dir){breakEvenShown=false;ForgetPriceLevel("BE");}
   tradeSide=dir;
   double quote=dir>0?q.ask:q.bid;
   csmPlannedEntry=NormalizeTradePrice(quote+(pendingOrderMode?dir*InitialPendingOffset(b):0));
   bool noSL=stopDistancePoints==0;
   plannedStopLoss=noSL?0:csmPlannedEntry-dir*stopDistancePoints*_Point;
   plannedTakeProfit=noSL?(riskRewardMode?0:InitialManualTarget(dir,csmPlannedEntry,q,b,pendingOrderMode)):
                          csmPlannedEntry+dir*stopDistancePoints*_Point*rewardRiskRatio;
   orderPrepared=true;csmPanelStatus="Ajusta las lineas y confirma la orden";
   bool adjusted=false;
   if(!AdaptManualPlan(riskRewardMode,adjusted)) orderPrepared=false;
}
void SubmitOrder()
{
   if(!ChuRequireEntryLicense()) return;
   if(!TradePermissionsAllowed()){csmPanelStatus="Trading no permitido";return;}
   if(!orderPrepared){csmPanelStatus="Prepara una orden";return;}
   bool adjusted=false;BrokerRules b;MqlTick q;ENUM_ORDER_TYPE type;
   if(!ReadBrokerRules(b) || !SymbolInfoTick(_Symbol,q) || !ValidBrokerQuote(q))
   {csmPanelStatus="Sin cotizacion o reglas del broker";return;}
   if(!AdaptManualPlanAtQuote(false,q,b,type,adjusted)) return;
   if(adjusted){csmPanelStatus+=" | confirma de nuevo";return;}
   // The quote or the license may have changed since the last full repaint.
   if(PanelInputText("send")!="Confirmar "+OrderTypeCaption(type))
   {csmPanelStatus="Revisa la orden | confirma de nuevo";return;}
   double lot=0,loss=0;
   if(!CalculateOrderSize(tradeSide,pendingOrderMode,q,csmPlannedEntry,plannedStopLoss,plannedTakeProfit,lot,loss,stopDistancePoints==0))
   {csmPanelStatus="Orden invalida: revisa niveles, riesgo y lote";return;}
   PositionRow rows[];
   if(CollectManagedPositions(rows)>0 && !groupMode){csmPanelStatus="Activa Grupo para agregar entradas";return;}
   MqlTradeRequest request={};
   if(!BuildProtectedRequest(type,csmPlannedEntry,plannedStopLoss,plannedTakeProfit,lot,"Chu Sniper Manager",request,stopDistancePoints==0)) return;
   if(SendProtectedEntry(request,OrderTypeCaption(type),loss,false))
   {
      orderPrepared=false;
      ForgetPriceLevel("Entrada");ForgetPriceLevel("Stop loss");ForgetPriceLevel("Take profit");
   }
}
bool IsManagedPendingOrder(const ulong ticket)
{
   if(!OrderSelect(ticket)) return false;
   if(OrderGetString(ORDER_SYMBOL)!=_Symbol) return false;
   if(OrderGetInteger(ORDER_MAGIC)!=(long)Magic) return false;
   ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   return type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_LIMIT ||
          type==ORDER_TYPE_SELL_STOP || type==ORDER_TYPE_SELL_LIMIT;
}

void RenderBrokerPendingLines()
{
   // Display the broker's current entry price, not a local simulated order.
   for(int i=0;i<OrdersTotal();i++)
   {
      ulong ticket=OrderGetTicket(i);
      if(!ticket || !IsManagedPendingOrder(ticket)) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      string key=StringFormat("Pending_%I64u",ticket);
      bool buy=(type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_LIMIT);
      bool fresh=PriceLevelSlot(key)<0;
      DrawPriceLevel(key,OrderGetDouble(ORDER_PRICE_OPEN),buy?buyColor:sellColor,true);
      if(fresh) ObjectSetString(0,PanelObjectName(key),OBJPROP_TOOLTIP,
                      StringFormat("#%I64u | %s | arrastra la entrada",ticket,OrderTypeCaption(type)));
   }
   for(int i=ArraySize(priceLevels)-1;i>=0;i--)
   {
      string key=priceLevels[i].key;
      if(StringFind(key,"Pending_")!=0) continue;
      if(chartLineDragging && chartDragKey==key) continue;
      ulong ticket=(ulong)StringToInteger(StringSubstr(key,StringLen("Pending_")));
      if(ticket==0 || !IsManagedPendingOrder(ticket)) ForgetPriceLevel(key);
   }
}

bool PendingLevelValid(const ENUM_ORDER_TYPE type,const double entry,const double sl,const double tp,
                       const MqlTick &quote,const BrokerRules &b,string &reason)
{
   bool buy=BuyOrderType(type);
   double market=buy?quote.ask:quote.bid;
   int dir=buy?1:-1;
   if(!ValidBrokerQuote(quote) || !PendingEntryType(type) || !EntryTypeAllowed(type,b,sl>0,tp>0) ||
      !OnBrokerGrid(entry,b) || PendingOutward(type)*(entry-market)<b.stopGap-1e-9)
   {reason="Entrada/tipo no valido por stops level";return false;}
   if(!MathIsValidNumber(sl) || !MathIsValidNumber(tp) || sl<0 || tp<0 ||
      (sl>0 && (!OnBrokerGrid(sl,b) || dir*(entry-sl)<b.stopGap-1e-9)) ||
      (tp>0 && (!OnBrokerGrid(tp,b) || dir*(tp-entry)<b.stopGap-1e-9)))
   {reason="SL/TP incompatible con nueva entrada";return false;}
   return true;
}
bool PendingFrozen(const double entry,const double market,const BrokerRules &b)
{
   return b.freezeGap>0 && MathAbs(entry-market)<=b.freezeGap+1e-9;
}

void AdjustBrokerPendingOrder(const string key,const double wantedPrice,const double expectedEntry,const double expectedSL,const double expectedTP)
{
   if(!ChuRequireEntryLicense()) return;
   if(!TradePermissionsAllowed())
   {
      csmPanelStatus="Pendientes: trading no permitido";
      return;
   }
   ulong ticket=(ulong)StringToInteger(StringSubstr(key,StringLen("Pending_")));
   if(ticket==0 || !IsManagedPendingOrder(ticket))
   {
      csmPanelStatus="Pendiente ya no disponible o fuera del alcance";
      return;
   }
   ENUM_ORDER_TYPE oldType=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   bool buy=(oldType==ORDER_TYPE_BUY_STOP || oldType==ORDER_TYPE_BUY_LIMIT);
   double oldPrice=OrderGetDouble(ORDER_PRICE_OPEN);
   double volume=OrderGetDouble(ORDER_VOLUME_CURRENT);
   double oldStop=OrderGetDouble(ORDER_SL),oldTarget=OrderGetDouble(ORDER_TP);
   if(MathAbs(oldPrice-expectedEntry)>_Point/2 || MathAbs(oldStop-expectedSL)>_Point/2 ||
      MathAbs(oldTarget-expectedTP)>_Point/2)
   {
      csmPanelStatus="Pendiente cambio en broker; vuelve a arrastrar";
      return;
   }
   ENUM_ORDER_TYPE_TIME timeType=(ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME);
   datetime expiration=(datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
   string comment=OrderGetString(ORDER_COMMENT);
   MqlTick quote;BrokerRules b;
   if(!ReadBrokerRules(b) || !SymbolInfoTick(_Symbol,quote) || !ValidBrokerQuote(quote))
   {csmPanelStatus="Sin cotizacion/reglas para editar pendiente";return;}
   double price=NormalizeTradePrice(wantedPrice);
   double delta=price-oldPrice;
   double stop=oldStop>0?NormalizeTradePrice(oldStop+delta):0;
   double target=oldTarget>0?NormalizeTradePrice(oldTarget+delta):0;
   // Only explicit absence (our original no-SL comment) can be carried
   // forward. If a broker strips the marker, fail closed on a missing level.
   bool explicitNoSL=comment=="Chu Sniper NS0" || comment=="Chu Sniper NS1";
   bool explicitNoTP=comment=="Chu Sniper NS0";
   if((oldStop==0 && !explicitNoSL) || (oldTarget==0 && !explicitNoTP) ||
      (oldStop>0 && stop<=0) || (oldTarget>0 && target<=0) || oldStop<0 || oldTarget<0)
   {csmPanelStatus="Pendiente conservada: falta SL/TP no autorizado";return;}
   ENUM_ORDER_TYPE newType=PendingOrderType(buy,price,quote);
   string reason="";
   if(!PendingLevelValid(newType,price,stop,target,quote,b,reason))
   {
      csmPanelStatus="Pendiente sin cambios: "+reason;
      return;
   }
   if(PendingFrozen(oldPrice,buy?quote.ask:quote.bid,b) ||
      PendingFrozen(price,buy?quote.ask:quote.bid,b))
   {
      csmPanelStatus="Pendiente bloqueada por freeze level del broker";
      return;
   }
   if(MathAbs(oldPrice-price)<SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE)/2)
   {
      csmPanelStatus="Pendiente sin cambios";
      return;
   }
   if(newType==oldType)
   {
      MqlTradeRequest modify={};MqlTradeCheckResult check={};MqlTradeResult result={};
      modify.action=TRADE_ACTION_MODIFY;modify.order=ticket;modify.symbol=_Symbol;
      modify.magic=Magic;modify.price=price;modify.sl=stop;modify.tp=target;
      modify.type_filling=ORDER_FILLING_RETURN;
      modify.type_time=timeType;modify.expiration=expiration;
      if(!TradePermissionsAllowed() || !OrderCheck(modify,check) || check.retcode!=0)
      {csmPanelStatus="Pendiente conservada: "+check.comment;return;}
      if(!IsManagedPendingOrder(ticket) || PriceChanged(OrderGetDouble(ORDER_PRICE_OPEN),oldPrice,b) ||
         PriceChanged(OrderGetDouble(ORDER_SL),oldStop,b) || PriceChanged(OrderGetDouble(ORDER_TP),oldTarget,b) ||
         (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE)!=oldType ||
         MathAbs(OrderGetDouble(ORDER_VOLUME_CURRENT)-volume)>1e-8 ||
         (ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME)!=timeType ||
         (datetime)OrderGetInteger(ORDER_TIME_EXPIRATION)!=expiration)
      {csmPanelStatus="Pendiente cambio en broker";return;}
      if(!ChuRequireEntryLicense()) return;
      MqlTradeRequest guardianCandidate=modify;guardianCandidate.type=newType;guardianCandidate.volume=volume;
      bool guardianNeeded=!GuardianPendingReduces(_Symbol,buy,volume,oldPrice,oldStop,price,stop);
      GuardianAttempt guard;
      if(guardianNeeded && (!GuardianBegin(guardianCandidate,guard,ticket) || !GuardianReadyToSend(guardianCandidate,guard))) return;
      if(!guardianNeeded && !ChuRequireEntryLicense()) return;
      bool changed=OrderSend(modify,result);
      if(guardianNeeded) GuardianFinish(guard,changed,result);
      if(changed && (result.retcode==TRADE_RETCODE_DONE || result.retcode==TRADE_RETCODE_NO_CHANGES))
      {
         bool verified=IsManagedPendingOrder(ticket) &&
            (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE)==newType &&
            !PriceChanged(OrderGetDouble(ORDER_PRICE_OPEN),price,b) &&
            ProtectionMatch(OrderGetDouble(ORDER_SL),OrderGetDouble(ORDER_TP),modify)==1;
         csmPanelStatus=verified?StringFormat("Pendiente #%I64u modificada",ticket):
            "Pendiente aceptada: niveles no verificados; revisar";
      }
      else csmPanelStatus=BrokerFailureStatus("cambio",result);
      return;
   }

   // Stop -> Limit and vice versa cannot be modified in place. Preflight before deletion.
   MqlTradeRequest request={};
   MqlTradeCheckResult check={};
   request.action=TRADE_ACTION_PENDING;
   request.symbol=_Symbol;
   request.magic=Magic;
   request.type=newType;
   request.volume=volume;
   request.price=price;
   request.sl=stop;
   request.tp=target;
   request.type_filling=ORDER_FILLING_RETURN;
   request.type_time=timeType;
   request.expiration=expiration;
   request.comment=comment;
   if(!TradePermissionsAllowed() || volume<=0 || !OrderCheck(request,check) || check.retcode!=0)
   {
      csmPanelStatus=StringFormat("Pendiente conservada: prevalidacion %u %s",check.retcode,check.comment);
      return;
   }
   // Recheck immediately before cancellation. The operation is explicitly not atomic.
   if(!IsManagedPendingOrder(ticket) ||
      (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE)!=oldType ||
      MathAbs(OrderGetDouble(ORDER_PRICE_OPEN)-oldPrice)>_Point/2 ||
      MathAbs(OrderGetDouble(ORDER_VOLUME_CURRENT)-volume)>1e-8 ||
      MathAbs(OrderGetDouble(ORDER_SL)-oldStop)>_Point/2 ||
      MathAbs(OrderGetDouble(ORDER_TP)-oldTarget)>_Point/2 ||
      (ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME)!=timeType ||
      (datetime)OrderGetInteger(ORDER_TIME_EXPIRATION)!=expiration)
   {
      csmPanelStatus="Pendiente cambio en broker: reintenta manualmente";
      return;
   }
   BrokerRules fresh;MqlTick latest;
   if(!TradePermissionsAllowed() || !ReadBrokerRules(fresh) || !SymbolInfoTick(_Symbol,latest) ||
      !ValidBrokerQuote(latest) || PendingFrozen(oldPrice,buy?latest.ask:latest.bid,fresh) ||
      PendingFrozen(price,buy?latest.ask:latest.bid,fresh) ||
      !PendingLevelValid(newType,price,stop,target,latest,fresh,reason))
   {csmPanelStatus="Pendiente conservada: condiciones cambiaron";return;}
   if(!ChuRequireEntryLicense()) return;
   GuardianAttempt replacementGuard;
   if(!GuardianBegin(request,replacementGuard,ticket) || !GuardianReadyToSend(request,replacementGuard,ticket)) return;
   if(!trade.OrderDelete(ticket) || trade.ResultRetcode()!=TRADE_RETCODE_DONE)
   {
      GuardianCancelUnsent(replacementGuard);
      MqlTradeResult deletion={};trade.Result(deletion);
      csmPanelStatus=BrokerFailureStatus("cancelacion",deletion);
      return;
   }
   // Send exactly the request that passed OrderCheck, preserving magic/expiry/comment.
   MqlTradeResult result={};
   if(!ChuRequireEntryLicense())
   {
      GuardianCancelUnsent(replacementGuard);
      csmPanelStatus=StringFormat("ALERTA: #%I64u eliminada; licencia no valida; nueva NO creada",ticket);
      Print("Chu Sniper Manager: ",csmPanelStatus);
      return;
   }
   if(!GuardianReplacementCancelled(ticket,volume))
   {GuardianCancelUnsent(replacementGuard);csmPanelStatus="ALERTA: cancelacion no reconciliada; nueva NO creada";return;}
   GuardianTagRequest(request,replacementGuard);
   if(!GuardianReadyToSend(request,replacementGuard,ticket,true))
   {
      csmPanelStatus=chuLicenseStatus==CHU_LICENSE_VALID?"ALERTA: pendiente eliminada; Guardian bloqueo reemplazo":
         StringFormat("ALERTA: #%I64u eliminada; licencia no valida; nueva NO creada",ticket);
      Print("Chu Sniper Manager: ",csmPanelStatus);
      return;
   }
   bool placed=OrderSend(request,result);
   GuardianFinish(replacementGuard,placed,result);
   if(placed && (result.retcode==TRADE_RETCODE_PLACED || result.retcode==TRADE_RETCODE_DONE ||
                 result.retcode==TRADE_RETCODE_DONE_PARTIAL))
   {
      ForgetPriceLevel(key);
      MqlTradeResult observed={};bool partial=false;
      int protection=VerifyEntryProtection(request,result,observed,partial,ticket);
      if(!replacementGuard.protectedMode) JournalAcceptedEntry(request,observed,ticket);
      if(partial)
      {
         csmPanelStatus=PartialPendingStatus("Reemplazo",protection,request.sl==0);
         PrintFormat("CSM: %s original=%I64u order=%I64u deal=%I64u",csmPanelStatus,ticket,result.order,result.deal);
         return;
      }
      csmPanelStatus=protection==1?StringFormat("Pendiente #%I64u sustituida por #%I64u",ticket,observed.order):
         protection<0?"ALERTA: reemplazo con SL/TP distintos o ausentes":
                      "Reemplazo aceptado: SL/TP no verificado";
   }
   else
   {
      // Cancellation succeeded. Never retry an unconfirmed replacement.
      csmPanelStatus=BrokerFailureStatus("reemplazo",result,ticket);
      Print("Chu Sniper Manager: ",csmPanelStatus);
   }
}
