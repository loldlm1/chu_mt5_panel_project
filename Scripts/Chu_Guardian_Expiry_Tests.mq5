#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
#include "../Experts/ChuSniper/JournalConnector.mqh"
#include "../Experts/ChuSniper/GuardianLease.mqh"

// No trade calls. Use a new Files subtree and a script-local clock that crosses
// the expiry second only after the send-intent audit is on disk.
const string testDevice="00000000-0000-0000-0000-000000000001";
const ulong expirySecond=1799192000;
string runFolder,fixtureCase;
string FixtureRoot(){return runFolder+fixtureCase+"\\";}
bool AuditExists(){return FileIsExist(FixtureRoot()+testDevice+"\\event-00000000000000000001.json");}
datetime FixtureNow(){return (datetime)(AuditExists()?expirySecond:expirySecond-1);}
#define GuardianAccountRoot FixtureRoot
#define TimeGMT FixtureNow
#include "../Experts/ChuSniper/LicenseRuntime.mqh"
#include "../Experts/ChuSniper/GuardianOrders.mqh"
#undef TimeGMT
#undef GuardianAccountRoot

int failures=0;
void Check(const bool ok,const string label)
{
   if(!ok)failures++;
   Print(ok?"PASS ":"FAIL ",label);
}
void CheckGate(const string label,const bool protect,const ulong expiry,
               const ulong replaced,const bool deleted,const bool expected)
{
   fixtureCase=label;
   if(GuardianReservationPath()!=FixtureRoot()+"reservation" || GuardianDeviceRoot(testDevice)!=FixtureRoot()+testDevice+"\\" ||
      FileIsExist(GuardianReservationPath()) || AuditExists())
   {Check(false,"unsafe fixture path");return;}

   // Synthetic post-verification claims in this script only. Signature checks
   // belong to Chu_License_Tests. No license or setting is changed on an EA.
   chuVerified=CHU_LICENSE_VALID;chuClaims.account=0;chuClaims.issued=1796600000;chuClaims.expires=expiry;
   ChuRefreshLicense();
   MqlTradeRequest candidate={};
   candidate.action=TRADE_ACTION_PENDING;candidate.type=ORDER_TYPE_BUY_LIMIT;
   candidate.symbol=_Symbol;candidate.volume=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   candidate.price=SymbolInfoDouble(_Symbol,SYMBOL_BID)-100*_Point;
   candidate.sl=candidate.price-100*_Point;
   GuardianAttempt a={};a.lock=INVALID_HANDLE;a.protectedMode=protect;
   a.lease.device=testDevice;a.lease.policy=1;a.lease.rules="[]";a.lease.ttl=600;
   a.lease.issuedTick=GetTickCount64();a.lease.issuedWall=(ulong)FixtureNow();
   a.reservation.state="prepared";a.reservation.device=testDevice;a.reservation.policy=1;
   a.reservation.risk=1000000;a.reservation.symbol=_Symbol;a.reservation.stop=candidate.sl;
   a.reservation.price=candidate.price;a.reservation.volume=candidate.volume;a.reservation.idea="synthetic";

   bool allowed=GuardianReadyToSend(candidate,a,replaced,deleted);
   bool ok=allowed==expected && AuditExists()==protect && (expected || chuLicenseStatus==CHU_LICENSE_EXPIRED);
   if(protect)
      ok=ok && a.reservation.state==(expected?"uncertain":"cancelled") && FileIsExist(GuardianReservationPath())==expected;
   Check(ok,label);
}
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      StringLen(ChartGetString(0,CHART_EXPERT_NAME))>0)
   {Print("SKIP Guardian expiry: use a free chart on a connected flat hedging demo");return;}
   runFolder=StringFormat("SJ007_T02_Expiry_%I64u_%I64u\\",GetTickCount64(),GetMicrosecondCount());
   Print("Guardian expiry fixtures: ",runFolder);
   CheckGate("classic-valid",false,expirySecond,0,false,true);
   CheckGate("classic-expired",false,expirySecond-1,0,false,false);
   CheckGate("before-delete",false,expirySecond-1,1,false,false);
   CheckGate("after-delete",false,expirySecond-1,1,true,false);
   CheckGate("protected-valid",true,expirySecond+1,0,false,true);
   CheckGate("protected-expiry",true,expirySecond,0,false,false);
   CheckGate("protected-replacement",true,expirySecond,1,true,false);
   Check(ChuRequireProtectiveStop(1,100,101) && GuardianStopReduces(1,100,101),"expired-improve-buy");
   Check(ChuRequireProtectiveStop(-1,100,99) && GuardianStopReduces(-1,100,99),"expired-improve-sell");
   Check(!ChuRequireProtectiveStop(1,100,99) && !GuardianStopReduces(1,100,99),"expired-block-retreat");
   Print("Guardian expiry fixture failures: ",failures);
}
