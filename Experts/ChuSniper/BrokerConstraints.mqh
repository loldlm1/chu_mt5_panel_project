// Current broker limits. Freeze is a modification constraint, not an entry gap.
struct BrokerRules
{
   double tick,point,stopGap,freezeGap,minVolume,maxVolume,stepVolume,limitVolume;
   long orderModes,tradeMode,execution,filling;
};
bool ReadBrokerRules(BrokerRules &b)
{
   long stops=0,freeze=0;
   if(!SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE,b.tick) ||
      !SymbolInfoDouble(_Symbol,SYMBOL_POINT,b.point) ||
      !SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL,stops) ||
      !SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL,freeze) ||
      !SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN,b.minVolume) ||
      !SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX,b.maxVolume) ||
      !SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP,b.stepVolume) ||
      !SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_LIMIT,b.limitVolume) ||
      !SymbolInfoInteger(_Symbol,SYMBOL_ORDER_MODE,b.orderModes) ||
      !SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE,b.tradeMode) ||
      !SymbolInfoInteger(_Symbol,SYMBOL_TRADE_EXEMODE,b.execution) ||
      !SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE,b.filling)) return false;
   if(!MathIsValidNumber(b.tick) || !MathIsValidNumber(b.point) ||
      !MathIsValidNumber(b.minVolume) || !MathIsValidNumber(b.maxVolume) ||
      !MathIsValidNumber(b.stepVolume) || !MathIsValidNumber(b.limitVolume) ||
      b.tick<=0 || b.point<=0 || stops<0 || freeze<0 || b.minVolume<=0 ||
      b.maxVolume<b.minVolume || b.stepVolume<=0 || b.limitVolume<0) return false;
   b.stopGap=MathMax(b.tick,stops*b.point);
   b.freezeGap=freeze*b.point;
   return true;
}
bool ValidBrokerQuote(const MqlTick &q)
{
   return MathIsValidNumber(q.bid) && MathIsValidNumber(q.ask) &&
          q.bid>0 && q.ask>=q.bid && q.time_msc>0;
}
double BrokerGrid(const double price,const BrokerRules &b,const int outward)
{
   double units=price/b.tick;
   double grid=outward>0?MathCeil(units-1e-9):MathFloor(units+1e-9);
   return NormalizeDouble(grid*b.tick,_Digits);
}
bool OnBrokerGrid(const double price,const BrokerRules &b)
{
   return MathIsValidNumber(price) && price>0 &&
          MathAbs(price-NormalizeDouble(MathRound(price/b.tick)*b.tick,_Digits))<=b.tick*1e-6;
}
bool PriceChanged(const double a,const double b,const BrokerRules &rules)
{
   return MathAbs(a-b)>rules.tick*1e-6;
}
bool BuyOrderType(const ENUM_ORDER_TYPE type)
{
   return type==ORDER_TYPE_BUY || type==ORDER_TYPE_BUY_LIMIT ||
          type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_STOP_LIMIT;
}
bool PendingEntryType(const ENUM_ORDER_TYPE type)
{
   return type==ORDER_TYPE_BUY_LIMIT || type==ORDER_TYPE_BUY_STOP ||
          type==ORDER_TYPE_SELL_LIMIT || type==ORDER_TYPE_SELL_STOP;
}
int PendingOutward(const ENUM_ORDER_TYPE type)
{
   return type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_SELL_LIMIT?1:-1;
}
bool EntryTypeAllowed(const ENUM_ORDER_TYPE type,const BrokerRules &b,const bool withSL=true,const bool withTP=true)
{
   bool buy=BuyOrderType(type);
   if(b.tradeMode!=SYMBOL_TRADE_MODE_FULL &&
      !(buy && b.tradeMode==SYMBOL_TRADE_MODE_LONGONLY) &&
      !(!buy && b.tradeMode==SYMBOL_TRADE_MODE_SHORTONLY)) return false;
   if((withSL && (b.orderModes&SYMBOL_ORDER_SL)==0) || (withTP && (b.orderModes&SYMBOL_ORDER_TP)==0)) return false;
   long required=SYMBOL_ORDER_MARKET;
   if(type==ORDER_TYPE_BUY_LIMIT || type==ORDER_TYPE_SELL_LIMIT) required=SYMBOL_ORDER_LIMIT;
   else if(type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_SELL_STOP) required=SYMBOL_ORDER_STOP;
   return (b.orderModes&required)!=0;
}
// Keep already valid prices locked. Adapt only invalid levels, rounding outward.
bool ConstrainEntryPlan(const int dir,const ENUM_ORDER_TYPE type,const MqlTick &q,
                        const BrokerRules &b,const bool ratioMode,const double ratio,
                        const bool rebuildRatio,double &entry,double &sl,double &tp,const bool intentionalNoSL=false)
{
   if(!ValidBrokerQuote(q) || !MathIsValidNumber(entry) || !MathIsValidNumber(sl) ||
      !MathIsValidNumber(tp) || entry<=0 || (intentionalNoSL?sl!=0:sl<=0) ||
      (intentionalNoSL && ratioMode?tp!=0:tp<=0) ||
      (ratioMode && (!MathIsValidNumber(ratio) || ratio<=0))) return false;
   bool pending=PendingEntryType(type);
   double opening=dir>0?q.ask:q.bid;
   if(pending)
   {
      int outward=PendingOutward(type);
      double original=entry;
      if(outward*(entry-opening)<b.stopGap-1e-9)
         entry=opening+outward*(b.stopGap+b.tick);
      entry=BrokerGrid(entry,b,outward);
      if(sl>0) sl+=entry-original;
      if(tp>0) tp+=entry-original;
   }
   else entry=NormalizeDouble(MathRound(opening/b.tick)*b.tick,_Digits);
   double reference=pending?entry:(dir>0?q.bid:q.ask);
   if(intentionalNoSL)
   {
      // Optional levels are intentional; zero must never be rounded into a price.
      if(!ratioMode)
      {
         if(tp<=0) return false;
         if(dir*(tp-reference)<b.stopGap-1e-9 || dir*(tp-entry)<b.tick-1e-9)
            tp=dir>0?MathMax(reference+b.stopGap+b.tick,entry+b.tick):
                     MathMin(reference-b.stopGap-b.tick,entry-b.tick);
         tp=BrokerGrid(tp,b,dir);
      }
      return OnBrokerGrid(entry,b) && sl==0 &&
             (ratioMode?tp==0:(OnBrokerGrid(tp,b) && dir*(tp-entry)>0 &&
              dir*(tp-reference)>=b.stopGap-1e-9)) &&
             (!pending || PendingOutward(type)*(entry-opening)>=b.stopGap-1e-9);
   }
   double requestedSL=sl;
   if(dir*(reference-sl)<b.stopGap-1e-9 || dir*(entry-sl)<b.tick-1e-9)
      sl=dir>0?MathMin(reference-b.stopGap-b.tick,entry-b.tick):
               MathMax(reference+b.stopGap+b.tick,entry+b.tick);
   sl=BrokerGrid(sl,b,-dir);
   if(ratioMode && (rebuildRatio || PriceChanged(sl,requestedSL,b)))
      tp=entry+dir*MathAbs(entry-sl)*ratio;
   if(dir*(tp-reference)<b.stopGap-1e-9 || dir*(tp-entry)<b.tick-1e-9)
      tp=dir>0?MathMax(reference+b.stopGap+b.tick,entry+b.tick):
               MathMin(reference-b.stopGap-b.tick,entry-b.tick);
   tp=BrokerGrid(tp,b,dir);
   return OnBrokerGrid(entry,b) && OnBrokerGrid(sl,b) && OnBrokerGrid(tp,b) &&
          dir*(entry-sl)>0 && dir*(tp-entry)>0 &&
          dir*(reference-sl)>=b.stopGap-1e-9 && dir*(tp-reference)>=b.stopGap-1e-9 &&
          (!pending || PendingOutward(type)*(entry-opening)>=b.stopGap-1e-9);
}
// Broker directional volume limit includes other EAs' and manual orders.
double RemainingDirectionalVolume(const int dir,const BrokerRules &b)
{
   if(b.limitVolume<=0) return b.maxVolume;
   double used=0;
   ResetLastError();
   int positions=PositionsTotal(),orders=OrdersTotal();
   LiveInventory live;
   if(!live.Start(positions,orders))return 0;
   for(int i=0;i<positions;i++)
   {
      ulong ticket=PositionGetTicket(i);
      if(!ticket || !live.Position(i,ticket,(ulong)PositionGetInteger(POSITION_IDENTIFIER)))return 0;
      string symbol=PositionGetString(POSITION_SYMBOL);
      if(symbol=="")return 0;
      if(symbol!=_Symbol)continue;
      long side=PositionGetInteger(POSITION_TYPE);
      if(side!=POSITION_TYPE_BUY && side!=POSITION_TYPE_SELL)return 0;
      if((side==POSITION_TYPE_BUY)!=(dir>0))continue;
      double volume=PositionGetDouble(POSITION_VOLUME);
      if(!MathIsValidNumber(volume) || volume<=0)return 0;
      used+=volume;
   }
   for(int i=0;i<orders;i++)
   {
      if(!live.Order(i,OrderGetTicket(i)))return 0;
      string symbol=OrderGetString(ORDER_SYMBOL);
      if(symbol=="")return 0;
      if(symbol!=_Symbol)continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(type!=ORDER_TYPE_BUY && type!=ORDER_TYPE_SELL && !PendingEntryType(type) &&
         type!=ORDER_TYPE_BUY_STOP_LIMIT && type!=ORDER_TYPE_SELL_STOP_LIMIT)return 0;
      if(BuyOrderType(type)!=(dir>0))continue;
      double volume=OrderGetDouble(ORDER_VOLUME_CURRENT);
      if(!MathIsValidNumber(volume) || volume<=0)return 0;
      used+=volume;
   }
   if(!live.Complete(PositionsTotal(),OrdersTotal()))return 0;
   for(int i=0;i<positions;i++)
      if(PositionGetTicket(i)!=live.positions[i] ||
         (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=live.identifiers[i])return 0;
   for(int i=0;i<orders;i++)if(OrderGetTicket(i)!=live.orders[i])return 0;
   if(positions!=PositionsTotal() || orders!=OrdersTotal() || GetLastError()!=0 || !MathIsValidNumber(used))return 0;
   return MathMax(0,MathMin(b.maxVolume,b.limitVolume-used));
}
bool SupportedTradingAccount()
{
   long mode=AccountInfoInteger(ACCOUNT_TRADE_MODE);
#ifdef CHU_JOURNAL_QA
   if(mode!=ACCOUNT_TRADE_MODE_DEMO || AccountInfoInteger(ACCOUNT_LOGIN)<=0)return false;
#endif
   return AccountInfoInteger(ACCOUNT_MARGIN_MODE)==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING &&
          (mode==ACCOUNT_TRADE_MODE_DEMO || mode==ACCOUNT_TRADE_MODE_REAL);
}
string AccountModeCaption()
{
   if(MQLInfoInteger(MQL_TESTER)) return "TESTER";
   long mode=AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(mode==ACCOUNT_TRADE_MODE_REAL) return "LIVE";
   if(mode==ACCOUNT_TRADE_MODE_DEMO) return "DEMO";
   return "CONTEST";
}
bool TradePermissionsAllowed()
{
   return SupportedTradingAccount() && MQLInfoInteger(MQL_TRADE_ALLOWED) &&
          AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) && AccountInfoInteger(ACCOUNT_TRADE_EXPERT) &&
          (MQLInfoInteger(MQL_TESTER) || TerminalInfoInteger(TERMINAL_TRADE_ALLOWED));
}
bool SelectEntryFilling(const ENUM_ORDER_TYPE type,const BrokerRules &b,ENUM_ORDER_TYPE_FILLING &filling)
{
   if(PendingEntryType(type)){filling=ORDER_FILLING_RETURN;return true;}
   if(b.execution==SYMBOL_TRADE_EXECUTION_INSTANT || b.execution==SYMBOL_TRADE_EXECUTION_REQUEST ||
      (b.filling&SYMBOL_FILLING_FOK)!=0){filling=ORDER_FILLING_FOK;return true;}
   if((b.filling&SYMBOL_FILLING_IOC)!=0){filling=ORDER_FILLING_IOC;return true;}
   if(b.execution!=SYMBOL_TRADE_EXECUTION_MARKET){filling=ORDER_FILLING_RETURN;return true;}
   return false;
}

