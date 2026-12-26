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
int boundaryReads=0;
datetime FixtureNow()
{
   if(fixtureCase=="before-delete-clock" || (fixtureCase=="after-intent-clock" && AuditExists()))
      return (datetime)(++boundaryReads==1?expirySecond-1:expirySecond);
   return (datetime)(AuditExists()?expirySecond:expirySecond-1);
}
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
   a.reservation.id="synthetic-reservation";
   a.reservation.risk=1000000;a.reservation.symbol=_Symbol;a.reservation.stop=candidate.sl;
   a.reservation.price=candidate.price;a.reservation.volume=candidate.volume;a.reservation.idea="synthetic";

   bool leaseExpired=label=="lease-expired" || label=="both-expired";
   if(label=="after-intent-clock" || leaseExpired)a.lease.ttl=1;
   csmPanelStatus="Pendiente sin cambios";
   if(label=="storage")
   {
      // Deny the atomic write in this isolated case only.
      int locked=FileOpen(GuardianReservationPath()+".tmp",FILE_WRITE|FILE_BIN);
      if(locked==INVALID_HANDLE){Check(false,"fixture storage lock");return;}
      bool blocked=!GuardianReadyToSend(candidate,a);
      FileClose(locked);
      Check(blocked && !AuditExists() && chuLicenseStatus==CHU_LICENSE_VALID &&
            csmPanelStatus=="Guardian: storage",label);
      return;
   }
   bool allowed=GuardianReadyToSend(candidate,a,replaced,deleted);
   if(label=="after-intent-clock")Check(allowed && boundaryReads==1,"one post-intent clock sample");
   bool ok=allowed==expected && AuditExists()==protect;
   if(!expected)
      ok=ok && (label=="lease-expired"?
         (chuLicenseStatus==CHU_LICENSE_VALID && csmPanelStatus=="Guardian: expired"):
         (chuLicenseStatus==CHU_LICENSE_EXPIRED && csmPanelStatus==ChuLicenseCaption(CHU_LICENSE_EXPIRED)));
   if(protect)
      ok=ok && a.reservation.state==(expected?"uncertain":"cancelled") && FileIsExist(GuardianReservationPath())==expected;
   if(protect && !expected)
   {
      string event,reason=label=="lease-expired"?"expired":"configuration";
      Check(GuardianReadRecord(GuardianDeviceRoot(testDevice)+"event-00000000000000000002.json",event) &&
            StringFind(event,"\"reservation_state\":\"cancelled\"")>=0 &&
            StringFind(event,"\"reason\":\""+reason+"\"")>=0,label+" audit reason");
   }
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
   CheckGate("lease-expired",true,expirySecond+20,0,false,false);
   CheckGate("both-expired",true,expirySecond,0,false,false);
   Check(ChuRequireProtectiveStop(1,100,101) && GuardianStopReduces(1,100,101),"expired-improve-buy");
   Check(ChuRequireProtectiveStop(-1,100,99) && GuardianStopReduces(-1,100,99),"expired-improve-sell");
   Check(!ChuRequireProtectiveStop(1,100,99) && !GuardianStopReduces(1,100,99),"expired-block-retreat");
   CheckGate("storage",true,expirySecond+20,0,false,false);
   CheckGate("after-intent-clock",true,expirySecond+20,0,false,true);
   fixtureCase="before-delete-clock";boundaryReads=0;
   GuardianLease lease={};lease.issuedTick=GetTickCount64();lease.issuedWall=expirySecond-1;lease.ttl=600;
   chuClaims.expires=expirySecond;
   Check(GuardianSubmissionCurrent(lease) && boundaryReads==1,"one pre-delete clock sample");
   Check(!GuardianSubmissionCurrent(lease) && chuLicenseStatus==CHU_LICENSE_EXPIRED,"expired pre-delete license");
   chuClaims.expires=expirySecond+20;lease.ttl=1;
   Check(!GuardianSubmissionCurrent(lease) && chuLicenseStatus==CHU_LICENSE_VALID,"expired wall-clock lease");
   lease.ttl=600;lease.issuedTick=GetTickCount64()-600000;
   Check(!GuardianSubmissionCurrent(lease),"expired monotonic lease");
   Print("Guardian expiry fixture failures: ",failures);
}
