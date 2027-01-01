#property strict
#include <Trade/Trade.mqh>
#include "../Experts/ChuSniper/State.mqh"
// Enforce isolation at the file boundary, including every included module.
// The account root under test may deliberately be empty or unavailable.
string runFolder="",fixtureCase="";
int unsafePaths=0;
bool StartFixtureFolder()
{
   // Only this freshly generated name is eligible. Refuse an existing
   // directory and require successful creation before enabling file access.
   string candidate=StringFormat("SJ007_T02_Expiry_%I64u_%I64u",GetTickCount64(),GetMicrosecondCount());
   if(StringFind(candidate,"SJ007_T02_Expiry_")!=0 || StringLen(candidate)<20)return false;
   string name;
   long existing=FileFindFirst(candidate,name);
   if(existing!=INVALID_HANDLE){FileFindClose(existing);return false;}
   if(!FolderCreate(candidate))return false;
   runFolder=candidate+"\\";
   return true;
}
bool OwnFixturePath(const string path)
{
   return StringFind(runFolder,"SJ007_T02_Expiry_")==0 &&
      StringLen(path)>StringLen(runFolder) && StringFind(path,runFolder)==0 &&
      StringFind(path,"..")<0 && StringFind(path,"/")<0 && StringFind(path,":")<0 &&
      StringFind(path,"\\\\")<0;
}
int ScopedOpen(const string path,const int flags)
{
   if(!OwnFixturePath(path) || (flags&FILE_COMMON)!=0){unsafePaths++;return INVALID_HANDLE;}
   return FileOpen(path,flags);
}
bool ScopedExists(const string path)
{
   if(!OwnFixturePath(path)){unsafePaths++;return false;}
   return FileIsExist(path);
}
bool ScopedMove(const string from,const int common,const string to,const int flags)
{
   if(!OwnFixturePath(from) || !OwnFixturePath(to) || common!=0 || flags!=FILE_REWRITE)
   {unsafePaths++;return false;}
   return FileMove(from,0,to,FILE_REWRITE);
}
bool ScopedDelete(const string path)
{
   if(!OwnFixturePath(path)){unsafePaths++;return false;}
   return FileDelete(path);
}
long ScopedFind(const string path,string &name)
{
   if(!OwnFixturePath(path)){unsafePaths++;return INVALID_HANDLE;}
   return FileFindFirst(path,name);
}
#define FileOpen ScopedOpen
#define FileIsExist ScopedExists
#define FileMove ScopedMove
#define FileDelete ScopedDelete
#define FileFindFirst ScopedFind
#include "../Experts/ChuSniper/JournalFacts.mqh"
// The outer demo guard remains real. A stored test lease uses only the
// synthetic broker identity seen by its matching parser.
int missingLabel=-1;
string missingValue="";
long fixtureLoginNumber=42;
string FixtureLabel(const ENUM_ACCOUNT_INFO_STRING key)
{
   if(key==missingLabel)return missingValue;
   if(key==ACCOUNT_COMPANY)return "Example Demo";
   if(key==ACCOUNT_SERVER)return "Example-Server";
   if(key==ACCOUNT_CURRENCY)return "USD";
   return "";
}
long FixtureLogin(const ENUM_ACCOUNT_INFO_INTEGER key){return key==ACCOUNT_LOGIN?fixtureLoginNumber:0;}
const string initialSession="22222222-2222-4222-8222-222222222222";
string fixtureSession=initialSession,syntheticCode="",pairDevice="";
int pairStatus=201,heartbeatStatus=401;
bool fixtureEnabled=true;
string fixtureOrigin=JOURNAL_TRUSTED_ORIGIN;
int PeerSenderLock(const string path,const int flags){return INVALID_HANDLE;}
bool PairState(){return true;}
int PairHttp(string origin,string endpoint,string token,string body,string &reply)
{
   if(endpoint=="sync/heartbeat")
   {
      reply="{\"protocol\":1,\"ok\":true,\"license_seconds\":120,\"session_id\":"+JournalQuote(fixtureSession)+"}";
      return heartbeatStatus;
   }
   if(endpoint!="pair" && endpoint!="activate")return -1;
   bool first=endpoint=="activate" && token=="";
   if(first && pairStatus!=201)return pairStatus;
   string fields="\"manager\":\"0.21.0\",\"instance_id\":"+JournalQuote(journalInstance)+
      ",\"broker\":\"Example Demo\",\"server\":\"example-server\",\"login\":\"42\",\"currency\":\"USD\",\"license_seconds\":120,";
   if(!first)fields+="\"session_id\":"+JournalQuote(fixtureSession)+",";
   reply="{"+fields+"\"protocol\":1,\"account_id\":\"00000000-0000-0000-0000-000000000002\",\"device_id\":"+
      (first?"null":JournalQuote(pairDevice))+",\"token\":"+JournalQuote(syntheticCode)+",\"history_start\":\"2026-12-01\"}";
   return endpoint=="activate"?200:pairStatus;
}
#define AccountInfoString FixtureLabel
#define AccountInfoInteger FixtureLogin
#define JournalEnabled fixtureEnabled
#define JournalOrigin fixtureOrigin
#undef FileOpen
#define FileOpen PeerSenderLock
#define JournalHttp PairHttp
#define JournalPairingCode syntheticCode
#define JournalSaveState PairState
#define JournalLoadQueue PairState
#include "../Experts/ChuSniper/JournalConnector.mqh"
#undef FileOpen
#define FileOpen ScopedOpen
#undef JournalLoadQueue
#undef JournalSaveState
#undef JournalPairingCode
#undef JournalHttp
string fakeIdentity="fixture-account";
string FixtureIdentity(){return fakeIdentity;}
#define JournalIdentity FixtureIdentity
#include "../Experts/ChuSniper/GuardianLease.mqh"
#undef AccountInfoInteger
#undef AccountInfoString

// No trade calls. Use a new Files subtree and a script-local clock that crosses
// the expiry second only after the send-intent audit is on disk.
const string testDevice="00000000-0000-0000-0000-000000000001";
const ulong expirySecond=1799192000;
string CaseFolder(){return runFolder+fixtureCase+"\\";}
// Preserve the production unavailable-identity result. Redirect only known
// accounts to this run's sandbox.
string FixtureRoot(){return GuardianAccountRoot()==""?"":CaseFolder();}
bool AuditExists(){return FileIsExist(FixtureRoot()+testDevice+"\\event-00000000000000000001.json");}
int boundaryReads=0;
const string testAccount="00000000-0000-0000-0000-000000000002";
const string newerDevice="00000000-0000-0000-0000-000000000003";
int peer=INVALID_HANDLE,replyCode=200;
bool holdMutex=false,badReply=false,rotateDuringHttp=false;
bool offerClassic=false;
bool failDenialWrite=false;
bool failModeWrite=false,failLeaseWrite=false;
bool interruptedState=false;
string legacyState="";
int unscopedProbes=0,unscopedWrites=0;
int foreignInventoryReads=0;
int FixturePositions()
{
   if(fakeIdentity=="other-account"){foreignInventoryReads++;return 0;}
   return PositionsTotal();
}
int stateReads=0;
bool publishDuringRead=false,foreignAccount=false;
bool publishModeDuringRead=false;
int fixturePolicy=1;
int auditCalls=0;
string interruptAfterCopy="";
string fixtureDevice=testDevice,fixtureInstance="";
datetime FixtureNow()
{
   if(StringFind(fixtureCase,"lease-")==0 && fixtureCase!="lease-expired")return TimeGMT();
   if(StringFind(fixtureCase,"audit-")==0)return TimeGMT();
   if(fixtureCase=="before-delete-clock" || (fixtureCase=="after-intent-clock" && AuditExists()))
      return (datetime)(++boundaryReads==1?expirySecond-1:expirySecond);
   return (datetime)(AuditExists()?expirySecond:expirySecond-1);
}
bool FixtureRead(const string path,string &value,const int limit=128*1024)
{
   if(StringFind(path,CSM_FILES+"CSJ\\sync-")!=0)return false;
   stateReads++;
   string record=fixtureDevice+"\nfixture\nfixture\n1\n1\n1\n1";
   value=JournalHash(record)+"\n"+record;
   return true;
}
bool FixtureWrite(const string path,const string value)
{
   if(fakeIdentity==""){unscopedWrites++;return false;}
   if(interruptAfterCopy!="" && path==interruptAfterCopy)
   {
      if(GuardianWriteRecord(path,value))interruptAfterCopy="";
      return false;
   }
   if(failDenialWrite && path==FixtureRoot()+"denied")return false;
   if(failModeWrite && path==FixtureRoot()+"mode")return false;
   if(failLeaseWrite && path==FixtureRoot()+"lease")return false;
   if(fixtureCase=="denied-after-intent" && path==FixtureRoot()+testDevice+"\\event-00000000000000000001.json")
      GuardianWriteRecord(FixtureRoot()+"mode","unknown");
   if(fixtureCase=="lease-lost-identity" && path==FixtureRoot()+testDevice+"\\event-00000000000000000001.json")
   {
      if(!GuardianWriteRecord(path,value))return false;
      fakeIdentity="";
      return true;
   }
   return GuardianWriteRecord(path,value);
}
bool FixtureExists(const string path)
{
   if(fakeIdentity==""){unscopedProbes++;return true;}
   if(StringFind(path,CSM_FILES+"CSJ\\sync-")==0)return interruptedState || path==legacyState;
   if(publishModeDuringRead && path==FixtureRoot()+"mode")
   {
      bool exists=FileIsExist(path);
      publishModeDuringRead=false;
      FileMove(path+".tmp",0,path,FILE_REWRITE);
      return exists;
   }
   if(publishDuringRead && path==FixtureRoot()+"denied")
   {
      bool exists=FileIsExist(path);
      publishDuringRead=false;
      FileMove(path+".tmp",0,path,FILE_REWRITE);
      return exists;
   }
   return FileIsExist(path);
}
string FixtureLease(const ulong sequence,const bool active)
{
   ulong now=(ulong)FixtureNow();
   return "{\"connection_revision\":"+JournalQuote(JournalHash(journalDevice+"|"+fixtureSession))+
      ",\"protocol\":1,\"account_id\":"+JournalQuote(foreignAccount?newerDevice:testAccount)+",\"device_id\":"+JournalQuote(journalDevice)+
      ",\"instance_id\":"+JournalQuote(fixtureInstance)+",\"sequence\":"+JournalUInt(sequence)+",\"policy_version\":"+IntegerToString(fixturePolicy)+","+
      (active?"\"enabled\":true,\"rules\":[],\"ttl_seconds\":60,":"\"enabled\":false,\"rules\":[],\"ttl_seconds\":0,")+
      "\"issued_epoch\":"+JournalQuote(JournalUInt(now))+",\"expires_epoch\":"+(active?JournalQuote(JournalUInt(now+60)):"null")+
      ",\"broker_account\":{\"broker\":\"Example Demo\",\"server\":\"Example-Server\",\"login\":\"42\",\"currency\":\"USD\"}}";
}
int FixtureHttp(const string origin,const string endpoint,const string token,const string body,string &reply)
{
   if(holdMutex)peer=FileOpen(FixtureRoot()+"mutex",FILE_READ|FILE_WRITE|FILE_BIN);
   if(rotateDuringHttp)fixtureDevice=newerDevice;
   if(endpoint=="guardian/lease")reply=FixtureLease((ulong)StringToInteger(JournalField(body,"sequence")),!offerClassic);
   else
   {
      auditCalls++;
      reply="{\"protocol\":1,\"ack\":[\"guardian-1\"]}";
      if(StringFind(fixtureCase,"audit-capacity")==0 || fixtureCase=="audit-suffix-prefix")
         reply="{\"protocol\":1,\"ack\":[\"guardian-"+IntegerToString(auditCalls)+"\"]}";
   }
   if(badReply)reply="{}";
   return replyCode;
}
int missingOriginReads=0;
string FixtureDigest(const string value)
{
   if(value==fixtureOrigin && missingOriginReads>0){missingOriginReads--;return "";}
   return JournalHash(value);
}
string FixtureTerminal(const ENUM_TERMINAL_INFO_STRING key){return "fixture-terminal";}
#define JournalHash FixtureDigest
#define TerminalInfoString FixtureTerminal
#define JournalHttp FixtureHttp
#undef FileIsExist
#define FileIsExist FixtureExists
#define GuardianWriteRecord FixtureWrite
#define JournalReadText FixtureRead
#define GuardianAccountRoot FixtureRoot
#define PositionsTotal FixturePositions
#define TimeGMT FixtureNow
// Same queue boundary with a small, isolated file set in this script only.
#define GUARDIAN_OUTBOX_LIMIT 16
#include "../Experts/ChuSniper/LicenseRuntime.mqh"
// The isolated broker, storage and clock scenarios inject an admitted
// connection. CheckOnlineAccess runs the real shared terminal permission.
bool FixtureConfirmPolicy(const string device,const ulong sequence)
{return !chuOnline || JournalConfirmPolicy(device,sequence);}
bool FixturePolicyCurrent(const string device,const ulong sequence)
{return !chuOnline || JournalPolicyCurrent(device,sequence);}
#define JournalConfirmPolicy FixtureConfirmPolicy
#define JournalPolicyCurrent FixturePolicyCurrent
datetime gateQuote=0;
datetime FixtureBrokerQuote(){return gateQuote>0?gateQuote:TimeCurrent();}
#define TimeCurrent FixtureBrokerQuote
// Only the observer sees the synthetic manual position, order and exit.
#include "../Experts/ChuSniper/GuardianFacts.mqh"
int observationPass=0;
datetime observedTime=0;
datetime PaperTime(){return observedTime?observedTime:TimeTradeServer();}
bool selectedDeal=false;
int PaperInventory(){return observationPass>0?1:0;}
ulong PaperPosition(const int index){return index==0?77:0;}
ulong PaperOrder(const int index){return index==0?67:0;}
long PaperPositionProperty(const ENUM_POSITION_PROPERTY_INTEGER key)
{return key==POSITION_IDENTIFIER?88:(long)POSITION_REASON_CLIENT;}
long PaperOrderProperty(const ENUM_ORDER_PROPERTY_INTEGER key){return ORDER_REASON_CLIENT;}
double PaperStop()
{
   if(observationPass==1 || observationPass==4){SetUserError(11);return 0;}
   return observationPass==2?95:0;
}
double PaperOrderLevel(const ENUM_ORDER_PROPERTY_DOUBLE key){return PaperStop();}
double PaperPositionLevel(const ENUM_POSITION_PROPERTY_DOUBLE key){return PaperStop();}
bool PaperWindow(const datetime start,const datetime end)
{
   selectedDeal=observationPass>0 && start<=99101 && end>=99101;
   return start>0 && start<=end;
}
int PaperDeals(){return selectedDeal?1:0;}
ulong PaperDeal(const int index){return index==0?101:0;}
bool PaperDealProperty(const ulong ticket,const ENUM_DEAL_PROPERTY_INTEGER key,long &value)
{
   if(ticket!=101)return false;
   if((key==DEAL_ENTRY && observationPass==1) || (key==DEAL_REASON && observationPass==4))return false;
   if(key==DEAL_TYPE)value=DEAL_TYPE_BUY;
   else if(key==DEAL_REASON)value=DEAL_REASON_CLIENT;
   else if(key==DEAL_ENTRY)value=DEAL_ENTRY_OUT;
   else return false;
   return true;
}
#undef PositionsTotal
#define PositionsTotal PaperInventory
#define OrdersTotal PaperInventory
#define PositionGetTicket PaperPosition
#define OrderGetTicket PaperOrder
#define PositionGetInteger PaperPositionProperty
#define OrderGetInteger PaperOrderProperty
#define OrderGetDouble PaperOrderLevel
#define PositionGetDouble PaperPositionLevel
#define HistorySelect PaperWindow
#define HistoryDealGetTicket PaperDeal
#define HistoryDealsTotal PaperDeals
#define TimeTradeServer PaperTime
#define HistoryDealGetInteger PaperDealProperty
#include "../Experts/ChuSniper/GuardianAudit.mqh"
#undef HistoryDealGetInteger
#undef TimeTradeServer
#undef HistoryDealsTotal
#undef HistoryDealGetTicket
#undef HistorySelect
#undef PositionGetDouble
#undef OrderGetDouble
#undef OrderGetInteger
#undef PositionGetInteger
#undef OrderGetTicket
#undef PositionGetTicket
#undef OrdersTotal
#undef PositionsTotal
#define PositionsTotal FixturePositions
#include "../Experts/ChuSniper/GuardianOrders.mqh"
#undef TimeCurrent
#undef TimeGMT
#undef JournalConfirmPolicy
#undef JournalPolicyCurrent
#undef GuardianAccountRoot
#undef PositionsTotal
#undef JournalOrigin
#undef JournalEnabled
#undef JournalReadText
#undef JournalHttp
#undef FileIsExist
#define FileIsExist ScopedExists
#undef GuardianWriteRecord
#undef JournalIdentity
#undef JournalHash
#undef TerminalInfoString

