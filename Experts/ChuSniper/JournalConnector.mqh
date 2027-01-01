#ifndef CSM_JOURNAL_CONNECTOR
#define CSM_JOURNAL_CONNECTOR
#include "JournalFacts.mqh"
// One sender per terminal/account; other enabled charts only record idea IDs.
// A request is never made in OnTick, OnTradeTransaction or an order handler.
#define JOURNAL_HINTS 512
#define JOURNAL_PAGE 8
struct JournalHint { ENUM_TRADE_TRANSACTION_TYPE type; ulong deal,order; };
JournalHint journalHints[JOURNAL_HINTS];
int journalHintHead=0,journalHintCount=0;
bool journalGap=false,journalLostHint=false,journalHintsDirty=false,journalRevoked=false,journalRejected=false;
bool journalShowRole=false;
bool journalAuditIncomplete=false;
string journalIdentity="",journalError="";
ulong journalNextHttp=0,journalHeartbeatAt=0,journalSnapshotAt=0,journalLiveAt=0,journalAuditAt=0;
int journalBackoff=5,journalEpoch=0;
long journalWindowStart=0,journalWindowEnd=0;
ulong journalWindowDeals[],journalWindowOrders[];
int journalHistoryIndex=0,journalHistoryPhase=0;
bool journalAudit=false,journalHistoryInvalidated=false;
int journalLiveIndex=0,journalLivePhase=0,journalLiveEpoch=0,journalLiveCount=0,journalLiveOrders=0;
LiveInventory journalLive;
string journalLiveIds="",journalOldIds="",journalRetiredIds="";
string journalOldList[];
int journalMissingIndex=0;

