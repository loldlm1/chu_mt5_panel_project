#ifndef CSM_JOURNAL_WIRE
#define CSM_JOURNAL_WIRE
// Protocol v1. No trade requests; exact tickets are strings on the wire.
string JournalUInt(const ulong value){return StringFormat("%I64u",value);}
string JournalInt(const long value){return StringFormat("%I64d",value);}
bool JournalParseUInt(const string value,ulong &out)
{
   out=0;int n=StringLen(value);if(n<1 || n>20) return false;
   for(int i=0;i<n;i++)
   {
      ushort ch=StringGetCharacter(value,i);if(ch<48 || ch>57) return false;
      ulong digit=(ulong)(ch-48);
      if(out>(ULONG_MAX-digit)/10) return false;
      out=out*10+digit;
   }
   return true;
}
string JournalQuote(const string value)
{
   string out="\"";
   for(int i=0;i<StringLen(value);i++)
   {
      ushort ch=StringGetCharacter(value,i);
      if(ch==0) return "null"; // Invalid PostgreSQL text must not be sent as a string.
      if(ch==34 || ch==92) out+="\\"+ShortToString(ch);
      else if(ch<32) out+=StringFormat("\\u%04x",ch);
      else out+=ShortToString(ch);
   }
   return out+"\"";
}
string JournalTicket(const ulong value){return value==0?"null":JournalQuote(JournalUInt(value));}
string JournalDecimal(const double value)
{
   if(!MathIsValidNumber(value) || MathAbs(value)>=1000000000000.0) return "null";
   return JournalQuote(DoubleToString(value==0?0:value,8));
}
string JournalHash(const string value)
{
   uchar data[],key[],digest[];
   int n=StringToCharArray(value,data,0,WHOLE_ARRAY,CP_UTF8);
   if(n<1) return "";
   ArrayResize(data,n-1);
   if(CryptEncode(CRYPT_HASH_SHA256,data,key,digest)!=32) return "";
   string out="";
   for(int i=0;i<32;i++) out+=StringFormat("%02x",(uint)digest[i]);
   return out;
}
string JournalIso(const long ms)
{
   MqlDateTime t={};
   if(ms<0 || !TimeToStruct((datetime)(ms/1000),t)) return "null";
   return JournalQuote(StringFormat("%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",t.year,t.mon,t.day,t.hour,t.min,t.sec,(int)(ms%1000)));
}
// Confirmed offset applies only to its explicit broker-wall interval.
string JournalBrokerTime(const long ms,const int offset,const datetime from,const datetime to)
{
   if(ms<0) return "null";
   bool known=offset>=-840 && offset<=840 && from<to && ms>=(long)from*1000 && ms<(long)to*1000;
   string utc=known?JournalIso(ms-(long)offset*60000):"null";
   return "{\"server_ms\":"+JournalQuote(JournalInt(ms))+",\"utc\":"+utc+
          ",\"offset_minutes\":"+(utc=="null"?"null":IntegerToString(offset))+"}";
}
string JournalCompact(const string json)
{
   string out="";bool quoted=false,escaped=false;
   for(int i=0;i<StringLen(json);i++)
   {
      ushort ch=StringGetCharacter(json,i);
      if(quoted || (ch!=32 && ch!=9 && ch!=10 && ch!=13)) out+=ShortToString(ch);
      if(quoted && escaped){escaped=false;continue;}
      if(quoted && ch==92){escaped=true;continue;}
      if(ch==34) quoted=!quoted;
   }
   return quoted || escaped?"":out;
}
// Extract only complete top-level JSON members. Server's response values are
// validated by exact expected JSON or restricted ASCII, never executed.
string JournalField(const string json,const string name)
{
   string compact=JournalCompact(json);
   if(StringLen(compact)<2 || StringGetCharacter(compact,0)!=123 || StringGetCharacter(compact,StringLen(compact)-1)!=125) return "";
   int n=StringLen(compact),i=1;string found="";
   while(i<n-1)
   {
      if(StringGetCharacter(compact,i)!=34) return "";
      int end=StringFind(compact,"\"",i+1);
      if(end<0 || end+1>=n || StringGetCharacter(compact,end+1)!=58) return "";
      string key=StringSubstr(compact,i+1,end-i-1);
      int start=end+2;int depth=0;bool quoted=false,escaped=false;
      for(i=start;i<n;i++)
      {
         ushort ch=StringGetCharacter(compact,i);
         if(quoted){if(escaped) escaped=false;else if(ch==92) escaped=true;else if(ch==34) quoted=false;continue;}
         if(ch==34){quoted=true;continue;}
         if(ch==123 || ch==91) depth++;
         else if(ch==125 || ch==93){if(depth==0) break;depth--;}
         else if(ch==44 && depth==0) break;
      }
      if(i==start || quoted || depth!=0 || i>=n) return "";
      if(key==name){if(found!="") return "";found=StringSubstr(compact,start,i-start);}
      if(StringGetCharacter(compact,i)==125) return i==n-1?found:"";
      if(StringGetCharacter(compact,i)!=44) return "";
      i++;
   }
   return found;
}
string JournalPlain(const string quoted)
{
   int n=StringLen(quoted);
   if(n<2 || StringGetCharacter(quoted,0)!=34 || StringGetCharacter(quoted,n-1)!=34) return "";
   string out=StringSubstr(quoted,1,n-2);
   for(int i=0;i<StringLen(out);i++)
   {
      ushort ch=StringGetCharacter(out,i);
      if(ch<32 || ch>126 || ch==34 || ch==92) return "";
   }
   return out;
}
bool JournalTokenValid(const string token)
{
   if(StringLen(token)!=43) return false;
   for(int i=0;i<43;i++)
   {
      ushort ch=StringGetCharacter(token,i);
      if(!((ch>=65 && ch<=90)||(ch>=97 && ch<=122)||(ch>=48 && ch<=57)||ch==45||ch==95)) return false;
   }
   return true;
}
bool JournalUuidValid(const string value)
{
   if(StringLen(value)!=36) return false;
   for(int i=0;i<36;i++)
   {
      ushort ch=StringGetCharacter(value,i);
      if(i==8 || i==13 || i==18 || i==23){if(ch!=45) return false;}
      else if(!((ch>=48 && ch<=57)||(ch>=97 && ch<=102))) return false;
   }
   return true;
}
// Journal's Name validator strips Unicode White_Space at the edges.
// Normalize terminal labels before JSON quoting, never a reply, login,
// currency or the original account identity used for storage and instance IDs.
bool JournalLabelSpace(const ushort ch)
{
   return (ch>=9 && ch<=13) || ch==32 || ch==0x85 || ch==0xA0 || ch==0x1680 ||
          (ch>=0x2000 && ch<=0x200A) || ch==0x2028 || ch==0x2029 || ch==0x202F ||
          ch==0x205F || ch==0x3000;
}
string JournalQuotedLabel(const string label)
{
   int first=0,end=StringLen(label);
   while(first<end && JournalLabelSpace(StringGetCharacter(label,first)))first++;
   while(first<end && JournalLabelSpace(StringGetCharacter(label,end-1)))end--;
   return JournalQuote(first==end?"":StringSubstr(label,first,end-first));
}
// Match verified terminal spelling. Keep ASCII case tolerance for older
// server replies. Other characters must still agree exactly.
bool JournalLabelMatches(const string wire,const string expected)
{
   if(StringLen(expected)<=2 || expected=="null" || StringLen(wire)!=StringLen(expected))return false;
   for(int i=0;i<StringLen(expected);i++)
   {
      ushort a=StringGetCharacter(expected,i),b=StringGetCharacter(wire,i);
      if(a>='A' && a<='Z')a+=32;
      if(b>='A' && b<='Z')b+=32;
      if(a!=b)return false;
   }
   return true;
}
bool GuardianLabelMatches(const string wire,const string terminal)
{
   return JournalLabelMatches(wire,JournalQuotedLabel(terminal));
}
#define JOURNAL_MANAGER_VERSION "0.21.0"
#ifdef CHU_JOURNAL_QA
#define JOURNAL_TRUSTED_ORIGIN "https://127.0.0.1:18443"
#else
// A continuing deployment can build for its original exact HTTPS origin.
// There is still just one destination, fixed before distribution.
#ifdef CHU_JOURNAL_DEPLOYMENT_ORIGIN
#define JOURNAL_TRUSTED_ORIGIN CHU_JOURNAL_DEPLOYMENT_ORIGIN
#else
#define JOURNAL_TRUSTED_ORIGIN "https://sniperjournal.duckdns.org"
#endif
#endif
// Only for locating earlier local state. This syntax test never authorizes a request.
bool JournalLegacyOrigin(const string value)
{
   if(StringFind(value,"https://")!=0 || StringLen(value)<=8 || StringLen(value)>200) return false;
   for(int i=8;i<StringLen(value);i++)
   {
      ushort ch=StringGetCharacter(value,i);
      if(!((ch>=65 && ch<=90)||(ch>=97 && ch<=122)||(ch>=48 && ch<=57)||ch==45||ch==46||ch==58)) return false;
   }
   return true;
}
bool JournalOriginValid(const string value)
{
#ifndef CHU_JOURNAL_QA
   if(value=="https://127.0.0.1:18443")return false;
#endif
   return value==JOURNAL_TRUSTED_ORIGIN && JournalLegacyOrigin(value);
}
string JournalActivationBody(const string company,const string server,const string login,const string currency,const string code)
{
   return "{\"broker\":"+JournalQuotedLabel(company)+",\"server\":"+JournalQuotedLabel(server)+
      ",\"login\":"+JournalQuote(login)+",\"currency\":"+JournalQuote(currency)+
      ",\"protocol\":1,\"terminal\":\"Chu Sniper Manager\""+(code!=""?",\"code\":"+JournalQuote(code):"")+"}";
}
bool JournalPermissionFresh(const ulong ttl,const ulong started,const ulong utc,const ulong tick,const ulong wall)
{
   return ttl>0 && ttl<=120 && utc>0 && tick>=started && wall>=utc && tick-started<ttl*1000 && wall-utc<ttl;
}
bool JournalLicenseSeconds(const string reply,ulong &seconds)
{
   return JournalParseUInt(JournalField(reply,"license_seconds"),seconds) && seconds>0 && seconds<=120;
}
bool JournalActivationMatches(const string reply,const string instance,const string identity)
{
   ulong seconds=0;
   return JournalField(reply,"protocol")=="1" && JournalPlain(JournalField(reply,"manager"))==JOURNAL_MANAGER_VERSION &&
          StringLen(instance)==64 && JournalPlain(JournalField(reply,"instance_id"))==instance &&
          JournalUuidValid(JournalPlain(JournalField(reply,"account_id"))) &&
          JournalLicenseSeconds(reply,seconds) &&
          JournalLabelMatches(JournalField(reply,"broker"),JournalField(identity,"broker")) &&
          JournalLabelMatches(JournalField(reply,"server"),JournalField(identity,"server")) &&
          JournalField(reply,"login")==JournalField(identity,"login") &&
          JournalField(reply,"currency")==JournalField(identity,"currency");
}
bool JournalPolicyMatches(const string reply,const string device,const string session)
{
   if(!JournalUuidValid(device) || !JournalUuidValid(session))return false;
   string revision=JournalHash(device+"|"+session);
   return revision!="" && JournalPlain(JournalField(reply,"connection_revision"))==revision;
}
bool JournalHeartbeatMatches(const string reply,const string session,ulong &seconds)
{
   return JournalUuidValid(session) && JournalField(reply,"protocol")=="1" && JournalField(reply,"ok")=="true" &&
      JournalPlain(JournalField(reply,"session_id"))==session &&
      JournalLicenseSeconds(reply,seconds);
}
string journalInstance="",journalSession="";
int JournalHttp(const string origin,const string endpoint,const string token,const string body,string &response)
{
   uchar bytes[];char payload[],reply[];string headers;
   int n=StringToCharArray(body,bytes,0,WHOLE_ARRAY,CP_UTF8)-1;
   if(n<0 || n>60*1024 || !JournalOriginValid(origin)) return -1;
   ArrayResize(payload,n);
   for(int i=0;i<n;i++) payload[i]=(char)bytes[i];
   string requestHeaders="Content-Type: application/json\r\nAccept: application/json\r\n";
   if(StringLen(journalInstance)!=64 || (token!="" && !JournalTokenValid(token)))return -1;
   requestHeaders+="X-SJ-Manager: "+JOURNAL_MANAGER_VERSION+"\r\nX-SJ-Protocol: 1\r\nX-SJ-Instance: "+journalInstance+"\r\n";
   if(endpoint!="activate" && endpoint!="pair")
   {
      if(!JournalUuidValid(journalSession))return -1;
      requestHeaders+="X-SJ-Session: "+journalSession+"\r\n";
   }
   if(token!="") requestHeaders+="Authorization: Bearer "+token+"\r\n";
   ResetLastError();
   int code=WebRequest("POST",origin+"/api/mt5/"+endpoint,requestHeaders,1000,payload,reply,headers);
   int count=ArraySize(reply);response="";
   if(count>60*1024) return -1;
   ArrayResize(bytes,count);
   for(int i=0;i<count;i++) bytes[i]=(uchar)reply[i];
   if(count>0) response=CharArrayToString(bytes,0,count,CP_UTF8);
   return code;
}
bool JournalAckMatches(const string response,const string ids,const string checkpoint,const bool snapshot)
{
   if(JournalField(response,"protocol")!="1" || JournalField(response,"ack")!=ids) return false;
   if(snapshot) return JournalField(response,"checkpoint")=="";
   string actual=JournalField(response,"checkpoint");
   if(checkpoint=="null") return actual=="null";
   return JournalField(actual,"start_ms")==JournalField(checkpoint,"start_ms") &&
          JournalField(actual,"end_ms")==JournalField(checkpoint,"end_ms");
}
#endif
