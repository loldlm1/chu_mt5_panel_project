#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianFacts.mqh"

// Read-only. Run before opening any positions on an isolated demo account.
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0)
   {
      Print("SKIP Guardian inventory: requires a connected flat hedging demo account");
      return;
   }
   GuardianExposure rows[];
   string first,second;
   if(!GuardianInventory(rows,first) || ArraySize(rows)!=0 || first=="" ||
      !GuardianInventory(rows,second) || ArraySize(rows)!=0 || first!=second)
   {
      Print("FAIL Guardian inventory: empty exposure must be known and stable");
      return;
   }
   Print("PASS Guardian inventory: empty exposure is known and stable");
}