bool JournalHasLabel(string value)
{
   // Check a copy. Existing account bindings use the exact broker labels.
   StringTrimLeft(value);
   return value!="";
}
string JournalIdentity()
{
   string company=AccountInfoString(ACCOUNT_COMPANY),server=AccountInfoString(ACCOUNT_SERVER);
   long login=AccountInfoInteger(ACCOUNT_LOGIN);
   string currency=AccountInfoString(ACCOUNT_CURRENCY);
   if(login<=0 || !JournalHasLabel(company) || !JournalHasLabel(server) || !JournalHasLabel(currency))return "";
   return JournalHash(JournalQuote(company)+"|"+JournalQuote(server)+"|"+
      JournalUInt((ulong)login)+"|"+JournalQuote(currency));
}
#include "JournalActivation.mqh"
void JournalInit()
{
   JournalResetActivation();journalInstance="";
   journalShowRole=false;journalAuditIncomplete=false;
   journalIdentity="";journalIdeaRoot="";journalRoot="";journalDevice="";journalToken="";journalCodeHash="";
   journalVersion=0;journalHistoryStart=0;journalCursor=0;journalAuditCursor=0;journalStorageFailed=false;
   journalHintHead=0;journalHintCount=0;journalGap=false;journalLostHint=false;journalHintsDirty=false;journalRevoked=false;journalRejected=false;journalError="";
   journalNextHttp=0;journalHeartbeatAt=0;journalSnapshotAt=0;journalLiveAt=0;journalAuditAt=0;journalBackoff=5;
   journalWindowStart=0;journalWindowEnd=0;journalHistoryIndex=0;journalHistoryPhase=0;journalAudit=false;journalHistoryInvalidated=false;
   journalLivePhase=0;journalEpoch=0;ArrayResize(journalQueueFiles,0);journalQueueBytes=0;
   if(!JournalEnabled || MQLInfoInteger(MQL_TESTER) || AccountInfoInteger(ACCOUNT_LOGIN)<=0) return;
   journalShowRole=true;
   journalIdentity=JournalIdentity();if(journalIdentity=="") return;
   string root=JournalAccountFolder(journalIdentity);
   journalIdeaRoot=root+"ideas\\";
   if(!JournalOriginValid(JournalOrigin)){Print("Journal: check the approved HTTPS origin");return;}
   string terminal=TerminalInfoString(TERMINAL_DATA_PATH);if(terminal=="")return;
   journalInstance=JournalHash(terminal+"|"+journalIdentity);if(journalInstance=="")return;
   string originHash=JournalHash(journalIdentity+"|"+JournalOrigin);if(originHash=="") return;
   journalRoot=JournalSyncFolder(originHash);
   journalLock=FileOpen(root+"sender.lock",FILE_READ|FILE_WRITE|FILE_BIN); // no share flags
   if(journalLock==INVALID_HANDLE)
   {
      // Failed opens can also mean inaccessible storage. Never claim a
      // different chart is sending, or take ownership on a later timer.
      Print("Journal: this chart cannot send. Check the sender and file access. If the sender closed, verify settings and reinitialize Journal.");
      return;
   }
   if(!JournalLoadState() || !JournalLoadQueue() || !JournalLoadHints() || !JournalLoadPending())
   {journalStorageFailed=true;Print("Journal: storage integrity failure; preserve files for recovery");}
   JournalWithdraw();
}
bool JournalBackfilling()
{
   return journalCursor<(long)TimeCurrent()-86400;
}
// A local sender lock says nothing about network reachability.
string JournalRoleCaption(string &hint)
{
   if(journalRoot=="")
   {
      if(JournalLegacyOrigin(JournalOrigin) && !JournalOriginValid(JournalOrigin))
         hint="No cambies el origen. Pide la version para el servicio original.\nStop. Keep the queue and request a build for the original service.";
      else hint="F7: verifica la cuenta y el origen / Check account and origin.\nJournalOrigin + WebRequest: "+JOURNAL_TRUSTED_ORIGIN;
      return "Journal: revisa cuenta y origen";
   }
   if(journalLock==INVALID_HANDLE)
   {
      hint="Sin emisor: revisa cuenta, origen, desfase y permisos.\n"
           "No sender? Check account, origin, offset and permissions. F7: JournalEnabled false / true.";
      return "Journal: no envia | revisa emisor";
   }
   if(journalStorageFailed)
   {
      hint="Conserva los archivos. Revisa el almacenamiento y el registro Experts.\nKeep files. Check storage and the Experts log before retrying.";
      return "Journal: revisa archivos";
   }
   if(journalAccessHint!="")
   {
      if(journalAccessHint==JOURNAL_FULL)
         hint="Journal > MT5: hay 5 cuentas conectadas. Elige una para desconectarla.\n5 accounts connected. Choose one to disconnect in Journal > MT5.";
      else if(journalAccessHint==JOURNAL_PAUSED)
         hint="Journal > MT5: permite la reconexion para volver a sincronizar.\nAllow reconnection in Journal > MT5 to resume sync.";
      else if(journalAccessHint==JOURNAL_EXPIRED || journalAccessHint==JOURNAL_REVOKED)
         hint=(journalAccessHint==JOURNAL_EXPIRED?"License expired. ":"License revoked. ")+
              "Renew in Journal > MT5. Keep queue. If unpaired, get a new code.\nRenueva en Journal > MT5. Conserva la cola. Sin vinculo, codigo nuevo.";
      else if(journalAccessHint==JOURNAL_UPDATE)
         hint="Instala la version compatible de Manager desde Journal > MT5.\nInstall the supported Manager build from Journal > MT5.";
      else if(journalAccessHint==JOURNAL_IDENTITY)
         hint="Comprueba el broker, servidor, cuenta y moneda en Journal > MT5.\nCheck the broker, server, login and currency in Journal > MT5.";
      else if(journalAccessHint==JOURNAL_NEW_CODE || journalAccessHint==JOURNAL_MISSING_CODE)
         hint="Genera otro codigo en Journal > MT5. F7: JournalPairingCode.\nGet a new code in Journal > MT5. Paste it privately in F7 within 10 minutes.";
      else if(journalAccessHint==JOURNAL_LICENSE)
         hint="Comprueba la licencia de esta cuenta en Journal > MT5.\nCheck this account's online license in Journal > MT5.";
      else if(journalAccessHint==JOURNAL_RECONNECT)
         hint="Reconectando. Conserva la cola y verifica el proximo latido.\nReconnecting. Keep the queue and check the next heartbeat.";
      else if(journalAccessHint==JOURNAL_PAIRING)
         hint="Vinculando. Deja abierto este terminal. Borra el codigo al terminar.\nPairing. Keep this terminal open. Clear the code once paired.";
      else if(journalAccessHint==JOURNAL_WAITING)
         hint="Esperando conexion. Comprueba el primer latido en Journal > MT5.\nWaiting for contact. Check the first heartbeat in Journal > MT5.";
      else if(journalAccessHint==JOURNAL_ARCHIVED_PAIR)
         hint="Restaura la cuenta en Journal. Si sigue sin vincular, genera un codigo nuevo.\nRestore in Journal. If still unpaired, generate a new code.";
      else if(journalAccessHint==JOURNAL_HISTORY_DATE)
         hint="Journal: revisa la fecha inicial (1970-01-03 a 3000-12-31). Si esta fija, avisa al admin.\nCheck the initial date in Journal. If locked, ask admin.";
      else if(journalAccessHint==JOURNAL_ARCHIVED)
         hint="Cuenta archivada. Restaura en Journal y aplica JournalEnabled false/true sin codigo.\nArchived. Restore and restart without a code.";
      else if(journalAccessHint==JOURNAL_DEVICE_REVOKED)
         hint="Dispositivo revocado. Concilia antes de generar otro codigo.\nDevice revoked. Reconcile before pairing again.";
      else hint="F7: revisa el origen y WebRequest. Conserva la cola.\nCheck JournalOrigin and WebRequest. Keep the queue.";
      return "Journal: "+journalAccessHint;
   }
   if(journalRevoked)
   {
      hint="Archivada: restaura sin codigo. Tras revocacion, concilia.\n"
           "Archived? Restore, no code. Revoked? Reconcile, then new code. F7: JournalEnabled false/true.";
      return "Journal: acceso rechazado | ver ayuda";
   }
   if(journalRejected)
   {
      hint="Conserva la cola. Revisa Experts y el historial de Journal.\nQueue rejected. Keep it and check Experts and Journal history.";
      return "Journal: revisa cola rechazada";
   }
   if(journalAuditIncomplete)
   {
      hint="Conserva los archivos. Concilia el historial de Guardian antes de operar.\nIncomplete audit. Keep files and reconcile Guardian history before trading.";
      return "Journal: auditoria incompleta";
   }
   if(journalActivated)
   {
      if(!JournalOnlineFresh())
      {
         hint="Reintentando. Revisa red y WebRequest. Conserva la cola. Plaza libre tras 120 s.\nRetrying. Check network and WebRequest. Keep queue. Slot free after 120 s.";
         return "Journal: sin contacto | reintentando";
      }
      if(journalError!="" || journalGap || journalLostHint)
      {
         hint="Contacto reciente. Faltan datos. Conserva la cola y revisa Journal > MT5.\nSync incomplete. Keep the queue and check Journal > MT5.";
         return "Journal: revisa sincronizacion";
      }
      if(JournalBackfilling() || ArraySize(journalQueueFiles)>0 || journalHintCount>0)
      {
         hint="Historial pendiente. Deja el emisor abierto y revisa los intervalos en Journal.\nHistory pending. Keep sender open. Check imported periods in Journal.";
         return "Journal: historial pendiente";
      }
      hint="Latido cada 30 s. Revisa importaciones y Guardian por separado.\nRecent heartbeat. Check imports and Guardian separately in Journal.";
      return "Journal: contacto reciente";
   }
   hint="Este grafico es el emisor. Verifica conexion e historial en Journal.\nLocal sender. Check connection and history in Journal.";
   return "Journal: emisor local";
}
// Save bounded callback references before network work and on orderly shutdown.
// A hard crash before the next timer can still require broker-history recovery.
bool JournalSaveHints()
{
   if(!journalHintsDirty) return true;
   string record=(journalGap?"1":"0")+":"+(journalLostHint?"1":"0");
   for(int i=0;i<journalHintCount;i++)
   {
      int index=(journalHintHead+i)%JOURNAL_HINTS;
      record+=";"+IntegerToString((int)journalHints[index].type)+":"+JournalUInt(journalHints[index].deal)+":"+JournalUInt(journalHints[index].order);
   }
   string hash=JournalHash(record);
   if(hash=="" || !JournalWriteText(journalRoot+"hints",hash+"\n"+record)){journalStorageFailed=true;return false;}
   journalHintsDirty=false;return true;
}
bool JournalLoadHints()
{
   if(FileIsExist(journalRoot+"hints.tmp")) return false;
   if(!FileIsExist(journalRoot+"hints")) return true;
   string value,lines[],items[];
   if(!JournalReadText(journalRoot+"hints",value) || StringSplit(value,10,lines)!=2 || lines[0]!=JournalHash(lines[1])) return false;
   int n=StringSplit(lines[1],59,items);
   string flags[];
   if(n<1 || n>JOURNAL_HINTS+1 || StringSplit(items[0],58,flags)!=2 ||
      (flags[0]!="0" && flags[0]!="1") || (flags[1]!="0" && flags[1]!="1")) return false;
   journalGap=flags[0]=="1";journalLostHint=flags[1]=="1";
   for(int i=1;i<n;i++)
   {
      string fields[];ulong deal=0,order=0,type=0;
      if(StringSplit(items[i],58,fields)!=3 || !JournalParseUInt(fields[0],type) || type>(ulong)TRADE_TRANSACTION_REQUEST ||
         !JournalParseUInt(fields[1],deal) || !JournalParseUInt(fields[2],order)) return false;
      journalHints[i-1].type=(ENUM_TRADE_TRANSACTION_TYPE)type;journalHints[i-1].deal=deal;journalHints[i-1].order=order;
   }
   journalHintCount=n-1;return true;
}
void JournalShutdown()
{
   // Outbox and sequence are already durable. Never send on deinitialization.
   if(journalLock!=INVALID_HANDLE && !journalStorageFailed && !JournalSaveHints()) Print("Journal: pending references could not be saved; recover broker history");
   JournalWithdraw();JournalResetActivation();
   if(journalLock!=INVALID_HANDLE){FileClose(journalLock);journalLock=INVALID_HANDLE;}
   journalToken="";
}
void JournalCapture(const MqlTradeTransaction &trans)
{
   if(journalLock==INVALID_HANDLE || journalStorageFailed) return;
   // Every callback can invalidate the live scan. Only order and deal
   // notifications can invalidate history, even if a ticket is missing.
   journalEpoch++;
   if(trans.type==TRADE_TRANSACTION_REQUEST || trans.type==TRADE_TRANSACTION_POSITION) return;
   journalHistoryInvalidated=true;
   if(trans.deal==0 && trans.order==0) return;
   if(journalHintCount>=JOURNAL_HINTS){journalGap=true;journalLostHint=true;journalHintsDirty=true;return;}
   int index=(journalHintHead+journalHintCount)%JOURNAL_HINTS;
   journalHints[index].type=trans.type;journalHints[index].deal=trans.deal;journalHints[index].order=trans.order;
   journalHintCount++;journalHintsDirty=true;
}
void JournalFailure(const ulong now,const string error)
{
   if(journalError!=error) Print("Journal: ",error,"; retry scheduled");
   journalError=error;journalNextHttp=now+(ulong)journalBackoff*1000;
   journalBackoff=(int)MathMin(journalBackoff*2,300);
}
void JournalSuccess(const ulong now)
{
   journalNextHttp=now+250;journalBackoff=5;
   if(journalError=="transport") journalError="";
}
string JournalCacheKey(const string kind,const ulong ticket){return kind+"-"+JournalUInt(ticket);}
string JournalFactHash(const string data,const long ms){return JournalHash(JournalTime(ms)+"|"+data);}
bool JournalUnchanged(const string key,const string hash)
{
   // Do not skip a reversion to the ACKed value while an intervening packet is pending.
   if(ArraySize(journalQueueFiles)>0) return false;
   string old;return hash!="" && JournalReadText(JournalQueueRoot()+"cache\\"+key,old,128) && old==hash;
}
bool JournalCacheCommit(const string cache)
{
   if(cache=="-") return true;
   string entries[];int n=StringSplit(cache,59,entries);
   for(int i=0;i<n;i++)
   {
      string fields[];
      if(StringSplit(entries[i],58,fields)!=2 || StringLen(fields[1])!=64) return false;
      string key=fields[0];
      if(StringFind(key,"deal-")!=0 && StringFind(key,"order-")!=0 && StringFind(key,"position-")!=0) return false;
      for(int j=0;j<StringLen(key);j++)
      {
         ushort ch=StringGetCharacter(key,j);
         if(!((ch>=97 && ch<=122)||(ch>=48 && ch<=57)||ch==45)) return false;
      }
      if(!JournalWriteText(JournalQueueRoot()+"cache\\"+key,fields[1])) return false;
   }
   return true;
}
bool JournalSendQueued(const ulong now)
{
   if(ArraySize(journalQueueFiles)==0 || journalRevoked || journalRejected || now<journalNextHttp) return false;
   JournalPacket p;
   if(!JournalReadPacket(p)) return false;
   string response;int code=JournalHttp(JournalOrigin,p.endpoint,journalToken,p.body,response);
   if(JournalCredentialRefused(code,now,response))return true;
   if(code==409 || code==422 || code==413){journalRejected=true;journalError="transport";Print("Journal: server rejected queued packet; retained for recovery, HTTP ",code);return true;}
   if(code!=200 || !JournalAckMatches(response,p.ids,p.checkpoint,p.endpoint=="sync/snapshots"))
   {JournalFailure(now,"transport");return true;}
   if(!JournalCacheCommit(p.cache)){journalStorageFailed=true;return true;}
   if(p.cursor>journalCursor || p.audit>journalAuditCursor)
   {
      if(p.cursor>journalCursor) journalCursor=p.cursor;
      if(p.audit>journalAuditCursor) journalAuditCursor=p.audit;
      if(!JournalSaveState()) return true;
   }
   if(!JournalRemovePacket()){journalStorageFailed=true;return true;}
   if(journalError=="queue_full") journalError="";
   JournalSuccess(now);return true;
}
struct JournalFact { string kind,data; ulong ticket; long ms; };
bool JournalQueueFacts(JournalFact &facts[],const long start=0,const long end=0,const bool audit=false)
{
   int n=ArraySize(facts);if(n==0 && end<=start) return true;
   if(journalQueueBytes>JOURNAL_QUEUE_LIMIT-128*1024){journalError="queue_full";return false;}
   // A checkpoint-only packet still reserves a unique sequence for its file.
   long seq=JournalReserveVersion(n>0?n:1);if(seq==0) return false;
   JournalPacket p;p.endpoint="sync/events";p.ids="[";p.cache="-";p.checkpoint="null";p.cursor=0;p.audit=0;
   string events="[";
   for(int i=0;i<n;i++)
   {
      string id="e-"+JournalInt(seq+i);
      if(i>0){events+=",";p.ids+=",";p.cache+=";";}
      else p.cache="";
      events+=JournalEvent(id,seq+i,facts[i].kind,facts[i].ticket,facts[i].ms,facts[i].data);
      p.ids+=JournalQuote(id);
      string digest=JournalFactHash(facts[i].data,facts[i].ms);if(digest==""){journalStorageFailed=true;return false;}
      p.cache+=JournalCacheKey(facts[i].kind,facts[i].ticket)+":"+digest;
   }
   p.ids+="]";events+="]";
   if(end>start)
   {
      p.checkpoint="{\"start_ms\":"+JournalQuote(JournalInt(start*1000))+",\"end_ms\":"+JournalQuote(JournalInt(end*1000))+"}";
      if(audit) p.audit=end;else p.cursor=end;
   }
   p.body="{\"protocol\":1,\"events\":"+events+",\"checkpoint\":"+p.checkpoint+"}";
   uchar bytes[];
   if(StringToCharArray(p.body,bytes,0,WHOLE_ARRAY,CP_UTF8)-1>60*1024){journalError="history_unavailable";return false;}
   if(!JournalPutPacket(seq,p)){if(!journalStorageFailed) journalError="queue_full";return false;}
   return true;
}
bool JournalAddFact(JournalFact &facts[],const string kind,const ulong ticket,const long ms,const string data)
{
   if(ticket==0 || ms<=0 || data=="") return false;
   string hash=JournalFactHash(data,ms);if(hash=="") return false;
   if(JournalUnchanged(JournalCacheKey(kind,ticket),hash)) return true;
   int n=ArraySize(facts);if(n>=JOURNAL_PAGE) return false;
   ArrayResize(facts,n+1);facts[n].kind=kind;facts[n].ticket=ticket;facts[n].ms=ms;facts[n].data=data;return true;
}
bool JournalHintStep()
{
   if(journalHintCount==0 || journalQueueBytes>JOURNAL_QUEUE_LIMIT-128*1024) return false;
   JournalHint h=journalHints[journalHintHead];JournalFact facts[];string data;long ms=0;bool ok=true;
   if(h.deal>0 && (h.type==TRADE_TRANSACTION_DEAL_ADD || h.type==TRADE_TRANSACTION_DEAL_UPDATE || h.type==TRADE_TRANSACTION_DEAL_DELETE))
   {
      // Selection proves presence. Failure to read the selected fact
      // cannot convert an earlier deletion notification into a tombstone.
      ResetLastError();
      if(HistoryDealSelect(h.deal))
      {
         if(GetLastError()!=0 || !JournalDeal(h.deal,data,ms))return false;
         ok=JournalAddFact(facts,"deal",h.deal,ms,data);
      }
      else if(h.type==TRADE_TRANSACTION_DEAL_DELETE)
         ok=JournalAddFact(facts,"deal",h.deal,(long)TimeCurrent()*1000,"null");
      else {journalGap=true;}
   }
   if(h.order>0)
   {
      ResetLastError();
      bool active=OrderSelect(h.order);
      if(!active)ResetLastError();
      if(active || HistoryOrderSelect(h.order))
      {
         if(GetLastError()!=0 || !JournalOrder(h.order,active,data,ms))return false;
         ok=ok && JournalAddFact(facts,"order",h.order,ms,data);
      }
      else if(h.type==TRADE_TRANSACTION_HISTORY_DELETE)
         ok=ok && JournalAddFact(facts,"order",h.order,(long)TimeCurrent()*1000,"null");
      else journalGap=true; // ORDER_DELETE alone is a normal transfer to history.
   }
   if(!ok || !JournalQueueFacts(facts)) return false;
   journalHintHead=(journalHintHead+1)%JOURNAL_HINTS;journalHintCount--;journalHintsDirty=true;
   return JournalSaveHints();
}
bool JournalSnapshot(const ulong now)
{
   if(journalQueueBytes>JOURNAL_QUEUE_LIMIT-128*1024) return false;
   long captured=(long)TimeGMT()*1000;if(captured<=0) return false;
   string at=JournalIso(captured);long leverage=AccountInfoInteger(ACCOUNT_LEVERAGE);
   if(at=="null" || leverage<=0 || leverage>INT_MAX) return false;
   long seq=JournalReserveVersion();if(seq==0) return false;
   string id="e-"+JournalInt(seq);
   JournalPacket p;p.endpoint="sync/snapshots";p.ids="["+JournalQuote(id)+"]";p.checkpoint="null";p.cache="-";p.cursor=0;p.audit=0;
   p.body="{\"protocol\":1,\"event_id\":"+JournalQuote(id)+",\"version\":"+JournalInt(seq)+",\"captured_at\":"+at+
      ",\"balance\":"+JournalDecimal(AccountInfoDouble(ACCOUNT_BALANCE))+",\"equity\":"+JournalDecimal(AccountInfoDouble(ACCOUNT_EQUITY))+
      ",\"margin\":"+JournalDecimal(AccountInfoDouble(ACCOUNT_MARGIN))+",\"free_margin\":"+JournalDecimal(AccountInfoDouble(ACCOUNT_MARGIN_FREE))+
      ",\"leverage\":"+JournalInt(leverage)+"}";
   if(!JournalPutPacket(seq,p)) return false;
   journalSnapshotAt=now+60000;return true;
}
bool JournalHeartbeat(const ulong now)
{
   if(now<journalNextHttp || journalRevoked || journalStorageFailed) return false;
   string error=journalRejected?"transport":journalError;
   if(error=="" && (journalGap || journalLostHint)) error="history_unavailable";
   string status=error!=""?"error":JournalBackfilling()?"backfill":"connected";
   string body="{\"protocol\":1,\"status\":"+JournalQuote(status)+",\"pending\":"+IntegerToString(ArraySize(journalQueueFiles)+journalHintCount)+
      ",\"error\":"+(error==""?"null":JournalQuote(error))+"}";
   ulong tick=GetTickCount64(),utc=(ulong)TimeGMT(),seconds=0;
   string response;int code=JournalHttp(JournalOrigin,"sync/heartbeat",journalToken,body,response);
   if(JournalCredentialRefused(code,now,response))return true;
   if(code!=200 || !JournalHeartbeatMatches(response,journalSession,seconds) || !JournalPublish(seconds,tick,utc))
   {JournalWithdraw();journalAccessHint="";JournalFailure(now,"transport");}
   else {JournalSuccess(now);journalHeartbeatAt=now+30000;journalAccessHint="";}
   return true;
}
bool JournalHistoryRetry()
{
   journalError="history_unavailable";
   journalWindowStart=0;
   return false;
}
bool JournalHistoryStep(const ulong now)
{
   if(ArraySize(journalQueueFiles)>0) return false; // no checkpoint before all earlier pages ACK
   long latest=(long)TimeCurrent()-2;if(latest<=journalHistoryStart) return false;
   if(journalWindowStart==0)
   {
      if(journalGap)
      {
         journalAuditCursor=journalHistoryStart;
         if(!JournalSaveState()) return false;
         journalGap=false;journalHintsDirty=true;if(!JournalSaveHints()) return false;
         journalError="history_unavailable";journalAuditAt=0;
      }
      journalAudit=false;
      if(journalCursor>=latest-60)
      {
         if(now<journalAuditAt) return false;
         journalAudit=true;
         if(journalAuditCursor>=latest-60){journalAuditCursor=journalHistoryStart;if(!JournalSaveState()) return false;}
      }
      journalWindowStart=journalAudit?journalAuditCursor:journalCursor;
      journalWindowEnd=(long)MathMin(journalWindowStart+86400,latest);
      if(journalWindowEnd<=journalWindowStart){journalWindowStart=0;return false;}
      journalHistoryIndex=0;journalHistoryPhase=0;
   }
   ResetLastError();
   if(!HistorySelect((datetime)journalWindowStart,(datetime)(journalWindowEnd-1)))return JournalHistoryRetry();
   int deals=HistoryDealsTotal(),orders=HistoryOrdersTotal();
   if(GetLastError()!=0 || deals<0 || orders<0)return JournalHistoryRetry();
   JournalFact facts[];int index=journalHistoryIndex,phase=journalHistoryPhase,work=0;
   if(phase==0 && index==0)
   {
      if(ArrayResize(journalWindowDeals,deals)!=deals || ArrayResize(journalWindowOrders,orders)!=orders)
         return JournalHistoryRetry();
   }
   if(deals!=ArraySize(journalWindowDeals) || orders!=ArraySize(journalWindowOrders))return JournalHistoryRetry();
   // Spend the same page budget on both passes. The second pass
   // verifies membership before advancing the durable checkpoint.
   if(phase>=2 && journalHistoryInvalidated)return JournalHistoryRetry();
   while(work<JOURNAL_PAGE && phase<4)
   {
      bool deal=phase==0 || phase==2;
      if(index>=(deal?deals:orders))
      {
         phase++;index=0;
         if(phase==2)
         {
            if(!DistinctTickets(journalWindowDeals,deals) || !DistinctTickets(journalWindowOrders,orders))return JournalHistoryRetry();
            journalHistoryInvalidated=false;
         }
         continue;
      }
      ResetLastError();
      ulong ticket=deal?HistoryDealGetTicket(index):HistoryOrderGetTicket(index);
      if(!ticket || GetLastError()!=0)return JournalHistoryRetry();
      if(phase<2)
      {
         if(deal)journalWindowDeals[index]=ticket;
         else journalWindowOrders[index]=ticket;
         string data;long ms=0;
         bool ok=deal?JournalDeal(ticket,data,ms):JournalOrder(ticket,false,data,ms);
         if(!ok || !JournalAddFact(facts,deal?"deal":"order",ticket,ms,data))return JournalHistoryRetry();
      }
      else if(ticket!=(deal?journalWindowDeals[index]:journalWindowOrders[index]))return JournalHistoryRetry();
      index++;work++;
   }
   bool finished=phase==4;
   ResetLastError();
   if(HistoryDealsTotal()!=deals || HistoryOrdersTotal()!=orders || GetLastError()!=0 ||
      (phase>=2 && journalHistoryInvalidated))return JournalHistoryRetry();
   if(!JournalQueueFacts(facts,finished?journalWindowStart:0,finished?journalWindowEnd:0,journalAudit)) return false;
   journalHistoryIndex=index;journalHistoryPhase=phase;
   if(finished)
   {
      journalWindowStart=0;
      if(journalAudit) journalAuditAt=now+(journalWindowEnd>=latest-60?60000:1000);
      if(journalError=="history_unavailable") journalError="";
   }
   return true;
}
// Live positions: only a complete, unchanged account inventory may establish
// absence. A missing historical page never generates tombstones.
bool JournalReadPositionInventory(string &ids)
{
   ids="";string record;
   if(FileIsExist(journalRoot+"positions.tmp")) return false;
   if(!FileIsExist(journalRoot+"positions")) return true;
   if(!JournalReadText(journalRoot+"positions",record) || StringLen(record)<65 || StringGetCharacter(record,64)!=10) return false;
   ids=StringSubstr(record,65);
   return StringSubstr(record,0,64)==JournalHash("positions|"+ids);
}
bool JournalWritePositionInventory(const string ids)
{
   string hash=JournalHash("positions|"+ids);
   return hash!="" && JournalWriteText(journalRoot+"positions",hash+"\n"+ids);
}
bool JournalLiveCurrent()
{
   ResetLastError();
   return journalLiveEpoch==journalEpoch && journalLiveCount==PositionsTotal() &&
      journalLiveOrders==OrdersTotal() && GetLastError()==0;
}
bool RestartJournalLive()
{
   journalLivePhase=0;
   return false;
}
bool JournalLiveStep(const ulong now)
{
   if(journalLivePhase==0)
   {
      if(now<journalLiveAt) return false;
      ResetLastError();
      journalLiveEpoch=journalEpoch;journalLiveCount=PositionsTotal();journalLiveOrders=OrdersTotal();
      if(!journalLive.Start(journalLiveCount,journalLiveOrders))return false;
      journalLiveIds="";journalOldIds="";journalRetiredIds="";
      if(!JournalReadPositionInventory(journalOldIds))
      {journalStorageFailed=true;return false;}
      journalLiveIndex=0;journalLivePhase=1;
   }
   if(!JournalLiveCurrent())return RestartJournalLive();
   JournalFact facts[];int work=0;
   if(journalLivePhase==1)
   {
      int index=journalLiveIndex;string ids=journalLiveIds,unionIds=journalOldIds;
      while(index<journalLiveCount && work<JOURNAL_PAGE)
      {
         ResetLastError();
         ulong ticket=PositionGetTicket(index),id=0;string data;long ms=0;
         if(!ticket || !journalLive.Position(index,ticket,(ulong)PositionGetInteger(POSITION_IDENTIFIER)) ||
            !JournalPosition(ticket,id,data,ms) || id!=journalLive.identifiers[index] ||
            !JournalAddFact(facts,"position",id,ms,data))return RestartJournalLive();
         string token="|"+JournalUInt(id)+"|";
         if(StringFind(unionIds,token)<0)unionIds+=token;
         ids+=token;index++;work++;
      }
      if(!DistinctTickets(journalLive.positions,index) || !DistinctTickets(journalLive.identifiers,index) ||
         !JournalLiveCurrent())return RestartJournalLive();
      // Persist every observed ID before enqueue: a crash or interrupted scan
      // cannot lose the identity of a position already sent to the server.
      if(unionIds!=journalOldIds && !JournalWritePositionInventory(unionIds)){journalStorageFailed=true;return false;}
      journalOldIds=unionIds;
      if(!JournalQueueFacts(facts)) return false;
      journalLiveIndex=index;journalLiveIds=ids;
      if(index==journalLiveCount){journalLivePhase=2;journalLiveIndex=0;}
      return true;
   }
   if(journalLivePhase==2)
   {
      int index=journalLiveIndex;
      while(index<journalLiveOrders && work<JOURNAL_PAGE)
      {
         ResetLastError();
         ulong ticket=OrderGetTicket(index);string data;long ms=0;
         if(!journalLive.Order(index,ticket) || !JournalOrder(ticket,true,data,ms) ||
            !JournalAddFact(facts,"order",ticket,ms,data))return RestartJournalLive();
         index++;work++;
      }
      if(!DistinctTickets(journalLive.orders,index) || !JournalLiveCurrent())return RestartJournalLive();
      if(!JournalQueueFacts(facts)) return false;
      journalLiveIndex=index;
      if(index==journalLiveOrders)
      {
         ArrayResize(journalOldList,0);StringSplit(journalOldIds,124,journalOldList);journalMissingIndex=0;
         journalLiveIndex=0;journalLivePhase=3;
      }
      return true;
   }
   // Include cached rows in a second, bounded membership pass.
   // Counts and the transaction epoch fence every page through deletion.
   if(journalLivePhase==3)
   {
      while(work<JOURNAL_PAGE && journalLiveIndex<journalLiveCount+journalLiveOrders)
      {
         int i=journalLiveIndex;
         if(i<journalLiveCount)
         {
            if(PositionGetTicket(i)!=journalLive.positions[i] ||
               (ulong)PositionGetInteger(POSITION_IDENTIFIER)!=journalLive.identifiers[i])return RestartJournalLive();
         }
         else if(OrderGetTicket(i-journalLiveCount)!=journalLive.orders[i-journalLiveCount])return RestartJournalLive();
         journalLiveIndex++;work++;
      }
      if(GetLastError()!=0 || !JournalLiveCurrent())return RestartJournalLive();
      if(journalLiveIndex<journalLiveCount+journalLiveOrders)return true;
      journalLivePhase=4;
   }
   int index=journalMissingIndex;string retired=journalRetiredIds;
   while(index<ArraySize(journalOldList) && work<JOURNAL_PAGE)
   {
      string id=journalOldList[index++];if(id=="") continue;
      // A prior build could persist the same live identifier twice.
      string token="|"+id+"|";
      if(StringFind(journalLiveIds,token)<0 && StringFind(retired,token)<0)
      {
         ulong ticket=0;if(!JournalParseUInt(id,ticket) || ticket==0){journalStorageFailed=true;return false;}
         if(!JournalAddFact(facts,"position",ticket,(long)TimeCurrent()*1000,"null")) return false;
         retired+=token;
      }
      work++;
   }
   if(!JournalLiveCurrent())return RestartJournalLive();
   if(!JournalQueueFacts(facts)) return false;
   journalMissingIndex=index;journalRetiredIds=retired;
   if(index==ArraySize(journalOldList))
   {
      if(!JournalLiveCurrent())return RestartJournalLive();
      if(!JournalWritePositionInventory(journalLiveIds)){journalStorageFailed=true;return false;}
      journalLivePhase=0;journalLiveAt=now+60000;
   }
   return true;
}
// Keep local evidence ahead of network work, then service admission and the
// heartbeat before an unbounded queue of Guardian or historical packets.
bool JournalSyncReady(const ulong now)
{
   if(journalLock==INVALID_HANDLE || journalIdentity!=JournalIdentity())return false;
   if(journalStorageFailed || !JournalSaveHints() || !TerminalInfoInteger(TERMINAL_CONNECTED))return false;
   if(journalPending!="" || journalToken=="" || journalRevoked || !journalActivated)
   {
      if(now<journalNextHttp)return false;
      if(journalPending!="" && !(journalResumePending && JournalTokenValid(JournalPairingCode) &&
         JournalHash(JournalPairingCode)!=journalPendingHash))JournalPair(now);
      else if(journalToken=="" || journalRevoked || journalPending!="")JournalStartActivation(now);
      else JournalResume(now);
      return false;
   }
   if(journalQueueBytes>JOURNAL_QUEUE_LIMIT-128*1024)journalError="queue_full";
   if(now>=journalHeartbeatAt){JournalHeartbeat(now);return false;}
   return JournalOnlineFresh();
}
void JournalTimer()
{
   ulong now=GetTickCount64();
   if(journalLock==INVALID_HANDLE || journalStorageFailed || journalRejected || journalIdentity!=JournalIdentity())return;
   if(JournalSendQueued(now)) return;
   if(JournalHintStep()) return;
   if(now>=journalSnapshotAt && JournalSnapshot(now)) return;
   if(JournalLiveStep(now)) return;
   JournalHistoryStep(now);
}
#endif