// Modification rules are distinct from placement. A frozen existing level
// cannot be fixed merely by moving the requested new stop.
bool ExistingProtectionFrozen(const int dir,const double market,const double sl,
                              const double tp,const BrokerRules &b)
{
   if(b.freezeGap<=0) return false;
   return (sl>0 && dir*(market-sl)<=b.freezeGap+1e-9) ||
          (tp>0 && dir*(tp-market)<=b.freezeGap+1e-9);
}
bool CandidateStopValid(const int dir,const double market,const double sl,const BrokerRules &b)
{
   return OnBrokerGrid(sl,b) && dir*(market-sl)>=b.stopGap-1e-9 &&
          (b.freezeGap<=0 || dir*(market-sl)>b.freezeGap+1e-9);
}
// 0: no change possible, 1: exact, 2: adapted, 3: already equal, 4: frozen.
int ResolvePositionStop(const int dir,const MqlTick &q,const BrokerRules &b,
                        const double wanted,const double oldSL,const double oldTP,
                        const bool allowExactRetreat,double &level,const bool recognizeAdaptedEqual=false)
{
   if(!ValidBrokerQuote(q) || !MathIsValidNumber(wanted) || wanted<=0) return 0;
   double market=dir>0?q.bid:q.ask;
   level=NormalizeDouble(MathRound(wanted/b.tick)*b.tick,_Digits);
   if(oldSL>0 && MathAbs(oldSL-level)<=b.tick*1e-6) return 3;
   if(ExistingProtectionFrozen(dir,market,oldSL,oldTP,b)) return 4;
   // Preserving an existing TP is mandatory; never remove or adjust it as fallback.
   if(oldTP>0 && (!OnBrokerGrid(oldTP,b) || dir*(oldTP-market)<b.stopGap-1e-9)) return 0;
   bool exact=CandidateStopValid(dir,market,level,b);
   if(!exact)
   {
      double gap=MathMax(b.stopGap,b.freezeGap+b.tick);
      level=BrokerGrid(dir>0?MathMin(wanted,market-gap):MathMax(wanted,market+gap),b,-dir);
      if(!CandidateStopValid(dir,market,level,b)) return 0;
   }
   // Manual BE may recognize an already-matched adaptive target without
   // sending a request. Trailing keeps its original improvement-only result.
   if(recognizeAdaptedEqual && !exact && oldSL>0 && !PriceChanged(oldSL,level,b)) return 3;
   if(oldSL>0 && (!exact || !allowExactRetreat) && dir*(level-oldSL)<=b.tick*1e-6) return 0;
   return exact?1:2;
}