int failures=0;
void Check(const bool ok,const string label)
{
   if(!ok)failures++;
   Print(ok?"PASS ":"FAIL ",label);
}
void CheckGate(const string label,const bool protect,const ulong expiry,
               const ulong replaced,const bool deleted,const bool expected)
{
   fixtureCase=label;fixtureEnabled=protect;
   if(FixtureRoot()!=CaseFolder() || !GuardianWriteRecord(CaseFolder()+"mode",protect?"protected":"classic"))
   {Check(false,"isolated mode fixture");return;}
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
   a.reservedRisk.whole=1000000;
   a.reservation.risk=1000000;a.reservation.symbol=_Symbol;a.reservation.stop=candidate.sl;
   a.reservation.price=candidate.price;a.reservation.volume=candidate.volume;
   // On a flat account a new entry gets the reservation ID as its idea.
   // A replacement keeps the original order's assignment.
   a.reservation.idea=replaced>0 || label=="mismatched-idea"?"synthetic":a.reservation.id;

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
   // Keep the license clock separate from an advancing broker quote.
   // The unsubmitted replacement has already passed cancellation here.
   bool advanced=label=="new-quote" || label=="replacement-quote";
   gateQuote=TimeTradeServer();
   a.reservation.action=TRADE_ACTION_PENDING;
   a.reservation.brokerStart=(ulong)gateQuote-(advanced?1:0);
   bool allowed=GuardianReadyToSend(candidate,a,replaced,deleted);
   if(label=="mismatched-idea")
   {
      string event;
      Check(!allowed && a.reservation.state=="cancelled" && !FileIsExist(GuardianReservationPath()) &&
            csmPanelStatus=="Guardian: unknown" &&
            GuardianReadRecord(GuardianDeviceRoot(testDevice)+"event-00000000000000000001.json",event) &&
            StringFind(event,"\"reservation_state\":\"cancelled\"")>=0,
            "changed idea blocks before send intent");
      return;
   }
   if(advanced)
   {
      GuardianReservation saved;bool exists=false;
      Check(allowed && GuardianReadReservation(saved,exists) && exists && saved.state=="uncertain" &&
            saved.brokerStart==(ulong)gateQuote && a.reservation.brokerStart==saved.brokerStart,
            label+" final quote durable before dispatch");
   }
   gateQuote=0;
   if(label=="lease-switched-response")
   {
      string previous=fixtureCase;
      fixtureCase="lease-foreign-response";fakeIdentity="other-account";
      string other=runFolder+fixtureCase+"\\";
      bool setup=GuardianWriteRecord(other+"reservation","foreign evidence");
      MqlTradeResult rejected={};rejected.retcode=TRADE_RETCODE_REJECT;
      GuardianFinish(a,false,rejected);
      string value;
      Check(setup && allowed && GuardianReadRecord(other+"reservation",value) && value=="foreign evidence",
            "a response cannot replace a different account's reservation");
      Check(!FileIsExist(other+testDevice+"\\event-sequence"),
            "a response cannot audit another account");
      fakeIdentity="fixture-account";fixtureCase=previous;
      return;
   }
   if(label=="lease-lost-response")
   {
      // Simulated reply only. No request leaves this script.
      MqlTradeResult rejected={};rejected.retcode=TRADE_RETCODE_REJECT;
      fakeIdentity="";unscopedProbes=unscopedWrites=0;
      GuardianFinish(a,false,rejected);
      Check(allowed && unscopedProbes==0 && unscopedWrites==0,
            "identity lost at response never audits outside the account");
      fakeIdentity="fixture-account";
      GuardianReservation retained;bool exists=false;
      Check(AuditExists() && GuardianReadReservation(retained,exists) && exists && retained.state=="uncertain",
            "unrecordable response keeps the original durable intent");
      return;
   }
   if(label=="lease-lost-identity")
   {
      Check(!allowed && fakeIdentity=="" && csmPanelStatus=="Guardian: bloqueado" &&
            unscopedWrites==0 && unscopedProbes==0,"identity lost after intent stops without unscoped cancellation");
      unscopedProbes=unscopedWrites=0;
      Check(!GuardianRecoverReservation(testDevice) && unscopedProbes==0,
            "recovery cannot consult an unscoped reservation");
      string device;
      unscopedProbes=0;
      Check(!GuardianCurrentDevice(device) && unscopedProbes==0,
            "missing identity never consults a different device");
      fakeIdentity="fixture-account";
      GuardianReservation retained;bool exists=false;
      Check(AuditExists() && GuardianReadReservation(retained,exists) && exists && retained.state=="uncertain",
            "identity recovery retains the original unresolved intent");
      return;
   }
   if(label=="after-intent-clock")Check(allowed && boundaryReads==1,"one post-intent clock sample");
   bool ok=allowed==expected && AuditExists()==protect;
   if(label=="denied-after-intent")
      ok=ok && chuLicenseStatus==CHU_LICENSE_VALID && csmPanelStatus=="Guardian: bloqueado";
   else if(!expected)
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
void StartSender(const string label)
{
   guardianChartIdentity="";
   fixtureCase=label;
   journalIdentity=FixtureIdentity();journalIdeaRoot=CaseFolder()+"ideas\\";
   journalRoot=CaseFolder();journalInstance=JournalHash("fixture-terminal|"+journalIdentity);
   guardianRoot=CaseFolder();journalDevice=fixtureDevice=testDevice;
   journalSession=fixtureSession=initialSession;journalAccount=testAccount;
   journalToken="synthetic";journalRevoked=false;journalRejected=false;journalStorageFailed=false;
   guardianInstance=fixtureInstance=JournalHash("fixture-terminal|"+journalIdentity);
   guardianNextRequest=guardianNextAudit=0;
   guardianAuditRecovery="";guardianScanRoot="";guardianScanNext=1;guardianScanCount=0;
   journalAuditIncomplete=false;
   journalLock=FileOpen(CaseFolder()+"sender",FILE_READ|FILE_WRITE|FILE_BIN);
   holdMutex=badReply=rotateDuringHttp=false;replyCode=200;auditCalls=0;
   fixturePolicy=1;foreignAccount=false;
}
void EndSender()
{
   if(journalLock!=INVALID_HANDLE)FileClose(journalLock);
   journalLock=INVALID_HANDLE;journalToken="";holdMutex=false;
}
bool SeedLease(const GuardianLease &lease,const string body)
{
   bool replay=false;
   return GuardianStoreLease(lease,body,replay) && !replay;
}
void CheckDenial(const int status,const bool audit,const bool active)
{
   StartSender((audit?"audit-":"lease-")+IntegerToString(status)+(active?"-protected":"-classic"));
   GuardianLease lease={};
   string body=FixtureLease(1,active);
   bool parsed=GuardianParseLease(body,testAccount,testDevice,guardianInstance,1,GetTickCount64(),(ulong)FixtureNow(),lease);
   bool stored=parsed && SeedLease(lease,body);
   int loaded=GuardianLoad(lease);
   bool setup=journalLock!=INVALID_HANDLE && stored && loaded==(active?1:0) && (!audit || GuardianAppend(testDevice,1,"blocked","stop"));
   replyCode=status;holdMutex=true;
   bool sent=setup && (audit?GuardianFlushAudit(0):GuardianRefresh(0));
   bool contended=peer!=INVALID_HANDLE;
   if(contended){FileClose(peer);peer=INVALID_HANDLE;}
   bool denied=GuardianLoad(lease)<0 && (status!=401 || journalRevoked);
   // A reader has no sender flags. Only shared persisted evidence can stop it.
   int sender=journalLock;journalLock=INVALID_HANDLE;
   journalRevoked=false;journalRejected=false;
   bool reader=GuardianLoad(lease)<0 && GuardianStatusCaption()=="Guardian: bloqueado";
   MqlTradeRequest increase={};GuardianAttempt attempt={};
   increase.action=TRADE_ACTION_DEAL;increase.symbol=_Symbol;
   bool refused=!GuardianBegin(increase,attempt);
   if(!refused)GuardianRelease(attempt);
   chuVerified=CHU_LICENSE_VALID;chuClaims.expires=0;
   GuardianAttempt stale={};stale.protectedMode=false;
   bool finalBlocked=active?!GuardianSubmissionCurrent(lease):!GuardianReadyToSend(increase,stale);
   bool reduction=GuardianStopReduces(1,100,101) && GuardianStopReduces(-1,100,99);
   Check(setup && contended,fixtureCase+" peer took released mutex during HTTP");
   Check(sent && contended && denied && reader && (!audit || AuditExists()),fixtureCase+" denial survives contention");
   Check(refused && finalBlocked && reduction,fixtureCase+" pending increases blocked, reductions remain");
   journalLock=sender;holdMutex=false;
   // Explicit reinitialization may find a restored or still denied device.
   journalSession=fixtureSession;guardianNextRequest=0;replyCode=200;
   bool fresh=GuardianRefresh(0) && GuardianLoad(lease)==1;
   Check(fresh==(!audit || status==401),fixtureCase+" fresh authorization respects hard audit failures");
   if(audit && status!=401)
   {
      journalDevice=fixtureDevice=newerDevice;guardianNextRequest=0;
      Check(GuardianRefresh(0) && GuardianLoad(lease)==1 && AuditExists(),
            fixtureCase+" replacement generation keeps old device evidence");
   }
   EndSender();
}
void CheckRecovery()
{
   GuardianLease lease={};
   StartSender("lease-generation");
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1,"initial grant");
   rotateDuringHttp=true;guardianNextRequest=0;
   bool renewed=GuardianRefresh(0);
   fixtureDevice=testDevice;rotateDuringHttp=false;
   Check(renewed && GuardianLoad(lease)<0,"generation change during renewal cannot publish stale success");
   EndSender();

   StartSender("audit-restore");
   bool setup=GuardianRefresh(0) && GuardianAppend(testDevice,1,"blocked","stop");
   replyCode=401;
   Check(setup && GuardianFlushAudit(0) && journalRevoked && AuditExists() && GuardianLoad(lease)<0,
         "suspension preserves the original packet");
   journalRevoked=false;guardianNextRequest=0;
   Check(GuardianRefresh(0) && journalRevoked && !GuardianFlushAudit(10000) && auditCalls==1,
         "still refused after restart cannot resume delivery");
   journalRevoked=false;guardianNextRequest=0;replyCode=200;
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1 && GuardianFlushAudit(GetTickCount64()+10000) &&
         !AuditExists() && auditCalls==2,"restored device acknowledges the original packet");
   EndSender();

   StartSender("audit-legacy");
   string error=GuardianDeviceRoot(testDevice)+"audit-error";
   setup=GuardianAppend(testDevice,1,"blocked","stop") && GuardianWriteRecord(error,"server-401");
   Check(setup && !GuardianFlushAudit(0) && AuditExists() && auditCalls==0,"legacy 401 waits for a verified current generation");
   badReply=false;guardianNextRequest=0;bool granted=GuardianRefresh(0);
   badReply=true;
   Check(granted && GuardianFlushAudit(GetTickCount64()+10000) && FileIsExist(error) && AuditExists() &&
         GuardianLoad(lease)<0 && auditCalls==1,"legacy 401 wrong ACK keeps both records and protection blocked");
   badReply=false;
   Check(GuardianFlushAudit(GetTickCount64()+20000) && !FileIsExist(error) && !AuditExists() &&
         auditCalls==2,"legacy 401 exact same-device ACK releases only the matching marker");
   Check(GuardianRefresh(GetTickCount64()+60000) && GuardianLoad(lease)==1,
         "same device recovers verified authorization after legacy ACK");
   EndSender();

   StartSender("audit-mismatch");
   error=GuardianDeviceRoot(testDevice)+"audit-error";
   setup=GuardianAppend(testDevice,1,"blocked","stop") && GuardianWriteRecord(error,"server-401") && GuardianRefresh(0);
   rotateDuringHttp=true;
   Check(setup && GuardianFlushAudit(0) && FileIsExist(error) && AuditExists() && auditCalls==1,
         "device changed during ACK cannot clear legacy evidence");
   EndSender();

   StartSender("audit-corrupt");
   error=GuardianDeviceRoot(testDevice)+"audit-error";
   string original;
   setup=GuardianAppend(testDevice,1,"blocked","stop") && GuardianWriteRecord(error,"checksum") && GuardianRefresh(0);
   Check(setup && !GuardianFlushAudit(0) && GuardianReadRecord(error,original) && original=="checksum" &&
         AuditExists() && auditCalls==0 && GuardianLoad(lease)<0,"checksum error blocks recovery and remains intact");
   EndSender();

   StartSender("audit-conflict");
   error=GuardianDeviceRoot(testDevice)+"audit-error";
   setup=GuardianAppend(testDevice,1,"blocked","stop") && GuardianWriteRecord(error,"server-401") &&
      GuardianWriteRecord(GuardianDeviceRoot(testDevice)+"event-00000000000000000001.json",
                          "\"guardian-2\"\n{\"protocol\":1,\"events\":[]}") && GuardianRefresh(0);
   Check(setup && !GuardianFlushAudit(0) && GuardianReadRecord(error,original) && original=="server-401" &&
         AuditExists() && auditCalls==0 && GuardianLoad(lease)<0,"conflicting event never sent or deleted");
   EndSender();
   StartSender("lease-malformed");
   setup=GuardianRefresh(0);guardianNextRequest=0;badReply=holdMutex=true;
   bool attempted=GuardianRefresh(0);
   if(peer!=INVALID_HANDLE){FileClose(peer);peer=INVALID_HANDLE;}
   Check(setup && attempted && GuardianLoad(lease)<0,"invalid authorization response cannot leave an old grant after contention");
   EndSender();
}
void CheckEvidence()
{
   GuardianLease lease={};
   string evidence;
   StartSender("lease-journal");
   bool setup=GuardianRefresh(0) && GuardianLoad(lease)==1;
   peer=GuardianLock();journalRevoked=true;
   GuardianKnownConnectorFailure();
   if(peer!=INVALID_HANDLE)FileClose(peer);
   journalRevoked=false;
   Check(setup && peer!=INVALID_HANDLE && GuardianLoad(lease)<0,
         "Journal access denial blocks a peer even while the mutex is held");
   peer=INVALID_HANDLE;
   fixtureOrigin="https://other.invalid";guardianNextRequest=0;
   Check(GuardianRefresh(0) && GuardianLoad(lease)<0,"different origin cannot lift an existing denial");
   fixtureOrigin=JOURNAL_TRUSTED_ORIGIN;journalDevice=fixtureDevice=newerDevice;guardianNextRequest=0;
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1,"valid paired replacement can recover after a revoked sender");
   EndSender();

   StartSender("lease-unreadable");
   string denied=guardianRoot+"denied";
   setup=GuardianWriteRecord(denied,"unexpected") && GuardianRefresh(0);
   Check(setup && GuardianLoad(lease)<0 && GuardianReadRecord(denied,evidence) && evidence=="unexpected",
         "unknown denial record remains blocked and intact");
   EndSender();

   StartSender("lease-temp");
   denied=guardianRoot+"denied.tmp";
   setup=GuardianWriteRecord(denied,"interrupted") && GuardianRefresh(0);
   Check(setup && GuardianLoad(lease)<0 && FileIsExist(denied),"interrupted denial file cannot authorize");
   EndSender();

   StartSender("audit-empty");
   string error=GuardianDeviceRoot(testDevice)+"audit-error";
   setup=GuardianWriteRecord(error,"server-401") && GuardianRefresh(0);
   Check(setup && !GuardianFlushAudit(0) && auditCalls==0 && GuardianLoad(lease)<0 &&
         GuardianReadRecord(error,evidence) && evidence=="server-401","missing original legacy packet cannot be inferred as ACK");
   EndSender();

   StartSender("audit-harder");
   error=GuardianDeviceRoot(testDevice)+"audit-error";
   setup=GuardianAppend(testDevice,1,"blocked","stop") && GuardianWriteRecord(error,"server-401") && GuardianRefresh(0);
   replyCode=401;
   bool refused=GuardianFlushAudit(0) && journalRevoked;
   journalRevoked=false;replyCode=200;guardianNextRequest=0;
   bool restored=GuardianRefresh(0);
   replyCode=409;
   bool conflict=GuardianFlushAudit(GetTickCount64()+10000);
   replyCode=200;guardianNextRequest=0;
   Check(setup && refused && restored && conflict && GuardianRefresh(0) && !GuardianFlushAudit(GetTickCount64()+20000) &&
         auditCalls==2 && GuardianLoad(lease)<0 && FileIsExist(error) && AuditExists(),
         "permanent conflict after a repeated temporary denial is never auto-replayed");
   journalDevice=fixtureDevice=newerDevice;guardianNextRequest=0;
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1 && AuditExists() && GuardianReadRecord(error,evidence) &&
         StringFind(evidence,"server-401")>=0 && StringFind(evidence,"server-409")>=0,
         "new generation preserves both old-device denials and event");
   EndSender();

   StartSender("lease-peer-generation");
   setup=GuardianRefresh(0);guardianNextRequest=0;rotateDuringHttp=holdMutex=true;
   bool attempted=GuardianRefresh(0);
   if(peer!=INVALID_HANDLE){FileClose(peer);peer=INVALID_HANDLE;}
   fixtureDevice=testDevice;
   Check(setup && attempted && GuardianLoad(lease)<0,
         "generation mismatch plus a busy reader cannot retain the previous grant");
   EndSender();
}
void CheckUndurableDenial(const bool active)
{
   StartSender(active?"lease-io-protected":"lease-io-classic");
   GuardianLease lease={};
   string body=FixtureLease(1,active);
   bool setup=GuardianParseLease(body,testAccount,testDevice,guardianInstance,1,GetTickCount64(),(ulong)FixtureNow(),lease) &&
      SeedLease(lease,body) && GuardianLoad(lease)==(active?1:0);
   failDenialWrite=holdMutex=true;replyCode=401;
   bool attempted=GuardianRefresh(0);
   if(peer!=INVALID_HANDLE){FileClose(peer);peer=INVALID_HANDLE;}
   GuardianAttempt stale={};
   MqlTradeRequest increase={};
   Check(setup && attempted && journalStorageFailed && !FileIsExist(guardianRoot+"denied") &&
         GuardianLoad(lease)<0 && !GuardianReadyToSend(increase,stale) && !GuardianSubmissionCurrent(lease),
         fixtureCase+" sender blocks despite unavailable disk and mutex");
   int sender=journalLock;journalLock=INVALID_HANDLE;
   journalRevoked=journalStorageFailed=false;
   Check(GuardianLoad(lease)<0 && !GuardianReadyToSend(increase,stale),
         fixtureCase+" independent reader cannot use the old cache");
   journalLock=sender;journalRevoked=journalStorageFailed=true;
   failDenialWrite=holdMutex=false;
   GuardianKnownConnectorFailure();
   Check(FileIsExist(guardianRoot+"denied") && GuardianLoad(lease)<0,fixtureCase+" publisher retries after storage recovers");
   journalRevoked=journalStorageFailed=false;replyCode=200;guardianNextRequest=0;
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1,fixtureCase+" fresh verified authorization recovers");
   EndSender();
}
void CheckBusyMode()
{
   StartSender("lease-busy-reader");
   GuardianLease lease={};
   bool setup=GuardianRefresh(0) && GuardianLoad(lease)==1;
   int busy=FileOpen(guardianRoot+"mode",FILE_READ|FILE_BIN|FILE_SHARE_READ);
   failDenialWrite=true;replyCode=401;guardianNextRequest=0;
   bool received=GuardianRefresh(0);
   if(busy!=INVALID_HANDLE)FileClose(busy);
   Check(setup && received && busy!=INVALID_HANDLE && journalStorageFailed && GuardianLoad(lease)<0,
         "busy reader cannot defeat local veto");
   GuardianKnownConnectorFailure();
   int f=FileOpen(guardianRoot+"mode",FILE_READ|FILE_BIN|FILE_SHARE_READ);
   Check(f==INVALID_HANDLE && !FileIsExist(guardianRoot+"mode.tmp"),
         "denial retries shared veto without writing through the exclusive guard");
   if(f!=INVALID_HANDLE)FileClose(f);
   failDenialWrite=false;
   GuardianKnownConnectorFailure();journalStorageFailed=journalRevoked=false;
   replyCode=200;guardianNextRequest=0;
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1,"recovered mode is readable after the guard closes");
   failDenialWrite=true;replyCode=401;guardianNextRequest=0;
   received=GuardianRefresh(0);
   GuardianClientShutdown();
   f=FileOpen(guardianRoot+"mode",FILE_READ|FILE_BIN|FILE_SHARE_READ);
   bool released=f!=INVALID_HANDLE;
   if(released)FileClose(f);
   failDenialWrite=false;journalStorageFailed=journalRevoked=false;
   Check(received && released && GuardianLoad(lease)<0,"shutdown releases read guard and preserves unknown mode");
   GuardianAttempt stale={};MqlTradeRequest increase={};
   Check(!GuardianReadyToSend(increase,stale) && !GuardianSubmissionCurrent(lease),
         "unknown mode still denies previously prepared increases after shutdown");
   EndSender();
}
void CheckFinalMode()
{
   StartSender("lease-mode");
   GuardianLease lease={};
   GuardianAttempt linked={};MqlTradeRequest increase={};
   bool setup=GuardianRefresh(0) && GuardianLoad(lease)==1;
   Check(setup && GuardianSubmissionCurrent(lease) && !GuardianReadyToSend(increase,linked),
         "classic attempt does not inherit a newly protected mode");
   string path=guardianRoot+"mode";
   fixtureEnabled=false;
   Check(GuardianWriteRecord(path,"classic") && GuardianReadyToSend(increase,linked) &&
         !GuardianSubmissionCurrent(lease),"protected attempt does not inherit a newly classic mode");
   Check(GuardianWriteRecord(path+".tmp","unknown") && !GuardianReadyToSend(increase,linked) &&
         !GuardianSubmissionCurrent(lease),"mode change in progress blocks prepared increases");
   fixtureEnabled=true;EndSender();
   StartSender("lease-damaged");
   Check(JournalWriteText(guardianRoot+"mode","corrupt") && !GuardianReadyToSend(increase,linked) &&
         !GuardianSubmissionCurrent(lease),"damaged mode blocks prepared increases");
   EndSender();
   StartSender("lease-missing");
   Check(!GuardianReadyToSend(increase,linked) && !GuardianSubmissionCurrent(lease),
         "missing mode refuses linked attempts");
   fixtureEnabled=false;
   Check(GuardianReadyToSend(increase,linked) && !GuardianSubmissionCurrent(lease),
         "unused classic account still accepts an authorized operator action");
   linked.linked=true;
   Check(!GuardianReadyToSend(increase,linked),"previously linked classic attempt requires its mode marker");
   fixtureEnabled=true;
   EndSender();
}
void CheckInterruptedEvidence()
{
   StartSender("lease-interrupted");
   GuardianLease lease={};
   bool setup=GuardianRefresh(0) && GuardianLoad(lease)==1;
   interruptedState=true;guardianNextRequest=0;
   Check(setup && GuardianRefresh(0) && GuardianLoad(lease)<0,"interrupted sender generation blocks renewal");
   interruptedState=false;EndSender();

   StartSender("lease-conflicting-file");
   setup=GuardianRefresh(0);guardianNextRequest=0;
   failDenialWrite=true;replyCode=401;
   bool denied=GuardianRefresh(0);
   failDenialWrite=false;
   string path=guardianRoot+"denied",contents;
   bool conflict=JournalWriteText(path,"corrupt");
   GuardianKnownConnectorFailure();GuardianClientShutdown();
   Check(setup && denied && conflict && JournalReadText(path,contents) && contents=="corrupt" &&
         GuardianLoad(lease)<0,"retry and shutdown preserve conflicting denial evidence");
   EndSender();
}
void CheckLostGrant(const string label,const bool active,const bool mismatch)
{
   StartSender(label);
   GuardianLease previous={};
   string body=FixtureLease(1,active);ulong first=0;
   bool setup=GuardianNextSequence(testDevice,first) && first==1 &&
      GuardianParseLease(body,testAccount,testDevice,guardianInstance,1,GetTickCount64(),(ulong)FixtureNow(),previous) &&
      SeedLease(previous,body) && GuardianLoad(previous)==(active?1:0);
   holdMutex=true;fixturePolicy=2;foreignAccount=mismatch;
   ulong now=GetTickCount64();
   bool attempted=GuardianRefresh(now);
   bool busy=peer!=INVALID_HANDLE;
   if(busy){FileClose(peer);peer=INVALID_HANDLE;}
   int sender=journalLock;journalLock=INVALID_HANDLE;
   GuardianLease check={};
   GuardianAttempt stale={};stale.linked=true;
   MqlTradeRequest increase={};
   bool blocked=GuardianLoad(check)<0 && !GuardianReadyToSend(increase,stale) &&
      (!active || !GuardianSubmissionCurrent(previous));
   Check(setup && attempted && busy && blocked,label+" blocks stale authority on a lost 200");
   journalLock=sender;holdMutex=false;
   bool renewed=GuardianRefresh(now+2000);
   Check(renewed && (mismatch?GuardianLoad(check)<0:
      GuardianLoad(check)==1 && check.policy==2 && check.sequence>first),label+" requires a freshly verified grant");
   EndSender();
}
void CheckPublication()
{
   StartSender("lease-publication");
   GuardianLease lease={};
   string path=guardianRoot+"denied";
   bool setup=GuardianRefresh(0) && GuardianLoad(lease)==1 && GuardianWriteRecord(path+".tmp","in progress");
   publishDuringRead=true;
   bool stopped=!GuardianSubmissionCurrent(lease);
   if(publishDuringRead)FileMove(path+".tmp",0,path,FILE_REWRITE);
   publishDuringRead=false;
   Check(setup && stopped && FileIsExist(path) && GuardianLoad(lease)<0,"temporary to final rename cannot hide continuous denial");
   EndSender();
}
void CheckObservationReads()
{
   StartSender("audit-property-reads");
   GuardianLease lease={};
   string body=FixtureLease(1,true),root=GuardianDeviceRoot(testDevice),value;
   bool setup=journalLock!=INVALID_HANDLE && root!="" &&
      GuardianParseLease(body,testAccount,testDevice,guardianInstance,1,GetTickCount64(),(ulong)FixtureNow(),lease) &&
      SeedLease(lease,body) && GuardianLoad(lease)==1;
   string position=root+"seen-"+JournalHash("position-88-missing-stop");
   string order=root+"seen-"+JournalHash("order-67-missing-stop");
   ulong now=GetTickCount64();guardianObserveAt=0;
   observedTime=100000;
   observationPass=4;GuardianObserveExternal(now);
   Check(setup && GuardianReadRecord(root+"external-cursor",value) && value=="99100" &&
      GuardianReadRecord(root+"event-sequence",value) && value=="2","first unavailable reason retains the initial history bound");
   EndSender();
   StartSender("audit-property-reads");
   observedTime+=5;guardianObserveAt=0;
   observationPass=1;GuardianObserveExternal(now);
   Check(setup && !FileIsExist(position) && !FileIsExist(order) &&
      GuardianReadRecord(root+"external-cursor",value) && value=="99100" &&
      GuardianReadRecord(root+"event-sequence",value) && value=="3","unknown stops and unreadable deal preserve external activity only");
   observedTime+=5;observationPass=2;GuardianObserveExternal(now+5000);
   Check(!FileIsExist(position) && !FileIsExist(order) &&
      GuardianReadRecord(root+"external-cursor",value) && value=="100010" &&
      GuardianReadRecord(root+"seen-"+JournalHash("deal-101-external"),value) && value=="deal-101-external" &&
      GuardianReadRecord(root+"event-sequence",value) && value=="3","positive stops and a verified exit advance history without violations");
   observationPass=3;GuardianObserveExternal(now+10000);
   Check(FileIsExist(position) && FileIsExist(order) &&
      GuardianReadRecord(root+"event-sequence",value) && value=="5","confirmed missing position and pending stops each produce a violation");
   observationPass=0;observedTime=0;guardianObserveAt=0;
   EndSender();
}
void CheckAuditCapacity()
{
   StartSender("audit-capacity");
   GuardianLease lease={};
   string body=FixtureLease(1,true),root=GuardianDeviceRoot(testDevice),value;
   bool setup=journalLock!=INVALID_HANDLE && root!="" &&
      GuardianParseLease(body,testAccount,testDevice,guardianInstance,1,GetTickCount64(),(ulong)FixtureNow(),lease) &&
      SeedLease(lease,body) && GuardianLoad(lease)==1;
   for(int i=0;i<GUARDIAN_OUTBOX_LIMIT;i++)
      setup=setup && GuardianAppend(testDevice,1,"blocked","stop");
   int budget=GUARDIAN_OBSERVE_BUDGET;
   bool held=setup && GuardianObserveOnce(lease,"order-42-external","external","external",42,budget) &&
      GuardianObserveOnce(lease,"order-42-missing-stop","violation","stop",42,budget) &&
      GuardianObserveOnce(lease,"order-42-external","external","external",42,budget) &&
      GuardianAuditWaiting(root) && !FileIsExist(root+"audit-error") && GuardianLoad(lease)<0;
   Check(held,"full audit queue preserves external evidence and blocks increases");
   if(held)
   {
      ulong now=GetTickCount64();
      bool drained=GuardianFlushAudit(now) && GuardianFlushAudit(now+5000) && GuardianFlushAudit(now+10000);
      Check(budget==GUARDIAN_OBSERVE_BUDGET-2 && drained && !FileIsExist(root+"audit-error"),
         "repeated external observation uses one waiting slot and never stalls ACKs");
      string names[],first,second;
      Check(drained && auditCalls==3 && !GuardianAuditWaiting(root) && GuardianLoad(lease)==1 &&
         GuardianAuditFiles(root,names) && ArraySize(names)==GUARDIAN_OUTBOX_LIMIT-1 &&
         GuardianReadRecord(root+"event-sequence",value) && value=="18" &&
         GuardianReadRecord(root+"event-00000000000000000017.json",first) && StringFind(first,"\"kind\":\"external\"")>=0 &&
         GuardianReadRecord(root+"event-00000000000000000018.json",second) && StringFind(second,"\"kind\":\"violation\"")>=0 &&
         GuardianReadRecord(root+"seen-"+JournalHash("order-42-missing-stop"),value) && value=="order-42-missing-stop",
         "matching ACKs recover capacity without dropping a vanished order or its stop violation");
   }
   EndSender();
}
void CheckInterruptedObservation(const bool full,const bool missingHead)
{
   StartSender(!full?"audit-direct":(missingHead?"audit-capacity-damaged":"audit-capacity-intact"));
   GuardianLease lease={};
   string body=FixtureLease(1,true),root=GuardianDeviceRoot(testDevice),value;
   bool setup=journalLock!=INVALID_HANDLE && root!="" &&
      GuardianParseLease(body,testAccount,testDevice,guardianInstance,1,GetTickCount64(),(ulong)FixtureNow(),lease) &&
      SeedLease(lease,body) && GuardianLoad(lease)==1;
   if(full)
      for(int i=0;i<GUARDIAN_OUTBOX_LIMIT;i++)setup=setup && GuardianAppend(testDevice,1,"blocked","stop");
   string key="order-73-external",seen=root+"seen-"+JournalHash(key);
   string head=root+"event-00000000000000000002.json";
   int budget=GUARDIAN_OBSERVE_BUDGET;
   ulong now=GetTickCount64();
   // Stop after writing the immutable event, before sequence and seen.
   interruptAfterCopy=root+(full?"event-00000000000000000017.json":"event-00000000000000000001.json");
   bool recorded=setup && GuardianObserveOnce(lease,key,"external","external",73,budget);
   bool stopped=setup && (full?(recorded && GuardianFlushAudit(now) && !GuardianFlushAudit(now+5000)):!recorded) &&
      interruptAfterCopy=="" && GuardianAuditWaiting(root) && !FileIsExist(seen) && !FileIsExist(root+"audit-error");
   interruptAfterCopy="";
   if(missingHead)stopped=stopped && FileDelete(head);
   bool sent=stopped && GuardianFlushAudit(now+10000);
   if(missingHead)
      Check(stopped && !sent && auditCalls==1 && GuardianAuditWaiting(root) && !FileIsExist(seen) &&
         GuardianReadRecord(root+"audit-error",value) && value=="external-waiting" && GuardianLoad(lease)<0,
         "missing unacknowledged head after copy stops delivery and keeps evidence");
   else
      Check(sent && auditCalls==(full?2:1) && !GuardianAuditWaiting(root) && GuardianLoad(lease)==1 &&
         GuardianReadRecord(seen,value) && value==key && GuardianObserveOnce(lease,key,"external","external",73,budget) &&
         GuardianReadRecord(root+"event-sequence",value) && value==(full?"17":"1") && !FileIsExist(head),
         full?"intact queue resumes at the next unacknowledged head":"interrupted external observation keeps one event ID");
   EndSender();
}
// Damage an ordinary, completed queue only inside this run's test folder.
// Its external observation has already been marked seen and cannot be rebuilt.
void CheckAuditSuffix(const string fault)
{
   StartSender("audit-suffix-"+fault);
   GuardianLease lease={};
   string body=FixtureLease(1,true),root=GuardianDeviceRoot(testDevice);
   string key="order-73-external",value,seen=root+"seen-"+JournalHash(key);
   string first=root+"event-00000000000000000001.json";
   string middle=root+"event-00000000000000000002.json";
   string last=root+"event-00000000000000000003.json";
   int budget=GUARDIAN_OBSERVE_BUDGET;
   bool setup=journalLock!=INVALID_HANDLE && root!="" &&
      GuardianParseLease(body,testAccount,testDevice,guardianInstance,1,GetTickCount64(),(ulong)FixtureNow(),lease) &&
      SeedLease(lease,body) && GuardianLoad(lease)==1 && GuardianAppend(testDevice,1,"blocked","stop") &&
      GuardianObserveOnce(lease,key,"external","external",73,budget) && GuardianAppend(testDevice,1,"blocked","stop") &&
      !GuardianAuditWaiting(root) && GuardianReadRecord(seen,value) && value==key;
   ulong now=GetTickCount64();
   if(fault=="prefix")
   {
      Check(setup && GuardianFlushAudit(now) && !FileIsExist(first) && FileIsExist(middle) &&
            GuardianFlushAudit(now+5000) && GuardianFlushAudit(now+10000) && auditCalls==3 &&
            !FileIsExist(last) && GuardianAppend(testDevice,1,"blocked","stop") && GuardianLoad(lease)==1,
            "a valid acknowledged prefix drains and can append again");
   }
   else
   {
      if(fault=="middle")setup=setup && FileDelete(middle);
      if(fault=="tail")setup=setup && FileDelete(last);
      if(fault=="head")setup=setup && FileDelete(first);
      if(fault=="sequence")setup=setup && FileDelete(root+"event-sequence");
      if(fault=="cursor")setup=setup && JournalWriteText(root+"event-ack","bad");
      Check(setup && !GuardianFlushAudit(now) && auditCalls==0 && GuardianLoad(lease)<0 &&
            journalAuditIncomplete && GuardianReadRecord(seen,value) && value==key &&
            FileIsExist(first)==(fault!="head") && FileIsExist(middle)==(fault!="middle") &&
            FileIsExist(last)==(fault!="tail") && !GuardianAppend(testDevice,1,"blocked","stop"),
            "ordinary audit preserves damaged queue and stops delivery "+fault);
   }
   EndSender();
}
void CheckLegacyChain(const string fault)
{
   StartSender("audit-chain-"+fault);
   journalRoot=FixtureRoot();
   string root=GuardianDeviceRoot(testDevice),marker=root+"audit-error";
   string head=root+"event-00000000000000000001.json",tail=root+"event-00000000000000000002.json";
   bool setup=GuardianAppend(testDevice,1,"blocked","stop") && GuardianAppend(testDevice,1,"blocked","stop");
   if(fault=="paged")
      for(int i=2;i<9;i++)setup=setup && GuardianAppend(testDevice,1,"blocked","stop");
   setup=setup && GuardianWriteRecord(marker,"server-401");
   if(fault=="missing-head")setup=setup && FileDelete(head);
   if(fault=="missing-tail")setup=setup && FileDelete(tail);
   if(fault=="corrupt-tail")setup=setup && JournalWriteText(tail,"unreadable");
   if(fault=="missing-sequence")setup=setup && FileDelete(root+"event-sequence");
   if(fault=="paged")
   {
      Check(setup && GuardianRefresh(0) && !GuardianFlushAudit(0) && FileIsExist(head) && auditCalls==0 &&
            GuardianFlushAudit(2000) && auditCalls==1 && FileIsExist(tail),"legacy inspection runs in bounded pages");
   }
   else if(fault=="complete")
   {
      Check(setup && GuardianRefresh(0) && GuardianFlushAudit(0) && auditCalls==1 && !FileIsExist(head) &&
         !FileIsExist(marker) && FileIsExist(tail),"legacy complete chain releases only the acknowledged head");
   }
   else
   {
      bool headPresent=FileIsExist(head),tailPresent=FileIsExist(tail);
      GuardianLease lease={};
      Check(setup && GuardianRefresh(0) && !GuardianFlushAudit(0) && auditCalls==0 && GuardianLoad(lease)<0 &&
         FileIsExist(marker) && headPresent==FileIsExist(head) && tailPresent==FileIsExist(tail),
         "legacy incomplete evidence retained "+fault);
      string hint;
      Check(StringFind(JournalRoleCaption(hint),"incompleta")>=0 && StringFind(hint,"Conserva")>=0,
            "legacy incomplete evidence guidance "+fault);
   }
   journalRoot="";EndSender();
}
void CheckCommit(const string label,const bool active,const bool denyMode,const bool denyLease,const bool legacy)
{
   StartSender(label);
   GuardianLease previous={};
   string body=FixtureLease(1,active);ulong first=0;
   bool setup=GuardianNextSequence(testDevice,first) && first==1 &&
      GuardianParseLease(body,testAccount,testDevice,fixtureInstance,1,GetTickCount64(),(ulong)FixtureNow(),previous) &&
      SeedLease(previous,body) && GuardianLoad(previous)==(active?1:0);
   if(legacy)setup=setup && GuardianAppend(testDevice,1,"blocked","stop") &&
      GuardianWriteRecord(GuardianDeviceRoot(testDevice)+"audit-error","server-401");
   failModeWrite=denyMode;failLeaseWrite=denyLease;fixturePolicy=2;
   bool sent=GuardianRefresh(0);
   GuardianLease check={};
   bool blocked=GuardianLoad(check)<0;
   int sender=journalLock;journalLock=INVALID_HANDLE;
   GuardianAttempt stale={};stale.linked=true;
   MqlTradeRequest increase={};
   Check(setup && sent && blocked && GuardianLoad(check)<0 && !GuardianReadyToSend(increase,stale) &&
      !GuardianSubmissionCurrent(previous),label+" failed commit blocks sender and peer");
   journalLock=sender;failModeWrite=failLeaseWrite=false;
   if(legacy)
      Check(GuardianFlushAudit(0) && auditCalls==1 && !AuditExists() && GuardianLoad(check)<0,
            "legacy ACK alone cannot lift a failed change to protected mode");
   Check(GuardianRefresh(GetTickCount64()+60000) && GuardianLoad(check)==1 && check.policy==2,
         label+" complete publication restores authorization");
   EndSender();
}
void CheckStartup(const string label,const bool active,const bool busy,const bool damaged)
{
   StartSender(label);
   GuardianLease previous={};
   string body=FixtureLease(1,active);ulong first=0;
   bool setup=GuardianNextSequence(testDevice,first) &&
      GuardianParseLease(body,testAccount,testDevice,fixtureInstance,1,GetTickCount64(),(ulong)FixtureNow(),previous) &&
      SeedLease(previous,body) && GuardianLoad(previous)==(active?1:0);
   if(busy)peer=GuardianLock();
   failLeaseWrite=!busy;
   if(damaged){journalStorageFailed=true;journalDevice="";}
   GuardianClientInit();
   bool contended=!busy || peer!=INVALID_HANDLE;
   if(peer!=INVALID_HANDLE){FileClose(peer);peer=INVALID_HANDLE;}
   int sender=journalLock;journalLock=INVALID_HANDLE;journalStorageFailed=false;
   bool shouldBlock=active || damaged;
   Check(setup && contended && GuardianLoad(previous)==(shouldBlock?-1:0),label+" startup cache handling");
   journalLock=sender;failLeaseWrite=false;journalDevice=fixtureDevice=testDevice;
   Check(GuardianRefresh(0) && GuardianLoad(previous)==1,label+" verified recovery");
   EndSender();
}
void CheckReadOnlyUpgrade()
{
   StartSender("lease-readonly-classic");
   GuardianLease previous={};
   string body=FixtureLease(1,false);ulong first=0;
   bool setup=GuardianNextSequence(testDevice,first) &&
      GuardianParseLease(body,testAccount,testDevice,fixtureInstance,1,GetTickCount64(),(ulong)FixtureNow(),previous) &&
      SeedLease(previous,body) && GuardianLoad(previous)==0;
   failModeWrite=failLeaseWrite=failDenialWrite=true;
   bool attempted=GuardianRefresh(0);
   bool blocked=journalStorageFailed && GuardianLoad(previous)<0;
   int sender=journalLock;journalLock=INVALID_HANDLE;journalStorageFailed=false;
   Check(setup && attempted && blocked && GuardianLoad(previous)<0,
         "failed protected commit and denial writes make stale classic unreadable to both charts");
   journalLock=sender;journalStorageFailed=true;
   failModeWrite=failLeaseWrite=failDenialWrite=false;
   GuardianKnownConnectorFailure();
   guardianNextRequest=0;journalStorageFailed=false;
   Check(GuardianRefresh(0) && GuardianLoad(previous)==1,"read-only fallback allows a fresh protected commit after repair");
   EndSender();
}
bool PeerClassic(const bool expected)
{
   bool enabled=fixtureEnabled;
   int saved=journalLock;journalLock=INVALID_HANDLE;fixtureEnabled=false;
   GuardianLease lease={};
   bool loaded=GuardianLoad(lease)==0;
   string caption=GuardianStatusCaption();
   MqlTradeRequest increase={};GuardianAttempt attempt={};GuardianAttempt stale={};
   bool ready=GuardianReadyToSend(increase,stale);
   bool allowed=GuardianBegin(increase,attempt);
   if(allowed)GuardianRelease(attempt);
   journalLock=saved;fixtureEnabled=enabled;
   return loaded==expected && ready==expected && allowed==expected &&
      caption==(expected?"":"Guardian: bloqueado");
}
void CheckPartialRestore(const string state)
{
   StartSender("lease-restore-"+state);
   bool setup=true;
   if(state=="orphan" || state=="binding")
      setup=GuardianWriteRecord(guardianRoot+"account-"+testDevice,testAccount);
   if(state=="binding" || state=="unused")setup=setup && GuardianInvalidate();
   if(state=="damaged")setup=JournalWriteText(guardianRoot+"lease","unreadable");
   if(state=="interrupted")setup=GuardianWriteRecord(guardianRoot+"lease.tmp","unknown");
   if(state=="previous" || state=="classic")
   {
      GuardianLease lease={};
      string body=FixtureLease(1,state=="previous");
      setup=GuardianParseLease(body,testAccount,testDevice,fixtureInstance,1,GetTickCount64(),(ulong)FixtureNow(),lease) &&
         SeedLease(lease,body) && (state=="classic" || FileDelete(guardianRoot+"mode"));
   }
   bool classic=state=="empty" || state=="unused" || state=="classic";
   if(classic && state!="classic")journalDevice=journalToken="";
   Check(setup && PeerClassic(classic),"disabled reader before restart "+state);
   GuardianClientInit();
   Check(setup && PeerClassic(classic),"disabled reader after restart "+state);
   EndSender();
}
void CheckModePublication()
{
   StartSender("lease-mode-rename");fixtureEnabled=false;
   string path=guardianRoot+"mode";
   GuardianAttempt stale={};MqlTradeRequest increase={};
   bool setup=GuardianWriteRecord(path+".tmp","protected");
   publishModeDuringRead=true;
   bool refused=!GuardianReadyToSend(increase,stale);
   if(publishModeDuringRead)FileMove(path+".tmp",0,path,FILE_REWRITE);
   publishModeDuringRead=false;fixtureEnabled=true;
   Check(setup && refused && FileIsExist(path),"first mode publication never appears unlinked");
   EndSender();
}
void CheckOnlineAccess()
{
   fakeIdentity=JournalIdentity();
   StartSender("lease-online");
   JournalResetActivation();
   // A valid standalone claim cannot substitute for Journal contact.
   ChuInitializeLicense(true);
   chuVerified=CHU_LICENSE_VALID;chuClaims.account=0;chuClaims.expires=0;
   Check(!ChuRequireEntryLicense(),"saved bearer and standalone claims do not activate online mode");
   pairDevice=testDevice;journalNextHttp=0;
   bool resumed=JournalResume(0);
   Check(resumed && !ChuRequireEntryLicense(),"resumed activation still waits for connection");
   heartbeatStatus=200;journalNextHttp=0;
   Check(JournalHeartbeat(0) && ChuRequireEntryLicense(),"matching online heartbeat activates this terminal");
   GuardianLease lease={};
   Check(GuardianLoad(lease)<0 && GuardianRefresh(0) && GuardianLoad(lease)==1 &&
      GuardianSubmissionCurrent(lease),"admission needs a matching protected confirmation");
   int lock=journalLock;journalLock=INVALID_HANDLE;
   Check(ChuRequireEntryLicense() && GuardianSubmissionCurrent(lease),"a peer on this account shares current permission");
   fixtureDevice=newerDevice;
   Check(!ChuRequireEntryLicense(),"a different device cannot borrow the heartbeat");
   fixtureDevice=testDevice;journalLock=lock;
   JournalWithdraw();journalNextHttp=0;
   Check(!GuardianSubmissionCurrent(lease) && GuardianStatusCaption()=="Guardian: bloqueado",
      "contact loss withdraws the cached grant and caption");
   fixtureSession="33333333-3333-4333-8333-333333333333";
   bool readmitted=JournalResume(0);journalNextHttp=0;
   readmitted=readmitted && JournalHeartbeat(0) && ChuRequireEntryLicense();
   journalLock=INVALID_HANDLE;
   Check(readmitted && !GuardianSubmissionCurrent(lease) && GuardianStatusCaption()=="Guardian: bloqueado",
      "peer heartbeat alone cannot revive the protected lease");
   journalLock=lock;guardianNextRequest=0;
   fixtureSession=initialSession;
   Check(GuardianRefresh(0) && !GuardianSubmissionCurrent(lease),"delayed prior-session response denied");
   fixtureSession=journalSession;guardianNextRequest=0;
   GuardianLease renewed={};
   Check(GuardianRefresh(0) && GuardianLoad(renewed)==1 && renewed.sequence>lease.sequence &&
      !GuardianSubmissionCurrent(lease) && GuardianSubmissionCurrent(renewed),
      "fresh policy cannot reauthorize an interrupted pending replacement");
   offerClassic=true;guardianNextRequest=0;
   Check(GuardianRefresh(0) && GuardianLoad(renewed)==0,"current classic configuration confirmed");
   JournalWithdraw();journalNextHttp=0;
   Check(JournalHeartbeat(0) && ChuRequireEntryLicense() && GuardianLoad(renewed)<0 &&
      !GuardianAccessCurrent(false),"cached classic mode cannot authorize a reconnect");
   offerClassic=false;
   heartbeatStatus=403;journalNextHttp=0;
   Check(JournalHeartbeat(0) && !ChuRequireEntryLicense() && ChuRequireProtectiveStop(1,100,101) &&
         !ChuRequireProtectiveStop(1,100,99),"refusal blocks increases and preserves stop improvements");
   heartbeatStatus=401;JournalWithdraw();EndSender();fakeIdentity="fixture-account";
}
void CheckPairing(const bool replace)
{
   StartSender(replace?"lease-device-switch":"lease-first-pair");
   GuardianLease previous={};
   string body=FixtureLease(1,false);
   bool setup=!replace || (GuardianParseLease(body,testAccount,testDevice,fixtureInstance,1,
      GetTickCount64(),(ulong)FixtureNow(),previous) && SeedLease(previous,body));
   if(!replace)journalDevice=journalToken="";
   StringInit(syntheticCode,43,'a');pairDevice=replace?newerDevice:testDevice;
   journalCodeHash="";pairStatus=401;
   Check(setup && !JournalStartActivation(0) && PeerClassic(true),fixtureCase+" rejected pairing does not invent a link");
   pairStatus=201;
   bool activated=JournalStartActivation(0);
   JournalResetActivation();
   syntheticCode="";
   bool loaded=activated && JournalLoadPending();
   // On replacement simulate a committed pairing whose reply never arrived.
   if(replace)
   {
      pairStatus=401;
      loaded=loaded && !JournalPair(0);
   }
   bool linked=loaded && JournalPair(0);
   fixtureDevice=pairDevice;replyCode=503;
   Check(linked && GuardianRefresh(0) && PeerClassic(false),fixtureCase+" paired but unconfirmed holds both charts");
   replyCode=200;guardianNextRequest=0;
   Check(GuardianRefresh(0) && GuardianLoad(previous)==1 && previous.device==pairDevice,
         fixtureCase+" current generation receives its own policy");
   syntheticCode="";EndSender();
}
void CheckLegacyEscalation(const int status,const bool storage)
{
   StartSender((storage?"audit-storage-":"audit-prior-")+IntegerToString(status));
   string error=GuardianDeviceRoot(testDevice)+"audit-error";
   bool setup=GuardianAppend(testDevice,1,"blocked","stop") && GuardianWriteRecord(error,"server-401");
   journalDevice=storage?"":newerDevice;journalStorageFailed=storage;journalRevoked=!storage;
   GuardianKnownConnectorFailure();
   journalDevice=fixtureDevice=testDevice;journalStorageFailed=journalRevoked=false;
   bool granted=GuardianRefresh(0);
   replyCode=status;
   bool conflict=GuardianFlushAudit(0);
   replyCode=200;guardianNextRequest=0;
   GuardianLease lease={};
   Check(setup && granted && conflict && GuardianRefresh(0) && !GuardianFlushAudit(GetTickCount64()+10000) &&
         GuardianLoad(lease)<0 && AuditExists() && FileIsExist(error) && auditCalls==1,
         fixtureCase+" verified replay escalates a permanent refusal");
   EndSender();
}
void CheckUnwritableFirstLink()
{
   StartSender("lease-pair-storage");
   journalDevice=journalToken=journalCodeHash="";
   GuardianClientInit();
   string value;
   bool setup=GuardianReadRecord(guardianRoot+"lease",value) && value=="invalid" && PeerClassic(true);
   StringInit(syntheticCode,43,'a');pairDevice=testDevice;pairStatus=201;
   failDenialWrite=true;
   bool accepted=JournalStartActivation(0) && JournalPair(0);
   Check(setup && accepted && journalStorageFailed && PeerClassic(false),
         "new link cannot reuse unused startup state while denial storage is unavailable");
   failDenialWrite=false;GuardianKnownConnectorFailure();
   GuardianLease lease={};
   journalStorageFailed=false;
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1,"initial policy can recover after link storage repair");
   syntheticCode="";EndSender();
}
void CheckLegacyLink()
{
   StartSender("lease-old-link");
   journalDevice=journalToken="";stateReads=0;
   string path=JournalSyncFolder(JournalHash(fakeIdentity+"|"+fixtureOrigin))+"state";
   legacyState=path;
   int saved=journalLock;journalLock=INVALID_HANDLE;
   fixtureEnabled=false;journalIdentity="";
   GuardianClientInit();
   Check(PeerClassic(false) && stateReads==0,"disabled-first exact origin blocks without reading device contents");
   legacyState=path+".tmp";
   Check(PeerClassic(false) && stateReads==0,"incomplete same-origin publication is not unlinked");
   legacyState=path;
   fixtureOrigin="https://other.invalid";
   Check(PeerClassic(true) && stateReads==0,"other origins are never probed for credentials");
   legacyState=JournalSyncFolder(JournalHash(fakeIdentity+"|"+fixtureOrigin))+"state";
   Check(!JournalOriginValid(fixtureOrigin) && PeerClassic(false) && stateReads==0,
         "saved earlier HTTPS origin holds without authorizing traffic");
   legacyState+=".tmp";
   Check(PeerClassic(false) && stateReads==0,"interrupted earlier HTTPS state also holds");
   legacyState=path;fixtureOrigin="";
   Check(PeerClassic(true) && stateReads==0,"empty origin does not search for a device");
   fixtureOrigin=JOURNAL_TRUSTED_ORIGIN;fakeIdentity="second-account";GuardianClientInit();
   Check(PeerClassic(true) && stateReads==0,"another account does not inherit legacy link evidence");
   fakeIdentity="fixture-account";GuardianClientInit();
   Check(PeerClassic(false) && stateReads==0,"switching back restores the exact state hold");
   Check(guardianRoot==CaseFolder() && GuardianWriteRecord(CaseFolder()+"mode","classic") && PeerClassic(true),
         "confirmed classic remains independent of network availability");
   journalLock=saved;legacyState="";fixtureEnabled=true;EndSender();
}
// Rehearse the original device and packet layout in this run's private
// folder. The connector uses the fixture label, network and lock adapters.
void CheckQueueContinuity()
{
   fixtureOrigin=JOURNAL_TRUSTED_ORIGIN;fixtureEnabled=true;
   string identity=JournalIdentity(),scope=JournalHash(identity+"|"+fixtureOrigin);
   string original=CSM_FILES+"CSJ\\sync-"+scope+"\\";
   journalRoot=runFolder+original;
   journalDevice=testDevice;StringInit(journalToken,43,'a');StringInit(journalCodeHash,64,'b');
   journalVersion=7;journalHistoryStart=1000;journalCursor=2000;journalAuditCursor=1000;
   JournalPacket sent={},saved={};
   sent.endpoint="sync/events";sent.ids="[]";sent.cursor=3000;sent.audit=1000;
   sent.checkpoint="{\"start_ms\":\"2000000\",\"end_ms\":\"3000000\"}";
   sent.body="{\"protocol\":1,\"events\":[],\"checkpoint\":"+sent.checkpoint+"}";
   journalStorageFailed=false;journalQueueBytes=0;ArrayResize(journalQueueFiles,0);
   bool seeded=JournalSaveState() && JournalPutPacket(7,sent);
   JournalInit();
   bool matched=journalRoot==original && journalLock==INVALID_HANDLE;
   journalRoot=runFolder+journalRoot;
   Check(seeded && matched && JournalLoadState() && journalDevice==testDevice && journalVersion==7 &&
         journalCursor==2000 && JournalLoadQueue() && JournalReadPacket(saved) && saved.body==sent.body &&
         saved.checkpoint==sent.checkpoint && saved.cursor==3000,"same approved origin resumes the original queue");
}
void CheckUnavailableIdentity()
{
   fixtureCase="lease-identity";fixtureEnabled=false;
   MqlTradeRequest increase={};GuardianAttempt initial={},other={};
   increase.action=TRADE_ACTION_DEAL;increase.type=ORDER_TYPE_BUY;
   increase.symbol=_Symbol;increase.volume=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   increase.price=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   increase.sl=SymbolInfoDouble(_Symbol,SYMBOL_BID)-100*_Point;
   Check(GuardianBegin(increase,initial) && GuardianReadyToSend(increase,initial) &&
         GuardianStatusCaption()=="","known unused account allows classic entry");
   fakeIdentity="";unscopedProbes=stateReads=0;
   Check(!GuardianBegin(increase,other),"missing identity blocks initiation with reporting off");
   Check(!GuardianReadyToSend(increase,initial),"missing identity stops a previously allowed classic entry");
   Check(GuardianStatusCaption()=="Guardian: bloqueado","missing identity shows a blocked account");
   Check(unscopedProbes==0 && stateReads==0,"missing identity never probes unrelated state");
   fakeIdentity="fixture-account";fixtureEnabled=true;
}
void CheckStartupIdentity(const bool switchAccount)
{
   // The Journal sender has already locked this account. Only the Guardian
   // startup lookup fails. The later heartbeat uses the connector's identity.
   fakeIdentity=JournalIdentity();
   StartSender(switchAccount?"lease-start-switch":"lease-start-identity");
   string known=guardianRoot;
   bool setup=journalLock!=INVALID_HANDLE && GuardianWriteRecord(known+"mode","classic");
   guardianRoot=guardianInstance="";fakeIdentity="";
   GuardianClientInit();
   if(switchAccount)
   {
      string original=fixtureCase;
      fakeIdentity="other-account";fixtureCase="lease-start-foreign";
      string other=runFolder+fixtureCase+"\\";
      GuardianKnownConnectorFailure();
      Check(!GuardianRefresh(0) && !FileIsExist(other+"denied") &&
            !FileIsExist(other+"lease") && !FileIsExist(other+"mode"),
            "startup retry cannot transfer sender authorization to a different account");
      guardianObserveAt=guardianConsumptionAt=guardianRecoverAt=0;
      GuardianRecoverOnTimer(0);GuardianObserveExternal(0);GuardianPublishConsumption(0);
      Check(!FileIsExist(other+"mutex"),"sender timers never acquire a different account's mutex");
      fixtureCase=original;
   }
   fakeIdentity=journalIdentity;
   fixtureInstance=JournalHash("fixture-terminal|"+fakeIdentity);
   replyCode=503;GuardianKnownConnectorFailure();GuardianRefresh(0);
   journalNextHttp=journalHeartbeatAt=0;
   JournalHeartbeat(0);GuardianKnownConnectorFailure();
   Check(setup && journalRevoked,"startup lookup loss followed by heartbeat refusal");
   GuardianLease lease={};
   Check(GuardianLoad(lease)<0 && GuardianStatusCaption()=="Guardian: bloqueado",
         "startup lookup loss cannot hide a denial from the sender");
   Check(PeerClassic(false),"startup lookup loss cannot hide a denial from a peer");
   journalRevoked=false;replyCode=200;guardianNextRequest=0;journalSession=fixtureSession;
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1,"startup identity recovery accepts a fresh policy");
   EndSender();fakeIdentity="fixture-account";
}
void CheckDeferredIdentity()
{
   StartSender("lease-deferred-identity");
   ArrayResize(guardianDeferred,0);
   GuardianDeferAudit("storage",testDevice,1);
   fakeIdentity="";unscopedProbes=unscopedWrites=0;
   GuardianFlushDeferredAudit();
   Check(unscopedProbes==0 && unscopedWrites==0,"missing account defers audit without probing other paths");
   fakeIdentity="other-account";fixtureCase="lease-deferred-other";
   string other=runFolder+fixtureCase+"\\";
   GuardianFlushDeferredAudit();
   Check(!FileIsExist(other+testDevice+"\\event-sequence") && !FileIsExist(other+"mutex"),
         "deferred audit never transfers to another account");
   fakeIdentity="fixture-account";fixtureCase="lease-deferred-identity";
   GuardianFlushDeferredAudit();
   Check(AuditExists(),"deferred audit resumes for the original account and device");
   EndSender();
}
void CheckAccountMetadata()
{
   guardianChartIdentity="";
   fixtureCase="lease-incomplete-account";fixtureEnabled=false;
   string expected="81ab3c3e6cf658b860dc85844b65b17afc045fa4c0f16a7369a786095fd7ac06";
   Check(JournalIdentity()==expected,"complete account keeps its established identity");
   missingLabel=ACCOUNT_COMPANY;missingValue=" Example Demo ";
   Check(JournalIdentity()=="0454acb6c90ec75598632e0dc4ef7cc216b6c2f715dc0d90c12082aa916a979c" &&
         JournalTerminalBody()==JournalActivationBody("Example Demo","Example-Server","42","USD",""),
         "padded company keeps the original storage identity and sends the verified label");
   missingValue="";
   int labels[]={ACCOUNT_COMPANY,ACCOUNT_SERVER,ACCOUNT_CURRENCY,-1};
   string cases[]={"company","server","currency","login"};
   for(int i=0;i<ArraySize(labels);i++)
   {
      missingLabel=labels[i];
      fixtureLoginNumber=missingLabel<0?0:42;
      fakeIdentity=JournalIdentity();
      MqlTradeRequest increase={};GuardianAttempt attempt={};
      Check(!GuardianBegin(increase,attempt) && GuardianStatusCaption()=="Guardian: bloqueado",
            "unknown "+cases[i]+" cannot create a fresh classic account");
   }
   missingLabel=ACCOUNT_SERVER;fixtureLoginNumber=42;missingValue="   ";
   fakeIdentity=JournalIdentity();
   Check(GuardianStatusCaption()=="Guardian: bloqueado","blank server labels are unavailable");
   missingLabel=-1;missingValue="";
   fakeIdentity=JournalIdentity();
   Check(fakeIdentity==expected && GuardianStatusCaption()=="","restored metadata recovers the known unused account");
   fakeIdentity="fixture-account";fixtureEnabled=true;
}
void CheckOriginRecovery()
{
   StartSender("lease-origin-retry");
   bool setup=GuardianWriteRecord(guardianRoot+"mode","classic");
   missingOriginReads=1;replyCode=401;holdMutex=true;
   bool refused=GuardianRefresh(0) && journalRevoked && peer!=INVALID_HANDLE;
   if(peer!=INVALID_HANDLE){FileClose(peer);peer=INVALID_HANDLE;}
   holdMutex=false;missingOriginReads=0;
   Check(setup && refused && PeerClassic(false),"origin lookup interruption preserves the peer hold");
   GuardianKnownConnectorFailure();
   journalRevoked=false;replyCode=200;guardianNextRequest=0;
   GuardianLease lease={};
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1,
         "one lost origin lookup cannot strand an authenticated restoration");
   EndSender();

   StartSender("lease-no-origin");
   setup=GuardianWriteRecord(guardianRoot+"mode","classic");
   missingOriginReads=100;
   bool sent=GuardianRefresh(0);
   Check(setup && sent && GuardianLoad(lease)<0 && PeerClassic(false),
         "an unavailable origin cannot publish or confirm a grant");
   missingOriginReads=0;GuardianKnownConnectorFailure();
   guardianNextRequest=0;journalStorageFailed=false;
   Check(GuardianRefresh(0) && GuardianLoad(lease)==1,
         "a verified grant can recover after origin resolution returns");
   EndSender();
}
void CheckOriginEscalation()
{
   StartSender("audit-origin-busy");
   bool setup=GuardianAppend(testDevice,1,"blocked","stop") &&
      GuardianWriteRecord(GuardianDeviceRoot(testDevice)+"audit-error","server-401");
   journalRevoked=true;GuardianKnownConnectorFailure();journalRevoked=false;
   bool replay=GuardianRefresh(0);
   missingOriginReads=1;replyCode=409;holdMutex=true;
   bool refused=GuardianFlushAudit(0) && peer!=INVALID_HANDLE;
   if(peer!=INVALID_HANDLE){FileClose(peer);peer=INVALID_HANDLE;}
   holdMutex=false;missingOriginReads=0;replyCode=200;guardianNextRequest=0;
   GuardianKnownConnectorFailure();
   Check(setup && replay && refused && GuardianRefresh(0) &&
         !GuardianFlushAudit(GetTickCount64()+10000) && auditCalls==1 && AuditExists(),
         "lost origin during a busy permanent refusal never replays the rejected audit");
   EndSender();
}
void CheckProtectedPeer(const int change)
{
   StartSender("lease-peer-scope-"+IntegerToString(change));
   string original=fixtureCase;
   bool granted=GuardianRefresh(0);
   int sender=journalLock;journalLock=INVALID_HANDLE;
   GuardianClientInit();
   MqlTradeRequest increase={};GuardianAttempt attempt={};
   increase.action=TRADE_ACTION_PENDING;increase.type=ORDER_TYPE_BUY_LIMIT;
   increase.symbol=_Symbol;increase.volume=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   increase.price=SymbolInfoDouble(_Symbol,SYMBOL_BID)-100*_Point;
   increase.sl=increase.price-100*_Point;
   bool started=granted && GuardianBegin(increase,attempt) && attempt.protectedMode;
   bool ready=started && (change==0 || GuardianReadyToSend(increase,attempt));
   Check(started && ready,"protected peer prepared with the original account's grant");
   if(ready)
   {
      fakeIdentity="other-account";fixtureCase="lease-foreign-peer-"+IntegerToString(change);
      string other=runFolder+fixtureCase+"\\",value;
      bool setup=GuardianWriteRecord(other+"mode","protected") && GuardianWriteRecord(other+"reservation","unrelated");
      if(change==0)
      {
         foreignInventoryReads=0;
         bool allowed=GuardianReadyToSend(increase,attempt);
         Check(!allowed,"peer cannot use another account's protected mode to pass final validation");
         Check(foreignInventoryReads==0,"peer never projects an old request against another account's inventory");
         if(allowed)GuardianRelease(attempt);
      }
      else if(change==1)GuardianCancelUnsent(attempt);
      else
      {
         MqlTradeResult response={};response.retcode=TRADE_RETCODE_REJECT;
         GuardianFinish(attempt,false,response);
      }
      Check(setup && GuardianReadRecord(other+"reservation",value) && value=="unrelated" &&
            !FileIsExist(other+testDevice+"\\event-sequence"),
            "peer leaves foreign reservation and audit untouched "+IntegerToString(change));
      fixtureCase=original;fakeIdentity="fixture-account";
      GuardianReservation retained;bool exists=false;
      Check(GuardianReadReservation(retained,exists) && exists && retained.state==(change==0?"prepared":"uncertain"),
            "peer preserves original evidence "+IntegerToString(change));
   }
   journalLock=sender;EndSender();
}
void CheckIncompletePeer(const bool complete)
{
   fakeIdentity=JournalIdentity();
   StartSender(complete?"lease-healthy-peer":"lease-incomplete-peer");
   bool granted=GuardianRefresh(0);
   int sender=journalLock;journalLock=INVALID_HANDLE;
   missingLabel=complete?-1:ACCOUNT_COMPANY;
   JournalInit();
   missingLabel=-1;
   // Keep even the healthy control's mappings in this private fixture.
   bool mapped=journalIdeaRoot!="";
   if(mapped)journalIdeaRoot=CaseFolder()+"ideas\\";
   GuardianClientInit();
   Check(granted && journalLock==INVALID_HANDLE && mapped==complete,
         complete?"healthy peer initialized without sender lock":"interrupted peer has no idea mapping scope");
   MqlTradeRequest increase={};GuardianAttempt attempt={};
   increase.action=TRADE_ACTION_PENDING;increase.type=ORDER_TYPE_BUY_LIMIT;
   increase.symbol=_Symbol;increase.volume=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   increase.price=SymbolInfoDouble(_Symbol,SYMBOL_BID)-100*_Point;
   increase.sl=increase.price-100*_Point;
   bool allowed=GuardianBegin(increase,attempt);
   if(allowed)GuardianCancelUnsent(attempt);
   Check(complete?(allowed && attempt.protectedMode):(!allowed && GuardianStatusCaption()=="Guardian: bloqueado"),
         complete?"healthy peer can prepare under a shared grant":"incomplete peer cannot borrow a grant without idea storage");
   journalLock=sender;EndSender();fakeIdentity="fixture-account";
}
// Match the EA's shutdown and disabled restart sequence. Never submit.
void DisableReporting()
{
   GuardianClientShutdown();
   JournalShutdown();
   fixtureEnabled=false;
   JournalInit();
   GuardianClientInit();
}
void CheckClassicShutdown(const bool restored)
{
   StartSender(restored?"lease-restored-shutdown":"lease-clean-shutdown");
   // Existing classic sender, followed by a fresh successful lease response.
   bool seeded=GuardianWriteRecord(CaseFolder()+"mode","classic");
   GuardianClientInit();
   GuardianLease lease={};
   offerClassic=true;
   bool ready=seeded && GuardianRefresh(0) && GuardianLoad(lease)==0;
   if(restored)
   {
      replyCode=401;guardianNextRequest=0;
      bool denied=ready && GuardianRefresh(0) && journalRevoked && PeerClassic(false);
      Check(denied,"received refusal blocks a previously classic account");
      journalRevoked=false;replyCode=200;guardianNextRequest=0;
      ready=denied && GuardianRefresh(0) && GuardianLoad(lease)==0;
   }
   offerClassic=false;
   Check(ready,fixtureCase+" sender confirms classic before shutdown");
   DisableReporting();
   Check(ready && PeerClassic(true),fixtureCase+" disabling reporting preserves classic");
   fixtureEnabled=true;
}
void CheckDeniedAudit()
{
   StartSender("audit-denied-entry");
   bool granted=GuardianRefresh(0);
   replyCode=401;guardianNextRequest=0;
   bool denied=granted && GuardianRefresh(0) && journalRevoked;
   MqlTradeRequest increase={};GuardianAttempt attempt={};
   increase.action=TRADE_ACTION_DEAL;increase.symbol=_Symbol;
   bool refused=!GuardianBegin(increase,attempt);
   if(!refused)GuardianRelease(attempt);
   Check(denied && refused && GuardianStopReduces(1,100,101),"refusal blocks entry and preserves a tighter stop");
   GuardianFlushDeferredAudit();
   string path=CaseFolder()+testDevice+"\\",event;
   Check(GuardianReadRecord(path+"event-00000000000000000001.json",event) &&
         StringFind(event,"\"kind\":\"blocked\"")>=0 && StringFind(event,"\"reason\":\"configuration\"")>=0 &&
         !FileIsExist(path+"event-00000000000000000002.json"),"blocked audit reaches the current device once");
   interruptedState=true;
   bool blocked=!GuardianBegin(increase,attempt);
   if(!blocked)GuardianRelease(attempt);
   interruptedState=false;
   GuardianFlushDeferredAudit();
   Check(blocked && !FileIsExist(path+"event-00000000000000000002.json"),
         "interrupted device evidence cannot receive a guessed audit");
   DisableReporting();
   Check(PeerClassic(false) && AuditExists(),"turning off a denied sender keeps the veto and audit");
   fixtureEnabled=true;
}
void CheckShutdownRetry()
{
   StartSender("lease-shutdown-retry");
   bool granted=GuardianRefresh(0);
   failDenialWrite=true;replyCode=401;guardianNextRequest=0;
   bool pending=granted && GuardianRefresh(0) && journalStorageFailed && !FileIsExist(CaseFolder()+"denied");
   failDenialWrite=false;
   DisableReporting();
   Check(pending && FileIsExist(CaseFolder()+"denied") && PeerClassic(false),
         "shutdown publishes the refusal when storage recovers and keeps exposure blocked");
   fixtureEnabled=true;
}
void OnStart()
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_DEMO ||
      AccountInfoInteger(ACCOUNT_MARGIN_MODE)!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ||
      !TerminalInfoInteger(TERMINAL_CONNECTED) || PositionsTotal()!=0 || OrdersTotal()!=0 ||
      StringLen(ChartGetString(0,CHART_EXPERT_NAME))>0)
   {Print("SKIP Guardian expiry: use a free chart on a connected flat hedging demo");return;}
   if(!StartFixtureFolder()){Check(false,"fresh test folder unavailable");return;}
   Print("Guardian expiry fixtures: ",runFolder);
   bool isolated=!OwnFixturePath("") && !OwnFixturePath("mode") && !OwnFixturePath("sender") &&
         !OwnFixturePath("mode.tmp") && !OwnFixturePath(runFolder+"C:\\foreign") &&
         !OwnFixturePath(runFolder+"..\\mode") && !OwnFixturePath(runFolder+"\\mode") &&
         !OwnFixturePath(runFolder+"../mode") && OwnFixturePath(runFolder+"test\\mode");
   Check(isolated,"only paths below this fixture are eligible");
   if(!isolated)return;
   // Exercise the first shutdown before any fixture has published a denial.
   chuVerified=CHU_LICENSE_VALID;chuClaims.account=0;chuClaims.issued=1;chuClaims.expires=0;
   CheckClassicShutdown(false);
   CheckClassicShutdown(true);
   CheckDeniedAudit();
   CheckShutdownRetry();
   journalIdentity=FixtureIdentity();journalIdeaRoot=runFolder+"ideas\\";
   CheckGate("classic-valid",false,expirySecond,0,false,true);
   CheckGate("classic-expired",false,expirySecond-1,0,false,false);
   CheckGate("before-delete",false,expirySecond-1,1,false,false);
   CheckGate("after-delete",false,expirySecond-1,1,true,false);
   CheckGate("protected-valid",true,expirySecond+1,0,false,true);
   CheckGate("mismatched-idea",true,expirySecond+20,0,false,false);
   CheckGate("new-quote",true,expirySecond+20,0,false,true);
   CheckGate("replacement-quote",true,expirySecond+20,1,true,true);
   CheckGate("protected-expiry",true,expirySecond,0,false,false);
   CheckGate("protected-replacement",true,expirySecond,1,true,false);
   CheckGate("lease-expired",true,expirySecond+20,0,false,false);
   CheckGate("both-expired",true,expirySecond,0,false,false);
   Check(ChuRequireProtectiveStop(1,100,101) && GuardianStopReduces(1,100,101),"expired-improve-buy");
   Check(ChuRequireProtectiveStop(-1,100,99) && GuardianStopReduces(-1,100,99),"expired-improve-sell");
   Check(!ChuRequireProtectiveStop(1,100,99) && !GuardianStopReduces(1,100,99),"expired-block-retreat");
   CheckGate("storage",true,expirySecond+20,0,false,false);
   CheckGate("after-intent-clock",true,expirySecond+20,0,false,true);
   CheckGate("denied-after-intent",true,expirySecond+20,1,true,false);
   CheckGate("lease-lost-identity",true,0,0,false,false);
   CheckGate("lease-lost-response",true,0,0,false,true);
   StartSender("lease-switched-response");
   CheckGate("lease-switched-response",true,0,0,false,true);
   EndSender();
   fixtureCase="before-delete-clock";boundaryReads=0;
   if(!GuardianWriteRecord(FixtureRoot()+"mode","protected")){Check(false,"clock fixture mode");return;}
   GuardianLease lease={};lease.issuedTick=GetTickCount64();lease.issuedWall=expirySecond-1;lease.ttl=600;
   chuClaims.expires=expirySecond;
   Check(GuardianSubmissionCurrent(lease) && boundaryReads==1,"one pre-delete clock sample");
   Check(!GuardianSubmissionCurrent(lease) && chuLicenseStatus==CHU_LICENSE_EXPIRED,"expired pre-delete license");
   chuClaims.expires=expirySecond+20;lease.ttl=1;
   Check(!GuardianSubmissionCurrent(lease) && chuLicenseStatus==CHU_LICENSE_VALID,"expired wall-clock lease");
   lease.ttl=600;lease.issuedTick=GetTickCount64()-600000;
   Check(!GuardianSubmissionCurrent(lease),"expired monotonic lease");
   int statuses[]={401,409,413,422};
   for(int i=0;i<ArraySize(statuses);i++)
   {
      CheckDenial(statuses[i],false,true);
      CheckDenial(statuses[i],true,true);
   }
   CheckDenial(401,false,false);
   CheckDenial(401,true,false);
   CheckRecovery();
   CheckEvidence();
   CheckUndurableDenial(true);
   CheckUndurableDenial(false);
   CheckBusyMode();
   CheckFinalMode();
   CheckInterruptedEvidence();
   CheckLostGrant("lease-upgrade",false,false);
   CheckLostGrant("lease-stricter",true,false);
   CheckLostGrant("lease-wrong-account",true,true);
   CheckPublication();
   CheckObservationReads();
   CheckAuditCapacity();
   CheckInterruptedObservation(false,false);
   CheckInterruptedObservation(true,false);
   CheckInterruptedObservation(true,true);
   CheckAuditSuffix("middle");CheckAuditSuffix("tail");CheckAuditSuffix("head");
   CheckAuditSuffix("sequence");CheckAuditSuffix("cursor");CheckAuditSuffix("prefix");
   CheckLegacyChain("complete");
   CheckLegacyChain("paged");
   CheckLegacyChain("missing-head");
   CheckLegacyChain("missing-tail");
   CheckLegacyChain("corrupt-tail");
   CheckLegacyChain("missing-sequence");
   CheckCommit("lease-mode-failed",false,true,false,false);
   CheckCommit("lease-commit-failed",true,false,true,false);
   CheckCommit("lease-readonly",true,true,true,false);
   CheckCommit("audit-recovery-mode",false,true,false,true);
   CheckStartup("lease-start-busy",true,true,false);
   CheckStartup("lease-start-unwritable",true,false,false);
   CheckStartup("lease-start-classic",false,true,false);
   CheckStartup("lease-start-damaged",false,true,true);
   CheckReadOnlyUpgrade();
   string states[]={"empty","unused","classic","previous","binding","orphan","damaged","interrupted"};
   for(int i=0;i<ArraySize(states);i++)CheckPartialRestore(states[i]);
   CheckModePublication();
   CheckPairing(false);
   CheckPairing(true);
   CheckUnwritableFirstLink();
   CheckLegacyLink();
   CheckUnavailableIdentity();
   CheckStartupIdentity(false);
   CheckStartupIdentity(true);
   CheckDeferredIdentity();
   CheckAccountMetadata();
   CheckOriginRecovery();
   CheckOriginEscalation();
   for(int change=0;change<3;change++)CheckProtectedPeer(change);
   CheckIncompletePeer(false);CheckIncompletePeer(true);
   for(int i=1;i<ArraySize(statuses);i++)
   {
      CheckLegacyEscalation(statuses[i],true);
      CheckLegacyEscalation(statuses[i],false);
   }
   CheckOnlineAccess();
   CheckQueueContinuity();
   Check(unsafePaths==0,"all native file operations remained inside this fixture");
   Print("Guardian expiry fixture failures: ",failures);
}
