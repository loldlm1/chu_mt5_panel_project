#ifndef CSM_JOURNAL_FACTS
#define CSM_JOURNAL_FACTS
#include "JournalStorage.mqh"
#include "LiveInventory.mqh"
// User settings are independent of trade permissions and licensing.
input group "SNIPER JOURNAL (optional)"
input bool JournalEnabled=false;
input string JournalOrigin=""; // HTTPS origin; add it to the terminal WebRequest allowlist
input string JournalPairingCode=""; // Single use; clear after successful pairing
input int JournalBrokerOffsetMinutes=10000; // Unknown unless explicitly confirmed
input datetime JournalOffsetFrom=0; // Broker-wall time, inclusive
input datetime JournalOffsetTo=0; // Broker-wall time, exclusive
string journalIdeaRoot="";

string JournalIdeaGet(const string kind,const ulong ticket)
{
   if(ticket==0 || journalIdeaRoot=="") return "";
   string value;
   if(!JournalReadText(journalIdeaRoot+kind+"-"+JournalUInt(ticket),value,128)) return "";
   if(StringFind(value,"g-")==0 && StringLen(value)==66)
   {
      for(int i=2;i<66;i++){ushort ch=StringGetCharacter(value,i);if(!((ch>=48 && ch<=57)||(ch>=97 && ch<=102)))return "";}
      return value;
   }
   if(StringFind(value,"idea-")!=0 || StringLen(value)>30) return "";
   for(int i=5;i<StringLen(value);i++) if(StringGetCharacter(value,i)<48 || StringGetCharacter(value,i)>57) return "";
   return value;
}
bool JournalIdeaPut(const string kind,const ulong ticket,const string idea)
{
   if(ticket==0 || idea=="" || journalIdeaRoot=="") return true;
   string old=JournalIdeaGet(kind,ticket);
   if(old!="") return old==idea; // immutable once assigned
   return JournalWriteText(journalIdeaRoot+kind+"-"+JournalUInt(ticket),idea);
}
string JournalPositionIdea(const ulong identifier)
{
   string idea=JournalIdeaGet("p",identifier);
   if(idea=="" && AccountInfoInteger(ACCOUNT_MARGIN_MODE)==ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      idea=JournalIdeaGet("o",identifier);
   return idea;
}
void JournalConsiderIdea(const string value,string &candidate,bool &ambiguous)
{
   if(value=="") return;
   if(candidate=="") candidate=value;
   else if(candidate!=value) ambiguous=true;
}
bool JournalBuyOrder(const ENUM_ORDER_TYPE type)
{
   return type==ORDER_TYPE_BUY || type==ORDER_TYPE_BUY_LIMIT || type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_BUY_STOP_LIMIT;
}
// After an accepted entry only. No modification to requests, prices, comments,
// permissions or execution results. All enabled Manager charts may record IDs;
// only the account lock holder sends. Unknown historical/external entries stay provisional.
void JournalAcceptedEntry(const MqlTradeRequest &request,const MqlTradeResult &result,const ulong replacement=0)
{
   if(!JournalEnabled || journalIdeaRoot=="" || (result.order==0 && result.deal==0)) return;
   string idea=JournalIdeaGet("o",result.order);if(idea=="")idea=JournalIdeaGet("d",result.deal);
   if(idea=="")idea=JournalIdeaGet("o",replacement);bool ambiguous=false;
   if(idea=="" && groupMode)
   {
      // A missed group member could make an ambiguous idea look unique.
      // Keep the accepted IDs provisional until the scope can be read.
      bool buy=JournalBuyOrder(request.type);
      ResetLastError();
      int positions=PositionsTotal(),orders=OrdersTotal();
      LiveInventory live;
      if(!live.Start(positions,orders))return;
      for(int i=positions-1;i>=0;i--)
      {
         ResetLastError();
         ulong ticket=PositionGetTicket(i);
         if(!ticket || !live.Position(i,ticket,(ulong)PositionGetInteger(POSITION_IDENTIFIER)))return;
         string symbol=PositionGetString(POSITION_SYMBOL);
         ulong magic=(ulong)PositionGetInteger(POSITION_MAGIC);
         long side=PositionGetInteger(POSITION_TYPE);
         if(GetLastError()!=0 || symbol=="" || (side!=POSITION_TYPE_BUY && side!=POSITION_TYPE_SELL))return;
         if(symbol!=request.symbol || magic!=request.magic || side!=(buy?POSITION_TYPE_BUY:POSITION_TYPE_SELL))continue;
         JournalConsiderIdea(JournalPositionIdea(live.identifiers[i]),idea,ambiguous);
      }
      for(int i=orders-1;i>=0;i--)
      {
         ResetLastError();
         ulong t=OrderGetTicket(i);
         if(!live.Order(i,t))return;
         if(t==result.order)continue;
         string symbol=OrderGetString(ORDER_SYMBOL);
         ulong magic=(ulong)OrderGetInteger(ORDER_MAGIC);
         ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
         if(GetLastError()!=0 || symbol=="" ||
            (type!=ORDER_TYPE_BUY && type!=ORDER_TYPE_BUY_LIMIT && type!=ORDER_TYPE_BUY_STOP && type!=ORDER_TYPE_BUY_STOP_LIMIT &&
             type!=ORDER_TYPE_SELL && type!=ORDER_TYPE_SELL_LIMIT && type!=ORDER_TYPE_SELL_STOP && type!=ORDER_TYPE_SELL_STOP_LIMIT))return;
         if(symbol!=request.symbol || magic!=request.magic || JournalBuyOrder(type)!=buy)continue;
         JournalConsiderIdea(JournalIdeaGet("o",t),idea,ambiguous);
      }
      ResetLastError();
      if(!live.Complete(PositionsTotal(),OrdersTotal()))return;
      for(int i=0;i<positions;i++)
         if(PositionGetTicket(i)!=live.positions[i] ||
            (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=live.identifiers[i])return;
      for(int i=0;i<orders;i++)if(OrderGetTicket(i)!=live.orders[i])return;
      if(PositionsTotal()!=positions || OrdersTotal()!=orders || GetLastError()!=0)return;
   }
   if(idea=="" || ambiguous) idea="idea-"+JournalUInt(result.order>0?result.order:result.deal);
   if(!JournalIdeaPut("o",result.order,idea) || !JournalIdeaPut("d",result.deal,idea))
      Print("Journal: idea mapping storage failure; reconcile provisional history in Journal");
}
string JournalIdeaJson(const string idea){return idea==""?"null":JournalQuote(idea);}
string JournalTime(const long ms){return JournalBrokerTime(ms,JournalBrokerOffsetMinutes,JournalOffsetFrom,JournalOffsetTo);}
string JournalEnumSuffix(const string value,const string prefix)
{
   string out=value;
   if(StringFind(out,prefix)==0) out=StringSubstr(out,StringLen(prefix));
   StringToLower(out);return out;
}
string JournalEvent(const string id,const long version,const string kind,const ulong ticket,const long ms,const string data)
{
   return "{\"event_id\":"+JournalQuote(id)+",\"version\":"+JournalInt(version)+",\"kind\":"+JournalQuote(kind)+
      ",\"ticket\":"+JournalQuote(JournalUInt(ticket))+",\"broker_time\":"+JournalTime(ms)+
      ",\"deleted\":"+(data=="null"?"true":"false")+",\"data\":"+data+"}";
}
bool JournalDeal(const ulong ticket,string &data,long &ms)
{
   ResetLastError();
   if((ulong)HistoryDealGetInteger(ticket,DEAL_TICKET)!=ticket) return false;
   ms=HistoryDealGetInteger(ticket,DEAL_TIME_MSC);
   ulong position=(ulong)HistoryDealGetInteger(ticket,DEAL_POSITION_ID),order=(ulong)HistoryDealGetInteger(ticket,DEAL_ORDER);
   ENUM_DEAL_TYPE type=(ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket,DEAL_TYPE);
   ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket,DEAL_ENTRY);
   string symbol=HistoryDealGetString(ticket,DEAL_SYMBOL),comment=HistoryDealGetString(ticket,DEAL_COMMENT);
   ulong magic=(ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC);
   double volume=HistoryDealGetDouble(ticket,DEAL_VOLUME),price=HistoryDealGetDouble(ticket,DEAL_PRICE),
      profit=HistoryDealGetDouble(ticket,DEAL_PROFIT),commission=HistoryDealGetDouble(ticket,DEAL_COMMISSION),
      swap=HistoryDealGetDouble(ticket,DEAL_SWAP),fee=HistoryDealGetDouble(ticket,DEAL_FEE);
   if(GetLastError()!=0 || ms<=0 || StringLen(symbol)>120 || StringLen(comment)>500) return false;
   string idea="";
   if(type==DEAL_TYPE_BUY || type==DEAL_TYPE_SELL)
   {
      idea=JournalPositionIdea(position);
      if(entry==DEAL_ENTRY_IN && idea=="")
      {
         idea=JournalIdeaGet("o",order);if(idea=="") idea=JournalIdeaGet("d",ticket);
         if(idea!="" && !JournalIdeaPut("p",position,idea)) return false;
      }
   }
   string entryJson=(type==DEAL_TYPE_BUY || type==DEAL_TYPE_SELL)?JournalQuote(JournalEnumSuffix(EnumToString(entry),"DEAL_ENTRY_")):"null";
   data="{\"symbol\":"+JournalQuote(symbol)+",\"position_id\":"+JournalTicket(position)+",\"order_id\":"+JournalTicket(order)+
      ",\"deal_type\":"+JournalQuote(JournalEnumSuffix(EnumToString(type),"DEAL_TYPE_"))+",\"entry\":"+entryJson+
      ",\"volume\":"+JournalDecimal(volume)+",\"price\":"+JournalDecimal(price)+",\"profit\":"+JournalDecimal(profit)+
      ",\"commission\":"+JournalDecimal(commission)+",\"swap\":"+JournalDecimal(swap)+",\"fee\":"+JournalDecimal(fee)+
      ",\"magic\":"+JournalQuote(JournalUInt(magic))+",\"idea_id\":"+JournalIdeaJson(idea)+",\"comment\":"+JournalQuote(comment)+"}";
   return true;
}
bool JournalOrder(const ulong ticket,const bool active,string &data,long &ms)
{
   ResetLastError();
   if(active && (!OrderSelect(ticket) || GetLastError()!=0)) return false;
   if(!active && (ulong)HistoryOrderGetInteger(ticket,ORDER_TICKET)!=ticket) return false;
   ms=active?OrderGetInteger(ORDER_TIME_SETUP_MSC):HistoryOrderGetInteger(ticket,ORDER_TIME_SETUP_MSC);
   ulong pos=(ulong)(active?OrderGetInteger(ORDER_POSITION_ID):HistoryOrderGetInteger(ticket,ORDER_POSITION_ID));
   ulong magic=(ulong)(active?OrderGetInteger(ORDER_MAGIC):HistoryOrderGetInteger(ticket,ORDER_MAGIC));
   ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)(active?OrderGetInteger(ORDER_TYPE):HistoryOrderGetInteger(ticket,ORDER_TYPE));
   ENUM_ORDER_STATE state=(ENUM_ORDER_STATE)(active?OrderGetInteger(ORDER_STATE):HistoryOrderGetInteger(ticket,ORDER_STATE));
   string symbol=active?OrderGetString(ORDER_SYMBOL):HistoryOrderGetString(ticket,ORDER_SYMBOL);
   string comment=active?OrderGetString(ORDER_COMMENT):HistoryOrderGetString(ticket,ORDER_COMMENT);
   double initial=active?OrderGetDouble(ORDER_VOLUME_INITIAL):HistoryOrderGetDouble(ticket,ORDER_VOLUME_INITIAL);
   double remaining=active?OrderGetDouble(ORDER_VOLUME_CURRENT):HistoryOrderGetDouble(ticket,ORDER_VOLUME_CURRENT);
   double price=active?OrderGetDouble(ORDER_PRICE_OPEN):HistoryOrderGetDouble(ticket,ORDER_PRICE_OPEN);
   double sl=active?OrderGetDouble(ORDER_SL):HistoryOrderGetDouble(ticket,ORDER_SL);
   double tp=active?OrderGetDouble(ORDER_TP):HistoryOrderGetDouble(ticket,ORDER_TP);
   if(GetLastError()!=0 || ms<=0 || StringLen(symbol)>120 || StringLen(comment)>500) return false;
   string idea=JournalIdeaGet("o",ticket);if(idea=="") idea=JournalPositionIdea(pos);
   data="{\"symbol\":"+JournalQuote(symbol)+",\"position_id\":"+JournalTicket(pos)+
      ",\"order_type\":"+JournalQuote(JournalEnumSuffix(EnumToString(type),"ORDER_TYPE_"))+
      ",\"state\":"+JournalQuote(JournalEnumSuffix(EnumToString(state),"ORDER_STATE_"))+
      ",\"volume_initial\":"+JournalDecimal(initial)+",\"volume_current\":"+JournalDecimal(remaining)+
      ",\"price\":"+JournalDecimal(price)+",\"sl\":"+JournalDecimal(sl)+",\"tp\":"+JournalDecimal(tp)+
      ",\"magic\":"+JournalQuote(JournalUInt(magic))+",\"idea_id\":"+JournalIdeaJson(idea)+",\"comment\":"+JournalQuote(comment)+"}";
   return true;
}
bool JournalPosition(const ulong ticket,ulong &identifier,string &data,long &ms)
{
   ResetLastError();
   if(!PositionSelectByTicket(ticket) || GetLastError()!=0) return false;
   identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);ms=PositionGetInteger(POSITION_TIME_UPDATE_MSC);
   string symbol=PositionGetString(POSITION_SYMBOL),comment=PositionGetString(POSITION_COMMENT);
   bool buy=PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY;
   ulong magic=(ulong)PositionGetInteger(POSITION_MAGIC);
   double volume=PositionGetDouble(POSITION_VOLUME),price=PositionGetDouble(POSITION_PRICE_OPEN),
      sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP),profit=PositionGetDouble(POSITION_PROFIT),swap=PositionGetDouble(POSITION_SWAP);
   if(GetLastError()!=0 || identifier==0 || ms<=0 || StringLen(symbol)>120 || StringLen(comment)>500) return false;
   data="{\"symbol\":"+JournalQuote(symbol)+",\"position_ticket\":"+JournalQuote(JournalUInt(ticket))+
      ",\"direction\":"+JournalQuote(buy?"long":"short")+",\"volume\":"+JournalDecimal(volume)+
      ",\"price\":"+JournalDecimal(price)+",\"sl\":"+JournalDecimal(sl)+",\"tp\":"+JournalDecimal(tp)+
      ",\"profit\":"+JournalDecimal(profit)+",\"swap\":"+JournalDecimal(swap)+",\"magic\":"+JournalQuote(JournalUInt(magic))+
      ",\"idea_id\":"+JournalIdeaJson(JournalPositionIdea(identifier))+",\"comment\":"+JournalQuote(comment)+"}";
   return true;
}
#endif