bool CandidateTargetValid(const int dir,const double market,const double tp,const BrokerRules &b)
{
   return OnBrokerGrid(tp,b) && dir*(tp-market)>=b.stopGap-1e-9 &&
          (b.freezeGap<=0 || dir*(tp-market)>b.freezeGap+1e-9);
}
// TP is the opposite geometry of a SL. No adaptation after reaching the target.
// 0 invalid, 1 exact, 2 adapted, 3 equal, 4 frozen, 5 reached.
int ResolvePositionTarget(const int dir,const MqlTick &q,const BrokerRules &b,
                          const double wanted,const double oldSL,const double oldTP,double &level)
{
   if(!ValidBrokerQuote(q) || !MathIsValidNumber(wanted) || wanted<=0) return 0;
   double market=dir>0?q.bid:q.ask;
   if(dir*(wanted-market)<=0) return 5;
   if((b.orderModes&SYMBOL_ORDER_TP)==0) return 0;
   if(ExistingProtectionFrozen(dir,market,oldSL,oldTP,b)) return 4;
   if(oldSL>0 && (!OnBrokerGrid(oldSL,b) || dir*(market-oldSL)<b.stopGap-1e-9)) return 0;
   level=BrokerGrid(wanted,b,dir);
   bool exact=CandidateTargetValid(dir,market,level,b);
   if(!exact)
   {
      double gap=MathMax(b.stopGap,b.freezeGap+b.tick);
      level=BrokerGrid(dir>0?MathMax(wanted,market+gap):MathMin(wanted,market-gap),b,dir);
      if(!CandidateTargetValid(dir,market,level,b)) return 0;
   }
   if(oldTP>0 && !PriceChanged(oldTP,level,b)) return 3;
   return PriceChanged(level,wanted,b)?2:1;
}
