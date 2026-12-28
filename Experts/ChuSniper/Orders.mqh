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
int ProtectionMatch(const double sl,const bool slKnown,const double tp,const bool tpKnown,const MqlTradeRequest &request)
{
   if((slKnown && request.sl>0 && sl==0) || (tpKnown && request.tp>0 && tp==0))return -1;
   if((slKnown && (sl<0 || (request.sl==0 && sl!=0))) ||
      (tpKnown && (tp<0 || (request.tp==0 && tp!=0))))return -2;
   BrokerRules b;
   if(!ReadBrokerRules(b))return 0;
   if((slKnown && PriceChanged(sl,request.sl,b)) || (tpKnown && PriceChanged(tp,request.tp,b)))return -2;
   return slKnown && tpKnown?1:0;
}
// Read the two levels independently. A failed read prevents attribution,
// but must not hide a proved discrepancy on the other level.
bool ReadReportedProtection(const MqlTradeRequest &request,const bool position,int &protection)
{
   ResetLastError();
   double sl=position?PositionGetDouble(POSITION_SL):OrderGetDouble(ORDER_SL);
   bool slKnown=GetLastError()==0 && MathIsValidNumber(sl);
   ResetLastError();
   double tp=position?PositionGetDouble(POSITION_TP):OrderGetDouble(ORDER_TP);
   bool tpKnown=GetLastError()==0 && MathIsValidNumber(tp);
   protection=ProtectionMatch(sl,slKnown,tp,tpKnown,request);
   return slKnown && tpKnown;
}
// Judge each matched leg on its own. Both reads must match to verify
// protection. A known discrepancy survives a failed comparison, even
// when SL and TP are readable. Attribution is checked separately.
bool RecheckReportedProtection(const MqlTradeRequest &request,const bool position,int &protection)
{
   int latest=0;
   bool read=ReadReportedProtection(request,position,latest);
   if(latest<0 || protection==1)protection=latest;
   return read;
}
bool ReadEntryFill(const MqlTradeRequest &request,const ulong deal,EntryFill &fill)
{
   ResetLastError();
   if(HistoryDealGetString(deal,DEAL_SYMBOL)!=request.symbol ||
      (ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=request.magic ||
      !BrokerEntrySide(deal,JournalBuyOrder(request.type)))return false;
   fill.ticket=deal;
   fill.order=(ulong)HistoryDealGetInteger(deal,DEAL_ORDER);
   fill.identifier=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   if(GetLastError()!=0 || !fill.order || !fill.identifier)return false;
   // Identity alone can locate the stop for an alert. The chronology and
   // volume still need independent proof before either ID can be mapped.
   fill.timeMillis=HistoryDealGetInteger(deal,DEAL_TIME_MSC);
   if(GetLastError()!=0)fill.timeMillis=-1;
   ResetLastError();
   fill.volume=HistoryDealGetDouble(deal,DEAL_VOLUME);
   if(GetLastError()!=0)fill.volume=-1;
   return true;
}
bool EntryPositionProtection(const MqlTradeRequest &request,const ulong deal,const EntryFill &fill,int &protection)
{
   EntryFill latest;
   if(!HistoryDealSelect(deal))return false;
   if(!ReadEntryFill(request,deal,latest) || latest.order!=fill.order || latest.identifier!=fill.identifier)return false;
   bool consistent=latest.timeMillis==fill.timeMillis && SameBrokerVolume(latest.volume,fill.volume);
   ResetLastError();
   int count=PositionsTotal(),match=-1;
   LiveInventory live;
   if(!live.Start(count,0))return false;
   double volume=0;
   bool buy=JournalBuyOrder(request.type);
   for(int i=0;i<count;i++)
   {
      ResetLastError();
      ulong ticket=PositionGetTicket(i);
      if(!ticket || !live.Position(i,ticket,(ulong)PositionGetInteger(POSITION_IDENTIFIER)))
      {consistent=false;continue;}
      if(live.identifiers[i]!=fill.identifier)continue;
      if(PositionGetString(POSITION_SYMBOL)!=request.symbol || (ulong)PositionGetInteger(POSITION_MAGIC)!=request.magic ||
         PositionGetInteger(POSITION_TYPE)!=(buy?POSITION_TYPE_BUY:POSITION_TYPE_SELL) || GetLastError()!=0)return false;
      if(match>=0)return false;
      match=i;
      if(!ReadReportedProtection(request,true,protection))return false;
      ResetLastError();
      volume=PositionGetDouble(POSITION_VOLUME);
      if(GetLastError()!=0 || !MathIsValidNumber(volume) || volume<=0)return false;
   }
   // A deal can outlive its position. Require the exact opening fill and
   // a balanced history even after a complete exit.
   BrokerEntries entries;
   if(!consistent || ArrayResize(entries.fills,1)!=1)return false;
   entries.fills[0]=fill;
   if(!entries.Index(request.symbol,request.magic) ||
      !BrokerPositionBalance(fill.order,fill.identifier,fill.volume,volume,buy,entries) ||
      !entries.Complete() || !ConfirmBrokerPositions(live))return false;
   if(match<0)return true;
   if(PositionGetTicket(match)!=live.positions[match] ||
      (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=fill.identifier || PositionGetString(POSITION_SYMBOL)!=request.symbol ||
      (ulong)PositionGetInteger(POSITION_MAGIC)!=request.magic ||
      PositionGetInteger(POSITION_TYPE)!=(buy?POSITION_TYPE_BUY:POSITION_TYPE_SELL) || GetLastError()!=0)return false;
   if(!RecheckReportedProtection(request,true,protection))return false;
   return SameBrokerVolume(PositionGetDouble(POSITION_VOLUME),volume) && GetLastError()==0;
}
// A clean placement or unlinked FILLED history can establish the order
// alone. A link, partial state or size change needs the corresponding fill.
bool EntryOrderConsistent(const BrokerEntryOrder &row,const bool active,const bool partial,
                          const bool filled,const EntryFill &fill)
{
   if(!filled)
      return !partial && row.linked==0 && (active?
         row.state==ORDER_STATE_PLACED && SameBrokerVolume(row.remaining,row.initial):
         row.state==ORDER_STATE_FILLED && row.remaining==0);
   if(!BrokerPositionLink(row.linked,fill.identifier) || row.remaining<0 ||
      !SameBrokerVolume(row.remaining+fill.volume,row.initial))return false;
   if(active)return row.state==ORDER_STATE_PARTIAL && row.remaining>0 && row.remaining<row.initial;
   if(row.state==ORDER_STATE_FILLED)return row.remaining==0;
   return row.state==ORDER_STATE_CANCELED || row.state==ORDER_STATE_EXPIRED;
}
bool OrderReportsPartial(const BrokerEntryOrder &row)
{
   return row.state==ORDER_STATE_PARTIAL || (row.remaining>0 && row.remaining<row.initial);
}
int VerifyEntryProtection(const MqlTradeRequest &request,const MqlTradeResult &result,
                          MqlTradeResult &observed,bool &partial,const long brokerStart,const ulong original=0)
{
   bool pending=PendingEntryType(request.type);
   bool reportedPartial=result.retcode==TRADE_RETCODE_DONE_PARTIAL;
   partial=EntryReportsPartial(result,request.volume);
   EntryFill fill={};
   bool visible=result.deal>0 && HistoryDealSelect(result.deal);
   bool filled=visible && ReadEntryFill(request,result.deal,fill) && (!result.order || fill.order==result.order);
   ulong order=result.order?result.order:filled?fill.order:0;
   if(order==0 || order==original)return 0;
   if(filled && fill.volume>0 && fill.volume<request.volume && !SameBrokerVolume(fill.volume,request.volume))
      partial=true;

   bool active=OrderSelect(order);
   bool selected=active || HistoryOrderSelect(order);
   BrokerEntryOrder row={};
   bool matched=selected && ReadEntryOrder(order,active,request.symbol,request.magic,request.type,row);
   int remaining=0,position=0;
   if(matched && (OrderReportsPartial(row) || (active && result.deal>0)))partial=true;
   // Identity can establish a protection warning even when the link
   // or volume is unreadable. It cannot authorize an idea mapping.
   bool inspect=active && (matched || SelectedEntryMatches(request.symbol,request.magic,request.type));
   bool levelsRead=!inspect || ReadReportedProtection(request,false,remaining);
   bool positionValid=!filled || EntryPositionProtection(request,result.deal,fill,position);
   bool stable=false,vanished=false;
   if(matched)
   {
      BrokerEntryOrder latest;
      bool reread=active?OrderSelect(order):HistoryOrderSelect(order);
      vanished=!reread;
      bool sameTicket=reread && ReadEntryOrder(order,active,request.symbol,request.magic,request.type,latest);
      stable=sameTicket && SameEntryOrder(row,latest);
      if(sameTicket && OrderReportsPartial(latest))partial=true;
      bool inspectAgain=active && reread && (sameTicket || SelectedEntryMatches(request.symbol,request.magic,request.type));
      if(inspectAgain && !RecheckReportedProtection(request,false,remaining))levelsRead=false;
   }

   bool validFill=filled && positionValid && fill.timeMillis/1000>=brokerStart &&
      (!matched || fill.timeMillis>=row.setupMillis) && EntryDealMatches(fill.volume,result.volume,request.volume,partial);
   bool sizeMatches=result.volume==0 || validFill;
   // A deal can stand alone if the order has disappeared. Contradictory
   // observations, unlike a delayed order, cannot establish either ID.
   // A stable ticket can predate the attempt. Compare broker seconds,
   // as in Guardian recovery. Same-ticket edits use PendingEditStatus.
   bool validOrder=matched && levelsRead && row.setup>=brokerStart && SameBrokerVolume(row.initial,request.volume) &&
      (stable || (vanished && validFill)) && EntryOrderConsistent(row,active,partial,filled,fill);
   bool attributable=brokerStart>0 && sizeMatches && (!result.deal || validFill) && (selected?validOrder:validFill);
   if(attributable)
   {
      observed.order=order;
      if(filled)observed.deal=result.deal;
   }
   if(remaining<0)return remaining;
   if(position<0)return position;
   if(!attributable || vanished)return 0;
   // A market partial can end with only the executed position. DONE or
   // PLACED plus a short deal alone cannot establish the remaining size.
   if(!active)return partial && (pending || !reportedPartial)?0:position;
   if(!pending && !filled)return 0;
   if(!partial)return remaining;
   return remaining==1 && position==1?1:0;
}
string PartialEntryStatus(const string caption,const int protection,const bool noStop)
{
   if(protection<0)return "ALERTA: parcial con fallo SL/TP";
   return caption+" parcial: "+(protection==0?"SL/TP no verificado":noStop?"SIN SL":"SL/TP verificado");
}
// A same-ticket edit changes the remaining order, never the filled
// position. Do not describe that position as protected by the edit.
string PendingEditStatus(const MqlTradeRequest &request,const MqlTradeResult &result,
                         const BrokerRules &rules,const BrokerEntryOrder &before)
{
   BrokerEntryOrder row={};
   bool selected=OrderSelect(request.order);
   bool matched=selected && ReadEntryOrder(request.order,true,request.symbol,request.magic,request.type,row);
   bool partial=EntryReportsPartial(result,request.volume) || result.deal!=0 ||
      OrderReportsPartial(before) || (matched && OrderReportsPartial(row));
   int protection=0;
   if(selected && (matched || SelectedEntryMatches(request.symbol,request.magic,request.type)) &&
      !ReadReportedProtection(request,false,protection))matched=false;
   if(protection<0)return partial?PartialEntryStatus("Pendiente",protection,false):"ALERTA: fallo SL/TP en pendiente";
   ResetLastError();
   double price=matched?OrderGetDouble(ORDER_PRICE_OPEN):0;
   bool verified=matched && GetLastError()==0 && SameEntryOrder(before,row) && protection==1 &&
      result.deal==0 && result.volume==0 && result.retcode!=TRADE_RETCODE_DONE_PARTIAL &&
      (!result.order || result.order==request.order) &&
      SameBrokerVolume(row.remaining,request.volume) && !PriceChanged(price,request.price,rules);
   if(partial)
      return verified && row.state==ORDER_STATE_PARTIAL && row.initial>row.remaining?
         "Pendiente parcial: orden modificada":PartialEntryStatus("Pendiente",0,false);
   return verified && row.state==ORDER_STATE_PLACED && row.linked==0 && SameBrokerVolume(row.initial,row.remaining)?
      StringFormat("Pendiente #%I64u modificada",request.order):"Pendiente aceptada: niveles no verificados; revisar";
}
bool IndividualEntryAllowed(const int direction)
{
   LiveInventory live;int sides[];
   if(!ReadManagedInventory(live,sides)){csmPanelStatus="Posiciones sin verificar";return false;}
   for(int i=0;i<ArraySize(sides);i++)
      if(sides[i]==direction){csmPanelStatus="Activa Grupo para agregar entradas";return false;}
   return true;
}
// A pending order can activate or another client can consume volume
// during OrderCheck and durable preparation. The prior lot cannot grow.
bool EntryScopeCurrent(const MqlTradeRequest &request,GuardianAttempt &guard,const bool individual)
{
   BrokerRules rules;
   int direction=JournalBuyOrder(request.type)?1:-1;
   if(!ReadBrokerRules(rules) || request.volume>RemainingDirectionalVolume(direction,rules)+1e-9)
   {csmPanelStatus="Limite de volumen sin confirmar";return false;}
   if(individual && !IndividualEntryAllowed(direction))return false;
   string reason="";
   return guard.protectedMode?GuardianSubmissionCurrent(guard.lease) && GuardianConfirmEntryClock(guard,reason):
                              GuardianAccessCurrent(false,guard.linked) && ChuRequireEntryLicense();
}
bool SendProtectedEntry(MqlTradeRequest &request,const string caption,const double loss,const bool adjusted,
                        const bool individual=false)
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
   if(!EntryScopeCurrent(request,guard,individual)){GuardianCancelUnsent(guard);return false;}
   long brokerStart=guard.protectedMode?(long)guard.reservation.brokerStart:(long)TimeCurrent();
   bool sent=OrderSend(request,result);
   GuardianFinish(guard,sent,result);
   bool accepted=sent && EntryAccepted(result.retcode);
   if(!accepted)
   {
      csmPanelStatus=BrokerFailureStatus(caption,result);
      Print("CSM: ",csmPanelStatus);return false;
   }
   MqlTradeResult observed={};bool partial=false;
   int protection=VerifyEntryProtection(request,result,observed,partial,brokerStart);
   if(partial)csmPanelStatus=PartialEntryStatus(caption,protection,request.sl==0);
   else if(protection==-1) csmPanelStatus="ALERTA: broker sin SL/TP; revisa posicion!";
   else if(protection==-2) csmPanelStatus="ALERTA: SL/TP difieren; revisa broker";
   else if(protection==0) csmPanelStatus=caption+": aceptada; SL/TP no verificado";
   else if(request.sl==0)
      csmPanelStatus=caption+": SIN SL | riesgo no limitado";
   else csmPanelStatus=caption+(observed.deal==0?": pendiente protegida":": protegida")+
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
   if(!groupMode && !IndividualEntryAllowed(tradeSide))return;
   MqlTradeRequest request={};
   if(!BuildProtectedRequest(type,csmPlannedEntry,plannedStopLoss,plannedTakeProfit,lot,"Chu Sniper Manager",request,stopDistancePoints==0)) return;
   if(SendProtectedEntry(request,OrderTypeCaption(type),loss,false,!groupMode))
   {
      orderPrepared=false;
      ForgetPriceLevel("Entrada");ForgetPriceLevel("Stop loss");ForgetPriceLevel("Take profit");
   }
}
bool IsManagedPendingOrder(const ulong ticket)
{
   if(!OrderSelect(ticket)) return false;
   ResetLastError();
   if(OrderGetString(ORDER_SYMBOL)!=_Symbol) return false;
   if(OrderGetInteger(ORDER_MAGIC)!=(long)Magic) return false;
   ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   return GetLastError()==0 && (type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_LIMIT ||
          type==ORDER_TYPE_SELL_STOP || type==ORDER_TYPE_SELL_LIMIT);
}

void RenderBrokerPendingLines()
{
   // Display the broker's current entry price, not a local simulated order.
   for(int i=0;i<OrdersTotal();i++)
   {
      ulong ticket=OrderGetTicket(i);
      if(!ticket || !IsManagedPendingOrder(ticket)) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      double entry=OrderGetDouble(ORDER_PRICE_OPEN);
      if(GetLastError()!=0 || !MathIsValidNumber(entry) || entry<=0)continue;
      string key=StringFormat("Pending_%I64u",ticket);
      bool buy=(type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_LIMIT);
      bool fresh=PriceLevelSlot(key)<0;
      DrawPriceLevel(key,entry,buy?buyColor:sellColor,true);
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

// A pending edit preserves both protection levels, expiry and comment.
// Recheck the same source after preflight and after durable preparation.
struct PendingSource
{
   ENUM_ORDER_TYPE type;
   double price,volume,stop,target;
   ENUM_ORDER_TYPE_TIME timeType;
   datetime expiration;
   string comment;
};
bool ReadPendingSource(const ulong ticket,PendingSource &source)
{
   if(!ticket || !IsManagedPendingOrder(ticket))return false;
   source.type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   source.price=OrderGetDouble(ORDER_PRICE_OPEN);
   source.volume=OrderGetDouble(ORDER_VOLUME_CURRENT);
   source.stop=OrderGetDouble(ORDER_SL);source.target=OrderGetDouble(ORDER_TP);
   source.timeType=(ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME);
   source.expiration=(datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
   source.comment=OrderGetString(ORDER_COMMENT);
   return GetLastError()==0 && MathIsValidNumber(source.price) && source.price>0 &&
      MathIsValidNumber(source.volume) && source.volume>0 && MathIsValidNumber(source.stop) &&
      MathIsValidNumber(source.target);
}
bool PendingUnchanged(const ulong ticket,const PendingSource &original)
{
   PendingSource current;
   return ReadPendingSource(ticket,current) && current.type==original.type &&
      current.price==original.price && SameBrokerVolume(current.volume,original.volume) &&
      current.stop==original.stop && current.target==original.target &&
      current.timeType==original.timeType && current.expiration==original.expiration && current.comment==original.comment;
}
bool ConfirmPreparedPending(const ulong ticket,const PendingSource &original,GuardianAttempt &guard)
{
   if(!TradePermissionsAllowed() || !PendingUnchanged(ticket,original))
      csmPanelStatus="Pendiente cambio en broker: reintenta manualmente";
   else if(guard.protectedMode?GuardianSubmissionCurrent(guard.lease):
           GuardianAccessCurrent(false,guard.linked) && ChuRequireEntryLicense())return true;
   GuardianCancelUnsent(guard);
   return false;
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
   PendingSource original;
   if(!ReadPendingSource(ticket,original))
   {
      csmPanelStatus="Pendiente ya no disponible o fuera del alcance";
      return;
   }
   ENUM_ORDER_TYPE oldType=original.type;
   bool buy=BuyOrderType(oldType);
   double oldPrice=original.price,volume=original.volume,oldStop=original.stop,oldTarget=original.target;
   if(MathAbs(oldPrice-expectedEntry)>_Point/2 || MathAbs(oldStop-expectedSL)>_Point/2 ||
      MathAbs(oldTarget-expectedTP)>_Point/2)
   {
      csmPanelStatus="Pendiente cambio en broker; vuelve a arrastrar";
      return;
   }
   ENUM_ORDER_TYPE_TIME timeType=original.timeType;
   datetime expiration=original.expiration;
   string comment=original.comment;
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
      if(!PendingUnchanged(ticket,original))
      {csmPanelStatus="Pendiente cambio en broker";return;}
      if(!ChuRequireEntryLicense()) return;
      BrokerEntryOrder before={};
      if(!ReadEntryOrder(ticket,true,modify.symbol,modify.magic,newType,before))
      {csmPanelStatus="Pendiente cambio en broker";return;}
      MqlTradeRequest guardianCandidate=modify;guardianCandidate.type=newType;guardianCandidate.volume=volume;
      bool guardianNeeded=!GuardianPendingReduces(_Symbol,buy,volume,oldPrice,oldStop,price,stop);
      GuardianAttempt guard;
      if(guardianNeeded && (!GuardianBegin(guardianCandidate,guard,ticket) || !GuardianReadyToSend(guardianCandidate,guard))) return;
      if(guardianNeeded && !ConfirmPreparedPending(ticket,original,guard))return;
      if(!guardianNeeded && !ChuRequireEntryLicense()) return;
      bool changed=OrderSend(modify,result);
      if(guardianNeeded) GuardianFinish(guard,changed,result);
      if(changed && (result.retcode==TRADE_RETCODE_DONE || result.retcode==TRADE_RETCODE_NO_CHANGES ||
                     result.retcode==TRADE_RETCODE_DONE_PARTIAL))
         csmPanelStatus=PendingEditStatus(guardianCandidate,result,b,before);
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
   if(!PendingUnchanged(ticket,original))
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
   if(!ConfirmPreparedPending(ticket,original,replacementGuard))return;
   if(!trade.OrderDelete(ticket) || trade.ResultRetcode()!=TRADE_RETCODE_DONE)
   {
      GuardianCancelUnsent(replacementGuard);
      MqlTradeResult deletion={};trade.Result(deletion);
      csmPanelStatus=BrokerFailureStatus("cancelacion",deletion);
      return;
   }
   const string licenseFailure=StringFormat("ALERTA: #%I64u eliminada; licencia no valida; nueva NO creada",ticket);
   // Send exactly the request that passed OrderCheck, preserving magic/expiry/comment.
   MqlTradeResult result={};
   if(!ChuRequireEntryLicense())
   {
      GuardianCancelUnsent(replacementGuard);
      csmPanelStatus=licenseFailure;
      Print("Chu Sniper Manager: ",csmPanelStatus);
      return;
   }
   if(!GuardianReplacementCancelled(ticket,volume))
   {GuardianCancelUnsent(replacementGuard);csmPanelStatus="ALERTA: cancelacion no reconciliada; nueva NO creada";return;}
   GuardianTagRequest(request,replacementGuard);
   if(!GuardianReadyToSend(request,replacementGuard,ticket,true))
   {
      csmPanelStatus=chuLicenseStatus==CHU_LICENSE_VALID?"ALERTA: pendiente eliminada; Guardian bloqueo reemplazo":
         licenseFailure;
      Print("Chu Sniper Manager: ",csmPanelStatus);
      return;
   }
   if(!EntryScopeCurrent(request,replacementGuard,false))
   {
      GuardianCancelUnsent(replacementGuard);
      csmPanelStatus=chuLicenseStatus==CHU_LICENSE_VALID?
         StringFormat("ALERTA: #%I64u eliminada; nueva NO creada | ",ticket)+csmPanelStatus:licenseFailure;
      Print("Chu Sniper Manager: ",csmPanelStatus);
      return;
   }
   long brokerStart=replacementGuard.protectedMode?(long)replacementGuard.reservation.brokerStart:(long)TimeCurrent();
   bool placed=OrderSend(request,result);
   GuardianFinish(replacementGuard,placed,result);
   if(placed && EntryAccepted(result.retcode))
   {
      ForgetPriceLevel(key);
      MqlTradeResult observed={};bool partial=false;
      int protection=VerifyEntryProtection(request,result,observed,partial,brokerStart,ticket);
      if(!replacementGuard.protectedMode) JournalAcceptedEntry(request,observed,ticket);
      if(partial)csmPanelStatus=PartialEntryStatus("Reemplazo",protection,request.sl==0);
      else csmPanelStatus=protection==1?StringFormat("Pendiente #%I64u sustituida por #%I64u",ticket,observed.order):
         protection<0?"ALERTA: reemplazo con SL/TP distintos o ausentes":
                      "Reemplazo aceptado: SL/TP no verificado";
   }
   else
   {
      // Cancellation succeeded. Never retry an unconfirmed replacement.
      csmPanelStatus=BrokerFailureStatus("reemplazo",result,ticket);
   }
   // Report the raw reply. A returned ticket is not a verified association.
   PrintFormat("CSM: %s original=%I64u order=%I64u deal=%I64u",csmPanelStatus,ticket,result.order,result.deal);
}
