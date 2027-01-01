#ifndef CSM_JOURNAL_STORAGE
#define CSM_JOURNAL_STORAGE
#include "JournalWire.mqh"
#include "StorageProfile.mqh"
#define JOURNAL_QUEUE_LIMIT (64*1024*1024)
string journalRoot="",journalDevice="",journalToken="",journalCodeHash="";
long journalVersion=0,journalHistoryStart=0,journalCursor=0,journalAuditCursor=0;
int journalLock=INVALID_HANDLE;
string journalQueueFiles[];
long journalQueueBytes=0;
bool journalStorageFailed=false;

bool JournalReadText(const string path,string &value,const int limit=128*1024)
{
   value="";
   int f=FileOpen(path,FILE_READ|FILE_BIN|FILE_SHARE_READ);
   if(f==INVALID_HANDLE) return false;
   ulong size=FileSize(f);
   if(size>(ulong)limit){FileClose(f);return false;}
   uchar bytes[];ArrayResize(bytes,(int)size);
   bool ok=size==0 || FileReadArray(f,bytes,0,(int)size)==size;
   FileClose(f);
   if(ok && size>0) value=CharArrayToString(bytes,0,(int)size,CP_UTF8);
   return ok;
}
bool JournalWriteText(const string path,const string value)
{
   string tmp=path+".tmp";
   int f=FileOpen(tmp,FILE_WRITE|FILE_BIN);
   if(f==INVALID_HANDLE) return false;
   uchar bytes[];int n=StringToCharArray(value,bytes,0,WHOLE_ARRAY,CP_UTF8)-1;
   bool ok=n>=0 && (n==0 || FileWriteArray(f,bytes,0,n)==n);
   FileFlush(f);FileClose(f);
   if(!ok || !FileMove(tmp,0,path,FILE_REWRITE)) return false;
   string check;
   return JournalReadText(path,check) && check==value;
}
bool JournalSaveState()
{
   string record=journalDevice+"\n"+journalToken+"\n"+journalCodeHash+"\n"+JournalInt(journalVersion)+"\n"+
      JournalInt(journalHistoryStart)+"\n"+JournalInt(journalCursor)+"\n"+JournalInt(journalAuditCursor);
   string digest=JournalHash(record);
   if(digest=="" || !JournalWriteText(journalRoot+"state",digest+"\n"+record))
   {journalStorageFailed=true;return false;}
   return true;
}
bool JournalLoadState()
{
   if(FileIsExist(journalRoot+"state.tmp")) return false;
   if(!FileIsExist(journalRoot+"state")) return true;
   string value;string fields[];
   if(!JournalReadText(journalRoot+"state",value) || StringSplit(value,10,fields)!=8) return false;
   if(fields[0]!=JournalHash(StringSubstr(value,65)) || !JournalUuidValid(fields[1]) || !JournalTokenValid(fields[2]) ||
      StringLen(fields[3])!=64) return false;
   journalDevice=fields[1];journalToken=fields[2];journalCodeHash=fields[3];
   journalVersion=StringToInteger(fields[4]);journalHistoryStart=StringToInteger(fields[5]);
   journalCursor=StringToInteger(fields[6]);journalAuditCursor=StringToInteger(fields[7]);
   return journalVersion>=0 && journalHistoryStart>0 && journalCursor>=journalHistoryStart && journalAuditCursor>=journalHistoryStart;
}
string JournalQueueRoot(){return journalRoot+journalDevice+"\\";}
bool JournalLoadQueue()
{
   ArrayResize(journalQueueFiles,0);journalQueueBytes=0;
   if(journalDevice=="") return true;
   string name;
   long interrupted=FileFindFirst(JournalQueueRoot()+"q-*.packet.tmp",name);
   if(interrupted!=INVALID_HANDLE){FileFindClose(interrupted);return false;}
   long sequences[];
   long finder=FileFindFirst(JournalQueueRoot()+"q-*.packet",name);
   if(finder==INVALID_HANDLE) return true;
   bool ok=true;
   do
   {
      ulong sequence=0;
      if(StringLen(name)!=29 || !JournalParseUInt(StringSubstr(name,2,20),sequence) || sequence==0 || sequence>(ulong)journalVersion ||
         name!=StringFormat("q-%020I64u.packet",sequence)){ok=false;break;}
      int f=FileOpen(JournalQueueRoot()+name,FILE_READ|FILE_BIN);
      if(f==INVALID_HANDLE){ok=false;break;}
      ulong size=FileSize(f);FileClose(f);
      if(size==0 || size>128*1024 || journalQueueBytes+(long)size>JOURNAL_QUEUE_LIMIT){ok=false;break;}
      int n=ArraySize(sequences);ArrayResize(sequences,n+1);sequences[n]=(long)sequence;
      journalQueueBytes+=(long)size;
   }while(FileFindNext(finder,name));
   FileFindClose(finder);
   // File enumeration order is unspecified. Sort numeric sequences, not paths.
   ArraySort(sequences);ArrayResize(journalQueueFiles,ArraySize(sequences));
   for(int i=0;i<ArraySize(sequences);i++) journalQueueFiles[i]=StringFormat("q-%020I64u.packet",(ulong)sequences[i]);
   return ok;
}
long JournalReserveVersion(const int count=1)
{
   if(count<1 || journalStorageFailed || journalVersion>LONG_MAX-count) return 0;
   long first=journalVersion+1;journalVersion+=count;
   return JournalSaveState()?first:0;
}
// Packet body and ACK expectation are immutable. Cursor advances only after ACK.
// A checksum or storage failure stops transmission; no corrupt packet is skipped.
struct JournalPacket
{
   string endpoint,ids,checkpoint,body,cache;
   long cursor,audit;
};
bool JournalPutPacket(const long sequence,const JournalPacket &packet)
{
   string record=packet.endpoint+"\n"+packet.ids+"\n"+packet.checkpoint+"\n"+JournalInt(packet.cursor)+"\n"+
      JournalInt(packet.audit)+"\n"+packet.cache+"\n"+packet.body;
   string digest=JournalHash(record);
   if(digest=="") {journalStorageFailed=true;return false;}
   string value=digest+"\n"+record;
   uchar bytes[];int size=StringToCharArray(value,bytes,0,WHOLE_ARRAY,CP_UTF8)-1;
   if(size<=0 || size>128*1024){journalStorageFailed=true;return false;}
   if(journalQueueBytes+size>JOURNAL_QUEUE_LIMIT) return false;
   string name=StringFormat("q-%020I64u.packet",(ulong)sequence);
   if(FileIsExist(JournalQueueRoot()+name) || !JournalWriteText(JournalQueueRoot()+name,value))
   {journalStorageFailed=true;return false;}
   int n=ArraySize(journalQueueFiles);ArrayResize(journalQueueFiles,n+1);journalQueueFiles[n]=name;
   journalQueueBytes+=size;
   return true;
}
bool JournalReadPacket(JournalPacket &packet)
{
   if(ArraySize(journalQueueFiles)==0) return false;
   string value,fields[];
   if(!JournalReadText(JournalQueueRoot()+journalQueueFiles[0],value) || StringSplit(value,10,fields)!=8 ||
      fields[0]!=JournalHash(StringSubstr(value,65))) {journalStorageFailed=true;return false;}
   packet.endpoint=fields[1];packet.ids=fields[2];packet.checkpoint=fields[3];
   packet.cursor=StringToInteger(fields[4]);packet.audit=StringToInteger(fields[5]);packet.cache=fields[6];packet.body=fields[7];
   if(packet.endpoint!="sync/events" && packet.endpoint!="sync/snapshots") {journalStorageFailed=true;return false;}
   return true;
}
bool JournalRemovePacket()
{
   int n=ArraySize(journalQueueFiles);if(n==0) return false;
   string path=JournalQueueRoot()+journalQueueFiles[0];
   int f=FileOpen(path,FILE_READ|FILE_BIN);
   if(f==INVALID_HANDLE) return false;
   long size=(long)FileSize(f);FileClose(f);
   if(!FileDelete(path)) return false;
   journalQueueBytes-=size;
   for(int i=1;i<n;i++) journalQueueFiles[i-1]=journalQueueFiles[i];
   ArrayResize(journalQueueFiles,n-1);return true;
}
#endif
