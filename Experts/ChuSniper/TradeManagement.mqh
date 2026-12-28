// Fresh broker snapshot and current position state for every ticket.
bool SelectManagedTicket(const ulong ticket)
{
   ResetLastError();
   return PositionSelectByTicket(ticket) && SelectedManagedSide()!=0;
}
bool ReadManagedProtection(const ulong ticket,const int direction,PositionRow &row)
{
   ResetLastError();
   if(!PositionSelectByTicket(ticket) || SelectedManagedSide()!=direction || !direction)return false;
   ResetLastError();
   row.id=ticket;row.identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   row.vol=PositionGetDouble(POSITION_VOLUME);
   return GetLastError()==0 && row.identifier!=0 && MathIsValidNumber(row.vol) && row.vol>0 && SelectedProtection(row);
}
bool UnchangedProtection(const PositionRow &expected,const int direction)
{
   PositionRow fresh;
   return ReadManagedProtection(expected.id,direction,fresh) && fresh.identifier==expected.identifier &&
      SameBrokerVolume(fresh.vol,expected.vol) && MathAbs(fresh.stop-expected.stop)<=_Point*1e-6 &&
      MathAbs(fresh.target-expected.target)<=_Point*1e-6;
}
// A manual BE may adapt only after the executable quote has strictly crossed
// the requested level. This guard is NOT part of automatic trailing.
bool BEPriceCrossed(const int direction,const MqlTick &q,const double wanted)
{
   return ValidBrokerQuote(q) && MathIsValidNumber(wanted) && wanted>0 &&
          (direction>0?q.bid>wanted:q.ask<wanted);
}
// Shared manual-BE decision for the read-only panel and fresh Apply path.
int ResolveManualBE(const int direction,const MqlTick &q,const BrokerRules &b,
                    const double wanted,const double oldSL,const double oldTP,double &level)
{
   if(!BEPriceCrossed(direction,q,wanted)) return 5;
   if((b.orderModes&SYMBOL_ORDER_SL)==0) return 0;
   int decision=ResolvePositionStop(direction,q,b,wanted,oldSL,oldTP,true,level,true);
   if((decision==1 || decision==2) && !ChuStopPermitted(chuLicenseStatus,direction,oldSL,level)) return 0;
   return decision;
}
// Outcome 5: requested manual BE has not been crossed.
int ApplyResolvedStop(const ulong ticket,const double wanted,const bool allowExactRetreat,
                      const int expectedDirection,const bool requireCrossedBE=false,const ulong expectedIdentifier=0)
{
   PositionRow initial;
   int dir=expectedDirection;
   if(!TradePermissionsAllowed() || !ReadManagedProtection(ticket,dir,initial))return -1;
   if(expectedIdentifier && expectedIdentifier!=initial.identifier)return -1;
   double oldSL=initial.stop,oldTP=initial.target;
   BrokerRules b;MqlTick q;
   if(!ReadBrokerRules(b) || !SymbolInfoTick(_Symbol,q) || !ValidBrokerQuote(q)) return -1;
   if((b.orderModes&SYMBOL_ORDER_SL)==0) return 0;
   double level=0;
   int decision=requireCrossedBE?ResolveManualBE(dir,q,b,wanted,oldSL,oldTP,level):
      ResolvePositionStop(dir,q,b,wanted,oldSL,oldTP,allowExactRetreat,level);
   if(decision!=1 && decision!=2) return decision;
   if(!TradePermissionsAllowed() || !UnchangedProtection(initial,dir))return -1;
   if(!ChuRequireProtectiveStop(dir,oldSL,level)) return 0;
   bool guardianNeeded=!GuardianStopReduces(dir,oldSL,level);
   GuardianAttempt guard;
   if(guardianNeeded && !allowExactRetreat)return 0;
   if(guardianNeeded)
   {
      MqlTradeRequest candidate={};candidate.action=TRADE_ACTION_SLTP;candidate.position=ticket;
      ResetLastError();
      candidate.symbol=_Symbol;candidate.magic=(ulong)PositionGetInteger(POSITION_MAGIC);
      candidate.type=dir>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL;candidate.volume=initial.vol;
      candidate.price=PositionGetDouble(POSITION_PRICE_OPEN);candidate.sl=level;candidate.tp=oldTP;
      if(GetLastError()!=0 || !MathIsValidNumber(candidate.price) || candidate.price<=0)return -1;
      if(!GuardianBegin(candidate,guard) || !GuardianReadyToSend(candidate,guard))return 0;
      // Another chart can improve SL or update TP during durable preparation.
      // Never send our stale counterpart or retry with a different snapshot.
      if(!TradePermissionsAllowed() || !UnchangedProtection(initial,dir) ||
         (ulong)PositionGetInteger(POSITION_MAGIC)!=candidate.magic || GetLastError()!=0 ||
         (guard.protectedMode && initial.identifier!=guard.reservation.positionIdentifier) ||
         !(guard.protectedMode?GuardianSubmissionCurrent(guard.lease):GuardianAccessCurrent(false,guard.linked) && ChuRequireEntryLicense()))
      {GuardianCancelUnsent(guard);return -1;}
   }
   bool modified=trade.PositionModify(ticket,level,oldTP);
   if(guardianNeeded){MqlTradeResult guardianResult={};trade.Result(guardianResult);GuardianFinish(guard,modified,guardianResult);}
   if(!modified || !TradeResultCompleted())
   {
      PrintFormat("CSM SL #%I64u: %s",ticket,trade.ResultRetcodeDescription());
      return trade.ResultRetcode()==TRADE_RETCODE_FROZEN?4:-1;
   }
   initial.stop=level;
   if(!UnchangedProtection(initial,dir))return -1;
   return decision;
}
// Exact manual BE can move either way; adapted BE must improve existing SL.
bool BEImprovementsOnly(const PositionRow &rows[],const int count)
{
   if(count<0 || count!=ArraySize(rows))return true;
   for(int i=0;i<count;i++)
      if(rows[i].stop==EMPTY_VALUE || rows[i].target==EMPTY_VALUE)return true;
   return false;
}
void ApplyBreakEvenStops(const bool previewRestricted=false)
{
   if(!breakEvenShown || breakEvenPrice<=0){csmPanelStatus="Selecciona un nivel BE valido";return;}
   if(!TradePermissionsAllowed()){csmPanelStatus="BE: trading no permitido";return;}
   string scope=CurrentPanelScope();
   PositionRow rows[];
   int n=CollectManagedPositionsForSide(rows,breakEvenSide),exact=0,adapted=0,same=0,unchanged=0,frozen=0,failed=0,notCrossed=0;
   bool complete=n>=0;
   // A recovered read cannot widen the action offered by the last preview.
   bool allowRetreat=!previewRestricted && !BEImprovementsOnly(rows,n);
   n=ArraySize(rows);
   if(n==0){csmPanelStatus=complete?"BE: no hay posiciones elegibles":"BE: alcance sin verificar";return;}
   int blocked=0;
   string firstBlock="";
   for(int i=0;i<n;i++)
   {
      if(CurrentPanelScope()!=scope){complete=false;failed+=n-i;break;}
      // Only a refusal from this ticket belongs to this Apply. An allowed
      // tightening on a later ticket must not erase the first refusal.
      csmPanelStatus="";
      int outcome=ApplyResolvedStop(rows[i].id,breakEvenPrice,allowRetreat,breakEvenSide,true,rows[i].identifier);
      if(outcome<=0 && StringFind(csmPanelStatus,"Guardian: ")==0)
      {
         if(blocked==0)firstBlock=csmPanelStatus;
         blocked++;
      }
      if(outcome==1) exact++;
      else if(outcome==2) adapted++;
      else if(outcome==3) same++;
      else if(outcome==4) frozen++;
      else if(outcome==5) notCrossed++;
      else if(outcome==0) unchanged++;
      else failed++;
   }
   if(blocked>0)
      csmPanelStatus=StringFormat("BE %s %d/%d | %s | bloqueos %d | %d ex / %d ad / %d ig / %d no sup / %d fr / %d otros",
         BESideCaption(),exact+adapted+same,n,firstBlock,blocked,exact,adapted,same,notCrossed,frozen,unchanged+failed-blocked);
   else if(notCrossed==n) csmPanelStatus=StringFormat("BE %s no superado: %d sin cambios",BESideCaption(),n);
   else csmPanelStatus=StringFormat("BE %s: %d ex / %d ad / %d ig / %d no sup / %d fr / %d otros",
                                  BESideCaption(),exact,adapted,same,notCrossed,frozen,unchanged+failed);
   if(!complete)csmPanelStatus+=" | alcance sin verificar";
   PrintFormat("CSM BE %s: exactos=%d adaptados=%d iguales=%d no superado=%d sin mejora=%d freeze=%d rechazados/no verificados=%d",
               BESideCaption(),exact,adapted,same,notCrossed,unchanged,frozen,failed);
}
// Keep the outcome attached to the original ticket throughout this Apply.
struct TPApplyPlan
{
   int decision,state; // state: 0 candidate, 1 verified, 2 excluded
   double sl,level,net;
};
bool RefreshTPRow(PositionRow &row,const int direction)
{
   PositionRow fresh;
   if(!ReadManagedProtection(row.id,direction,fresh) || fresh.identifier!=row.identifier ||
      !SameBrokerVolume(fresh.vol,row.vol))return false;
   ResetLastError();
   double open=PositionGetDouble(POSITION_PRICE_OPEN);
   row.stop=fresh.stop;row.target=fresh.target;
   row.swap=PositionGetDouble(POSITION_SWAP);
   return GetLastError()==0 && MathAbs(open-row.open)<=_Point*1e-6 && row.costKnown && MathIsValidNumber(row.swap);
}
// Pure candidate calculation shared with the live read-only panel snapshot.
int EvaluateTPRow(const PositionRow &row,const int direction,const double wanted,
                  const MqlTick &q,const BrokerRules &b,TPApplyPlan &plan)
{
   plan.sl=row.stop;
   int decision=ResolvePositionTarget(direction,q,b,wanted,row.stop,row.target,plan.level);
   if(decision<1 || decision>3) return decision;
   plan.net=PositionProfitAtLevel(row,plan.level,direction);
   if(plan.net==EMPTY_VALUE) return -1;
   return decision;
}
void ExcludeTPPlan(TPApplyPlan &plan,const int decision,int &blocked,int &skipped,int &unknown)
{
   plan.state=2;plan.decision=decision;
   if(decision==4) blocked++;
   else if(decision<0) unknown++;
   else skipped++;
}
// Use one quote for the entire executable subset. A previous match or
// successful request can become frozen or require a different target.
// In that case stop the batch without retrying an earlier ticket.
bool RevalidateTPBasket(PositionRow &rows[],TPApplyPlan &plans[],const int direction,const double wanted,
                        double &total,int &blocked,int &skipped,int &unknown)
{
   if(!TradePermissionsAllowed())return false;
   // Even excluded rows contribute to the requested net. Rebuild the
   // complete selection and opening fees before relying on either total.
   PositionRow current[];
   int count=CollectManagedPositionsForSide(current,direction);
   if(count!=ArraySize(rows))return false;
   for(int i=0;i<count;i++)
   {
      if(current[i].id!=rows[i].id || current[i].identifier!=rows[i].identifier ||
         !SameBrokerVolume(current[i].vol,rows[i].vol) || MathAbs(current[i].open-rows[i].open)>_Point*1e-6)return false;
      rows[i]=current[i];
      if(!RefreshTPRow(rows[i],direction))return false;
      if(plans[i].state==1 && MathAbs(rows[i].target-plans[i].level)>_Point*1e-6)return false;
   }
   BrokerRules b;MqlTick q;
   if(!ReadBrokerRules(b) || !SymbolInfoTick(_Symbol,q) || !ValidBrokerQuote(q))return false;
   double requested=ProfitAtPriceLevel(rows,wanted,direction);
   if(requested==EMPTY_VALUE || requested<=0)return false;
   ProfitTotal profit={};
   for(int i=0;i<ArraySize(rows);i++)
   {
      if(plans[i].state==2)continue;
      int decision=EvaluateTPRow(rows[i],direction,wanted,q,b,plans[i]);
      if(plans[i].state==1 && decision!=3)return false;
      if(decision<0){ExcludeTPPlan(plans[i],decision,blocked,skipped,unknown);return false;}
      if(decision<1 || decision>3){ExcludeTPPlan(plans[i],decision,blocked,skipped,unknown);continue;}
      plans[i].decision=decision;
      profit.Add(rows[i],plans[i].net);
   }
   total=profit.Net();
   return MathIsValidNumber(total) && total>0;
}
int NextTPTicket(const TPApplyPlan &plans[])
{
   int best=-1;
   for(int i=0;i<ArraySize(plans);i++)
      if(plans[i].state==0 && (best<0 || plans[i].net>plans[best].net))best=i;
   return best;
}
// Read-only view of the current scope. Exact coverage is distinct from
// broker-valid participation (an equal but frozen ticket cannot fund a TP plan).
struct ManagementPreview
{
   // As in the collector, a negative total means the scope is unverified.
   int total,exact,adapted,valid,changes,frozen,invalid,unknown;
   double subset,requested;
   bool active,known,permitted,canApply,improvementsOnly;
};
void BuildManagementPreview(PositionRow &rows[],const int count,const bool active,const bool isTP,
                            const int direction,const double wanted,const MqlTick &q,
                            const BrokerRules &b,const bool rulesKnown,const bool permitted,
                            ManagementPreview &view)
{
   ZeroMemory(view);
   view.active=active;
   view.total=!active?0:count==ArraySize(rows)?count:-1;
   view.subset=EMPTY_VALUE;view.requested=EMPTY_VALUE;
   view.permitted=permitted;
   // Incomplete scope permits only ticket-specific protection, never a TP basket.
   if(!active || (isTP && view.total<0) || ArraySize(rows)==0 || !MathIsValidNumber(wanted) || wanted<=0 || !rulesKnown) return;
   view.improvementsOnly=!isTP && BEImprovementsOnly(rows,count);
   bool quoteKnown=ValidBrokerQuote(q);
   if(isTP)view.requested=ProfitAtPriceLevel(rows,wanted,direction);
   ProfitTotal profit={};
   bool unknownProfit=false;
   for(int i=0;i<ArraySize(rows);i++)
   {
      if(rows[i].stop==EMPTY_VALUE || rows[i].target==EMPTY_VALUE)
      {view.unknown++;unknownProfit=true;continue;}
      double old=isTP?rows[i].target:rows[i].stop;
      bool exact=old>0 && OnBrokerGrid(old,b) && !PriceChanged(old,wanted,b);
      if(exact) view.exact++;
      if(!quoteKnown || !permitted){view.unknown++;continue;}
      double level=0,net=0;
      int decision=0;
      if(isTP)
      {
         TPApplyPlan plan;
         decision=EvaluateTPRow(rows[i],direction,wanted,q,b,plan);
         if(decision>=1 && decision<=3){level=plan.level;net=plan.net;}
      }
      else
      {
         decision=ResolveManualBE(direction,q,b,wanted,rows[i].stop,rows[i].target,level);
         // Match the stop restriction enforced at Apply.
         if(view.improvementsOnly && (decision==1 || decision==2) && !GuardianStopReduces(direction,rows[i].stop,level))
            decision=0;
      }
      if(decision>=1 && decision<=3)
      {
         view.valid++;
         if(decision==3 && !exact) view.adapted++;
         if(decision==1 || decision==2) view.changes++;
         if(isTP) profit.Add(rows[i],net);
      }
      else if(decision==4) view.frozen++;
      else if(decision<0){view.unknown++;unknownProfit=true;}
      else view.invalid++;
   }
   double sum=profit.Net();
   view.known=quoteKnown && permitted && (!isTP || (view.requested!=EMPTY_VALUE && !unknownProfit && MathIsValidNumber(sum)));
   if(isTP && view.known && view.valid>0) view.subset=sum;
   view.canApply=view.known && view.changes>0 &&
                 (!isTP || (view.requested>0 && view.subset!=EMPTY_VALUE && view.subset>0));
}
void ApplyTakeProfitTargets()
{
   if(!takeProfitShown || takeProfitPrice<=0){csmPanelStatus="Selecciona TP valido";return;}
   if(!TradePermissionsAllowed()){csmPanelStatus="TP: trading no permitido";return;}
   string scope=CurrentPanelScope();
   PositionRow rows[];
   int n=CollectManagedPositionsForSide(rows,takeProfitSide);
   if(n<0){csmPanelStatus="TP: alcance sin verificar";return;}
   if(n==0){csmPanelStatus="TP: no hay posiciones elegibles";return;}
   double wanted=takeProfitPrice;
   int direction=takeProfitSide;
   double requested=ProfitAtPriceLevel(rows,wanted,direction);
   if(requested==EMPTY_VALUE || requested<=0)
   {csmPanelStatus="TP: proyeccion neta no positiva o desconocida";return;}
   TPApplyPlan plans[];
   if(ArrayResize(plans,n)!=n){csmPanelStatus="TP: grupo modificable no rentable o desconocido";return;}
   for(int i=0;i<n;i++){plans[i].state=0;plans[i].decision=0;}
   int exact=0,adapted=0,same=0,blocked=0,skipped=0,unknown=0,rejected=0,unverified=0,halted=0;
   double total=0;
   if(!RevalidateTPBasket(rows,plans,direction,wanted,total,blocked,skipped,unknown))
   {
      csmPanelStatus="TP: grupo modificable no rentable o desconocido";
      PrintFormat("CSM TP preflight: alcance %.2f, subconjunto %.2f, freeze=%d omitidos=%d desconocidos=%d",requested,total,blocked,skipped,unknown);
      return;
   }
   // Confirm profitable contributors before negative ones, reducing the chance
   // of applying a loss target before the profitable part is verified.
   for(int step=0;step<n;step++)
   {
      if(!RevalidateTPBasket(rows,plans,direction,wanted,total,blocked,skipped,unknown))break;
      int candidate=NextTPTicket(plans);
      if(candidate<0 || !UnchangedProtection(rows[candidate],direction))break;
      if(!RevalidateTPBasket(rows,plans,direction,wanted,total,blocked,skipped,unknown))break;
      // Ranking can change along with costs. Use the last verified nets.
      int i=NextTPTicket(plans);
      if(i<0 || scope!=CurrentPanelScope())break;
      int decision=plans[i].decision;
      if(decision==3){plans[i].state=1;same++;continue;}
      // Never replace a counterpart protection changed after the last snapshot.
      if(!TradePermissionsAllowed() || !UnchangedProtection(rows[i],direction))
      {ExcludeTPPlan(plans[i],0,blocked,skipped,unknown);continue;}
      if(!trade.PositionModify(rows[i].id,plans[i].sl,plans[i].level) || !TradeResultCompleted())
      {
         uint retcode=trade.ResultRetcode();
         PrintFormat("CSM TP #%I64u: %s",rows[i].id,trade.ResultRetcodeDescription());
         plans[i].state=2;
         if(retcode==TRADE_RETCODE_FROZEN) blocked++;
         else if(retcode==0 || retcode==TRADE_RETCODE_TIMEOUT || retcode==TRADE_RETCODE_CONNECTION ||
                 retcode==TRADE_RETCODE_PLACED)
         {unverified++;break;}
         else rejected++;
         continue;
      }
      if(!RefreshTPRow(rows[i],direction) ||
         MathAbs(rows[i].stop-plans[i].sl)>_Point*1e-6 ||
         MathAbs(rows[i].target-plans[i].level)>_Point*1e-6)
      {plans[i].state=2;unverified++;break;}
      plans[i].state=1;
      if(decision==1) exact++;else adapted++;
   }
   for(int i=0;i<n;i++) if(plans[i].state==0) halted++;
   int covered=exact+adapted+same;
   csmPanelStatus=StringFormat("TP %s %d/%d | fr %d | otros %d%s",TPSideCaption(),covered,n,blocked,
                               skipped+unknown+rejected+unverified+halted,covered==n?"":" | revisar");
   PrintFormat("CSM TP %s: exactos=%d adaptados=%d iguales=%d freeze=%d omitidos=%d desconocidos=%d rechazados=%d no verificados=%d detenidos=%d; no atomico",
               TPSideCaption(),exact,adapted,same,blocked,skipped,unknown,rejected,unverified,halted);
}
// Prior order and deal IDs distinguish a new close from earlier exits
// within the same broker second. An order can be visible before its deals.
struct PriorClose
{
   ulong order,deal;
};
bool CaptureSelectedCloses(PriorClose &prior[])
{
   ResetLastError();
   int orders=HistoryOrdersTotal(),deals=HistoryDealsTotal();
   if(GetLastError()!=0 || orders<0 || deals<=0 || orders>INT_MAX-deals || ArrayResize(prior,orders+deals)!=orders+deals)return false;
   BrokerTickets priorOrders,priorDeals;
   for(int i=0;i<orders;i++)
   {
      prior[i].order=HistoryOrderGetTicket(i);prior[i].deal=0;
      if(!priorOrders.Add(prior[i].order))return false;
   }
   for(int i=0;i<deals;i++)
   {
      ulong deal=HistoryDealGetTicket(i);
      long order=0;
      if(!priorDeals.Add(deal) || !HistoryDealGetInteger(deal,DEAL_ORDER,order))return false;
      prior[orders+i].order=(ulong)order;prior[orders+i].deal=deal;
   }
   return HistoryOrdersTotal()==orders && HistoryDealsTotal()==deals && GetLastError()==0 &&
      priorOrders.Distinct() && priorDeals.Distinct();
}
// ResultDeal identifies only one fill. A profit target needs the complete
// order before the next ticket can be sized against the realized net.
bool VerifiedCloseNet(const PositionRow &row,const PriorClose &prior[],const long brokerStart,
                      const double requested,ProfitTotal &total,BrokerTickets &paidOrders,BrokerTickets &paidDeals)
{
   ulong order=trade.ResultOrder(),result=trade.ResultDeal(),identifier=row.identifier;
   if(!identifier || !row.costKnown || row.vol<=0 || brokerStart<=0 || trade.ResultRetcode()!=TRADE_RETCODE_DONE)return false;
   if(!order && result)
   {
      ResetLastError();
      if(!HistoryDealSelect(result))return false;
      order=(ulong)HistoryDealGetInteger(result,DEAL_ORDER);
      if(GetLastError()!=0)return false;
   }
   for(int j=0;j<ArraySize(prior);j++)if(prior[j].order==order)return false;
   ResetLastError();
   if(!paidOrders.Add(order) || !paidOrders.Distinct() || !HistorySelectByPosition(identifier) || GetLastError()!=0)return false;
   long setup=HistoryOrderGetInteger(order,ORDER_TIME_SETUP_MSC);
   if(setup/1000<brokerStart || HistoryOrderGetInteger(order,ORDER_STATE)!=ORDER_STATE_FILLED)return false;
   int count=HistoryDealsTotal();
   double filled=0,correction=0;
   bool found=result==0;
   BrokerTickets received;
   for(int i=0;i<count;i++)
   {
      ulong deal=HistoryDealGetTicket(i);
      long linked=0,type=0;
      if(!received.Add(deal) || !HistoryDealGetInteger(deal,DEAL_ORDER,linked))return false;
      if((ulong)linked!=order)continue;
      if(!paidDeals.Add(deal))return false;
      for(int j=0;j<ArraySize(prior);j++)if(prior[j].deal==deal)return false;
      if(HistoryDealGetInteger(deal,DEAL_TIME_MSC)<setup || (ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID)!=identifier ||
         HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol || HistoryDealGetInteger(deal,DEAL_ENTRY)!=DEAL_ENTRY_OUT ||
         !HistoryDealGetInteger(deal,DEAL_TYPE,type) || type!=(tradeSide>0?DEAL_TYPE_SELL:DEAL_TYPE_BUY))return false;
      double volume=0,profit=0,swap=0,commission=0,fee=0;
      if(!HistoryDealGetDouble(deal,DEAL_VOLUME,volume) || !MathIsValidNumber(volume) || volume<=0 ||
         !HistoryDealGetDouble(deal,DEAL_PROFIT,profit) || !HistoryDealGetDouble(deal,DEAL_SWAP,swap) ||
         !HistoryDealGetDouble(deal,DEAL_COMMISSION,commission) || !HistoryDealGetDouble(deal,DEAL_FEE,fee))return false;
      AddBrokerVolume(volume,filled,correction);
      total.Add(profit);total.Add(swap);total.Add(commission);total.Add(fee);
      if(deal==result)found=true;
   }
   if(HistoryDealsTotal()!=count || GetLastError()!=0 || !received.Distinct() || !paidDeals.Distinct() || !found || !SameBrokerVolume(filled,requested))return false;
   total.Add(row.cost*(filled/row.vol));
   return MathIsValidNumber(total.Net()) && MathIsValidNumber(total.magnitude);
}
// Compare the compensated difference once. A small net can come from much
// larger opposing components, so use their scale before cancellation.
int CompareCloseTarget(const ProfitTotal &profit,const double target)
{
   const double allowance=0.005;
   CompensatedSum difference=profit.balance;
   difference.Add(-target);
   double delta=difference.Value();
   double roundoff=0.5*DBL_EPSILON*(profit.magnitude+MathAbs(target)+allowance);
   if(MathAbs(delta)-allowance<=roundoff)return 0;
   return delta<0?-1:1;
}
double TargetCloseVolume(const PositionRow &row,const double target,const ProfitTotal &realized,const double minimum)
{
   ProfitTotal projected=realized;
   projected.AddFloating(row);
   if(CompareCloseTarget(projected,target)<=0)return row.vol;
   double remaining=target-realized.Net();
   double amount=RoundVolumeDown(row.vol*remaining/row.floatPL);
   if(row.vol-amount<minimum-1e-9)amount=RoundVolumeDown(row.vol-minimum);
   return amount>=minimum-1e-9?amount:0;
}
bool KnownCloseProjection(const PositionRow &row)
{
   return row.costKnown && row.floatPL!=EMPTY_VALUE && MathIsValidNumber(row.floatPL) && MathIsValidNumber(row.vol) && row.vol>0;
}
bool SelectClosePosition(const PositionRow &row)
{
   ResetLastError();
   return PositionSelectByTicket(row.id) && SelectedManagedSide()==tradeSide &&
      row.identifier!=0 && (ulong)PositionGetInteger(POSITION_IDENTIFIER)==row.identifier && GetLastError()==0;
}
bool RefreshCloseProjection(PositionRow &row,PriorClose &prior[],const bool capture)
{
   // Remember exactly the history that supported this projection. A
   // second selection could already omit a previously counted exit.
   ResetLastError();
   if(!KnownCloseProjection(row) || !row.identifier || !HistorySelectByPosition(row.identifier) || GetLastError()!=0 ||
      !OpeningCostFromSelection(row.identifier,tradeSide>0,row.vol,row.cost) ||
      (capture && !CaptureSelectedCloses(prior)) || !SelectClosePosition(row) ||
      !SameBrokerVolume(PositionGetDouble(POSITION_VOLUME),row.vol) || GetLastError()!=0)return false;
   ResetLastError();
   row.swap=PositionGetDouble(POSITION_SWAP);
   row.gross=PositionGetDouble(POSITION_PROFIT);
   if(GetLastError()!=0)return false;
   row.floatPL=PositionNet(row.gross,row.swap,row.cost);
   return KnownCloseProjection(row);
}
// Grupo preserves the selected worst-first order. Check the same lot steps
// before closing a loss that the planned profitable exits cannot cover.
bool CanRealizeProfit(const PositionRow &rows[],const double target,const double minimum,
                      const int start,const ProfitTotal &executed,const bool recheck)
{
   ProfitTotal projected=executed;
   for(int i=start;i<ArraySize(rows) && CompareCloseTarget(projected,target)<0;i++)
   {
      PositionRow row=rows[i];
      if(!KnownCloseProjection(row))return false;
      if(recheck && i>start)
      {
         PriorClose unused[];
         if(!RefreshCloseProjection(row,unused,false))return false;
      }
      double amount=TargetCloseVolume(row,target,projected,minimum);
      if(amount<=0)break;
      projected.AddFloating(row,amount/row.vol);
   }
   return MathIsValidNumber(projected.Net()) && projected.Net()>MathMax(0,executed.Net());
}
// Confirm the original ticket/position pairs even if the terminal
// enumerates them in a different order. Only the deadline arms a prompt.
struct CloseTarget {ulong ticket,identifier;};
bool ConfirmCloseScope(const PositionRow &rows[],const string scope)
{
   static CloseTarget armed[];
   static string accountScope="";
   static int side=0;
   static bool group=false;
   int count=ArraySize(rows);
   bool confirming=closeConfirmationDeadline>GetTickCount64();
   closeConfirmationDeadline=0;
   if(count==0){csmPanelStatus="No hay posiciones elegibles";return false;}
   bool matches=accountScope==scope && side==tradeSide && group==groupMode && ArraySize(armed)==count;
   for(int i=0;i<count;i++)
   {
      if(!rows[i].identifier){csmPanelStatus="Posicion sin identificar: revisa el alcance";return false;}
      for(int j=0;j<i;j++)
         if(rows[i].id==rows[j].id){csmPanelStatus="Revisa las posiciones";return false;}
      if(confirming && matches)
      {
         matches=false;
         for(int j=0;j<count;j++)
            if(armed[j].ticket==rows[i].id && armed[j].identifier==rows[i].identifier)
            {matches=true;break;}
      }
   }
   if(confirming)
   {
      if(!matches)csmPanelStatus="Posiciones cambiadas: revisa y vuelve a confirmar";
      return matches;
   }
   if(ArrayResize(armed,count)!=count)return false;
   for(int i=0;i<count;i++){armed[i].ticket=rows[i].id;armed[i].identifier=rows[i].identifier;}
   accountScope=scope;side=tradeSide;group=groupMode;
   closeConfirmationDeadline=GetTickCount64()+4000;
   return false;
}
// A percentage is set from the original selection, including contributors
// that may never need an exit. Match the outstanding holdings after each
// receipt. Quotes may move, but a different basis requires a new decision.
bool RefreshCloseScope(PositionRow &rows[],const int start)
{
   PositionRow current[];
   int count=CollectManagedPositions(current);
   if(count<0)return false;
   int remaining=0;
   for(int i=0;i<ArraySize(rows);i++)
   {
      if(rows[i].vol==0)continue;
      int j=0;
      while(j<count && current[j].id!=rows[i].id)j++;
      if(j==count || current[j].identifier!=rows[i].identifier || !SameBrokerVolume(current[j].vol,rows[i].vol))return false;
      if(percentTargetMode && (!KnownCloseProjection(current[j]) || current[j].open!=rows[i].open ||
         current[j].cost!=rows[i].cost || current[j].swap!=rows[i].swap))return false;
      if(i>=start)rows[i]=current[j];
      remaining++;
   }
   return remaining==count;
}
void CloseManagedPositions(bool all)
{
   if(!TradePermissionsAllowed()){closeConfirmationDeadline=0;csmPanelStatus="Cierre: trading no permitido";return;}
   PositionRow rows[];
   string scope=CurrentPanelScope();
   int n=CollectManagedPositions(rows);
   if(n<0 && !all){csmPanelStatus="Flotante sin verificar: revisa posiciones";return;}
   if(all && n<0 && ArraySize(rows)==0)
   {closeConfirmationDeadline=0;csmPanelStatus="Cierre: alcance sin verificar";return;}
   if(all)n=ArraySize(rows);
   if(all && !ConfirmCloseScope(rows,scope))return;
   ProfitTotal executed={};
   double min=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),target=0;
   if(!all)
   {
      ProfitTotal available={};
      for(int i=0;i<n;i++)
      {
         // A percentage depends on the entire basket, even if a single
         // position could cover the resulting amount.
         if(rows[i].gross==EMPTY_VALUE || rows[i].swap==EMPTY_VALUE ||
            (percentTargetMode && !KnownCloseProjection(rows[i])))
         {csmPanelStatus="Flotante sin verificar: revisa costes";return;}
         available.AddFloating(rows[i]);
      }
      double floating=available.Net(),amount=PanelInputNumber("amount");
      target=percentTargetMode?floating*amount/100:amount;
      if(n==0 || !MathIsValidNumber(floating) || !MathIsValidNumber(target) || target<=0 ||
         target>floating+0.000001 || (percentTargetMode && amount>100))
      {csmPanelStatus="Selecciona posiciones y un monto valido";return;}
      if(!CanRealizeProfit(rows,target,min,0,executed,false))
      {csmPanelStatus="Sin ganancia verificable: revisa monto, lote y costes";return;}
   }
   int changes=0, failures=0;
   BrokerTickets paidOrders,paidDeals;
   bool incomplete=false;
   for(int i=0;i<n;i++)
   {
      if(!all && CompareCloseTarget(executed,target)>=0) break;
      // A verified close can leave a shortfall after the original plan
      // stopped. Check the new participant before sizing any further exit.
      // A target needs verifiable proceeds. Explicit closes remain
      // available even if the broker cannot supply a history boundary.
      if(!all && (i>0 || percentTargetMode) && !RefreshCloseScope(rows,i))
      {csmPanelStatus=StringFormat("Neto %.2f | objetivo pendiente | revisa posiciones y costes",executed.Net());return;}
      PriorClose prior[];
      double cost=rows[i].cost,swap=rows[i].swap;
      bool known=RefreshCloseProjection(rows[i],prior,true);
      if(!all && percentTargetMode && (cost!=rows[i].cost || swap!=rows[i].swap))known=false;
      if(!all && (!known || (rows[i].floatPL<=0 && !CanRealizeProfit(rows,target,min,i,executed,true))))
      {csmPanelStatus=StringFormat("Neto %.2f | objetivo pendiente | revisa posiciones y costes",executed.Net());return;}
      // Checking contributors may have selected another position.
      if(!TradePermissionsAllowed() || scope!=CurrentPanelScope() || !SelectClosePosition(rows[i]))
      {failures++;if(!all)break;continue;}
      ResetLastError();
      double vol=PositionGetDouble(POSITION_VOLUME);
      if(GetLastError()!=0 || !MathIsValidNumber(vol) || vol<=0)
      {failures++;if(!all)break;continue;}
      if(!SameBrokerVolume(vol,rows[i].vol))
      {
         if(!all)break;
         known=false;
      }
      double amount=all?vol:TargetCloseVolume(rows[i],target,executed,min);
      if(amount<=0)break;
      bool full=amount>=vol-1e-9;
      if(!full && AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      {csmPanelStatus="El cierre parcial de esta version requiere cuenta hedging";return;}
      long brokerStart=(long)TimeCurrent();
      bool sent=full?trade.PositionClose(rows[i].id):trade.PositionClosePartial(rows[i].id,amount);
      ProfitTotal net={};
      if(!sent || !known || !VerifiedCloseNet(rows[i],prior,brokerStart,amount,net,paidOrders,paidDeals))
      {
         incomplete=true;
         if(!all) break;
         continue;
      }
      if(!all)
      {
         rows[i].vol=full?0:NormalizeDouble(vol-amount,8);
         if(!full)rows[i].cost*=rows[i].vol/vol;
      }
      executed.Merge(net);
      changes++;
   }
   if(incomplete){csmPanelStatus="ALERTA: neto sin confirmar; revisa historial";return;}
   int remaining=CollectManagedPositions(rows);
   if(!all && CompareCloseTarget(executed,target)<0)
   {csmPanelStatus=StringFormat("Neto %.2f | objetivo pendiente | revisa monto y lote",executed.Net());return;}
   if(remaining<0){csmPanelStatus=StringFormat("Neto %.2f | abiertas sin verificar",executed.Net());return;}
   csmPanelStatus=StringFormat("Neto %.2f | cierres %d | abiertas %d | incidencias %d",executed.Net(),changes,remaining,failures);
}
// Read opening deals from the stable position identifier, not from today's SL.
// The opening order must be terminal; never trail a partially filled live order
// with a distance which might change when the rest fills.
int RecoverInitialRisk(const ulong identifier,const int direction,const double currentVolume,
                       const double currentEntry,double &entry,double &distance)
{
   entry=0;distance=0;
   ResetLastError();
   if(!identifier || !HistorySelectByPosition(identifier) || GetLastError()!=0) return -1;
   long orderState=0;
   if(!HistoryOrderGetInteger(identifier,ORDER_STATE,orderState) ||
      (orderState!=ORDER_STATE_FILLED && orderState!=ORDER_STATE_CANCELED && orderState!=ORDER_STATE_EXPIRED)) return -1;
   BrokerTickets selected;
   PositionVolumeBalance balance={};
   CompensatedSum weighted={};
   double initialSL=-1;
   ResetLastError();
   int count=HistoryDealsTotal();
   double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(tick<=0) return -1;
   for(int i=0;i<count;i++)
   {
      ulong deal=HistoryDealGetTicket(i);
      long type=0,kind=0;
      if(!selected.Add(deal) || !HistoryDealGetInteger(deal,DEAL_TYPE,type))return -1;
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL) continue;
      if((ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID)!=identifier ||
         HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol || !HistoryDealGetInteger(deal,DEAL_ENTRY,kind))return -1;
      double volume=HistoryDealGetDouble(deal,DEAL_VOLUME);
      if(!balance.Add(type,kind,direction>0,volume))return -1;
      if(kind!=DEAL_ENTRY_IN)continue;
      if((ulong)HistoryDealGetInteger(deal,DEAL_ORDER)!=identifier)return -1;
      double price=0,sl=0;
      if(!HistoryDealGetDouble(deal,DEAL_PRICE,price) || !HistoryDealGetDouble(deal,DEAL_SL,sl) ||
         !MathIsValidNumber(price) || price<=0 || !MathIsValidNumber(sl) || sl<0) return -1;
      if(initialSL>=0 && MathAbs(sl-initialSL)>tick*1e-6) return -1;
      initialSL=sl;weighted.Add(price*volume);
   }
   if(HistoryDealsTotal()!=count || GetLastError()!=0 || !selected.Distinct() || !balance.Matches(currentVolume))return -1;
   entry=weighted.Value()/balance.entered.Value();
   if(!MathIsValidNumber(entry) || MathAbs(entry-currentEntry)>tick+1e-9) return -1;
   if(initialSL==0) return 0;
   distance=direction*(entry-initialSL);
   if(!MathIsValidNumber(distance) || distance<=0) return -1;
   return 1;
}
int GetInitialRisk(const ulong ticket,const ulong identifier,const int direction,const double volume,
                   const double currentEntry,double &entry,double &distance)
{
   int key=-1;
   for(int i=0;i<ArraySize(initialRiskCache);i++)
      if(initialRiskCache[i].identifier==identifier){key=i;break;}
   ulong now=GetTickCount64();
   if(key<0)
   {
      key=ArraySize(initialRiskCache);
      ArrayResize(initialRiskCache,key+1);
      initialRiskCache[key].identifier=identifier;
      initialRiskCache[key].checked=0;
      initialRiskCache[key].volume=-1;initialRiskCache[key].state=-1;
   }
   initialRiskCache[key].lastSeen=now;
   // A verified terminal opening order cannot gain another fill. Preserve its
   // original risk through partial closes; refresh only if volume grows or
   // opening price changes, or when previously incomplete history can recover.
   bool changed=initialRiskCache[key].volume<0 || initialRiskCache[key].ticket!=ticket ||
                initialRiskCache[key].direction!=direction || volume>initialRiskCache[key].volume+1e-8 ||
                (initialRiskCache[key].state>=0 && MathAbs(initialRiskCache[key].entry-currentEntry)>_Point);
   if(changed || (initialRiskCache[key].state<0 && now-initialRiskCache[key].checked>=5000))
   {
      double origin=0,gap=0;
      int state=RecoverInitialRisk(identifier,direction,volume,currentEntry,origin,gap);
      bool newlyUnknown=state<0 && (initialRiskCache[key].volume<0 || initialRiskCache[key].state>=0);
      initialRiskCache[key].ticket=ticket;initialRiskCache[key].direction=direction;
      initialRiskCache[key].checked=now;
      initialRiskCache[key].entry=origin;initialRiskCache[key].distance=gap;
      initialRiskCache[key].state=state;
      if(newlyUnknown) PrintFormat("CSM trailing #%I64u: SL inicial no verificable",identifier);
   }
   initialRiskCache[key].volume=volume;
   entry=initialRiskCache[key].entry;distance=initialRiskCache[key].distance;
   return initialRiskCache[key].state;
}
// Bound the per-ticket arrays during long scalping sessions. No history scan.
void PruneTrailingState()
{
   ulong now=GetTickCount64();
   if(now-lastTrailingPrune<5000) return;
   lastTrailingPrune=now;
   for(int i=ArraySize(initialRiskCache)-1;i>=0;i--)
      if(now-initialRiskCache[i].lastSeen>60000) ArrayRemove(initialRiskCache,i,1);
   for(int i=ArraySize(trailingPositions)-1;i>=0;i--)
      if(!SelectManagedTicket(trailingPositions[i].ticket))ArrayRemove(trailingPositions,i,1);
}
void UpdateTrailingStops()
{
   trailingNoSL=0;trailingUnknown=0;
   if(!TradePermissionsAllowed() || trailingMode!=1) return;
   PruneTrailingState();
   MqlTick quote;
   if(!SymbolInfoTick(_Symbol,quote) || !ValidBrokerQuote(quote)) return;
   // Trailing applies to every eligible ticket independently of groupMode or tradeSide.
   LiveInventory live;int sides[];
   ReadManagedInventory(live,sides);
   for(int i=0;i<ArraySize(sides);i++)
   {
      int direction=sides[i];
      if(!direction)continue;
      ulong ticket=live.positions[i],identifier=live.identifiers[i];
      ResetLastError();
      if(direction==MANAGED_SIDE_UNKNOWN || !PositionSelectByTicket(ticket) || SelectedManagedSide()!=direction ||
         (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=identifier || GetLastError()!=0)
      {trailingUnknown++;continue;}
      double market=direction>0?quote.bid:quote.ask;
      double volume=PositionGetDouble(POSITION_VOLUME),currentEntry=PositionGetDouble(POSITION_PRICE_OPEN);
      if(GetLastError()!=0 || !identifier || !MathIsValidNumber(volume) || volume<=0 ||
         !MathIsValidNumber(currentEntry) || currentEntry<=0){trailingUnknown++;continue;}
      double entry=0,distance=0;
      int initial=GetInitialRisk(ticket,identifier,direction,volume,currentEntry,entry,distance);
      if(initial==0){trailingNoSL++;continue;}
      if(initial<0){trailingUnknown++;continue;}
      int key=0;
      while(key<ArraySize(trailingPositions) && trailingPositions[key].ticket!=ticket)key++;
      bool added=key==ArraySize(trailingPositions);
      if(added && ArrayResize(trailingPositions,key+1)!=key+1){trailingUnknown++;continue;}
      if(added || trailingPositions[key].identifier!=identifier || trailingPositions[key].direction!=direction)
      {
         trailingPositions[key].ticket=ticket;trailingPositions[key].identifier=identifier;
         trailingPositions[key].direction=direction;trailingPositions[key].retryAfter=0;
         trailingPositions[key].best=market;
      }
      if(direction*(market-trailingPositions[key].best)>0)trailingPositions[key].best=market;
      double gain=direction*(trailingPositions[key].best-entry);
      if(gain+_Point*1e-7<distance) continue;
      double level=trailingPositions[key].best-direction*distance;
      if(level<=0) continue;
      // No exact retreat and no adapted retreat; the fresh ticket decides.
      // A rejected/frozen server response must not produce a 250ms retry storm.
      if(GetTickCount64()<trailingPositions[key].retryAfter) continue;
      int outcome=ApplyResolvedStop(ticket,level,false,direction,false,identifier);
      if(outcome<0 || outcome==4) trailingPositions[key].retryAfter=GetTickCount64()+3000;
   }
}
