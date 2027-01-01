#ifndef CHU_LICENSE_VALIDATION_MQH
#define CHU_LICENSE_VALIDATION_MQH
#include "LicenseEd25519.mqh"

enum ChuLicenseStatus { CHU_LICENSE_VALID, CHU_LICENSE_MISSING, CHU_LICENSE_UNCONFIGURED,
   CHU_LICENSE_INVALID, CHU_LICENSE_ACCOUNT, CHU_LICENSE_EXPIRED, CHU_LICENSE_NOT_YET, CHU_LICENSE_ONLINE_WAIT };
struct ChuLicenseClaims { ulong account; ulong issued; ulong expires; };
const ulong CHU_MAX_TIME=32535215999;
const ulong CHU_MAX_ACCOUNT=9223372036854775807;

int ChuHexDigit(const ushort c)
{
   if(c>='0' && c<='9') return c-'0';
   if(c>='a' && c<='f') return c-'a'+10;
   if(c>='A' && c<='F') return c-'A'+10;
   return -1;
}
bool ChuDecodeHex(const string hex,uchar &out[])
{
   int n=ArraySize(out);
   if(StringLen(hex)!=2*n) return false;
   for(int i=0;i<n;i++)
   {
      int a=ChuHexDigit(StringGetCharacter(hex,2*i));
      int b=ChuHexDigit(StringGetCharacter(hex,2*i+1));
      if(a<0 || b<0) return false;
      out[i]=(uchar)(a*16+b);
   }
   return true;
}
int ChuB64Digit(const ushort c)
{
   if(c>='A' && c<='Z') return c-'A';
   if(c>='a' && c<='z') return c-'a'+26;
   if(c>='0' && c<='9') return c-'0'+52;
   if(c=='-') return 62;
   if(c=='_') return 63;
   return -1;
}
bool ChuDecodeToken(const string token,uchar &raw[])
{
   if(ArraySize(raw)!=91 || StringLen(token)!=127 || StringSubstr(token,0,5)!="CHU1.") return false;
   uint acc=0;int bits=0,pos=0;
   for(int i=5;i<127;i++)
   {
      int v=ChuB64Digit(StringGetCharacter(token,i));
      if(v<0) return false;
      acc=(acc<<6)|(uint)v;bits+=6;
      if(bits>=8)
      {
         bits-=8;
         if(pos>=91) return false;
         raw[pos++]=(uchar)(acc>>bits);
         acc&=(1<<bits)-1;
      }
   }
   return pos==91 && acc==0;
}
ulong ChuReadU64(const uchar &raw[],const int off)
{
   ulong value=0;
   for(int i=0;i<8;i++) value=(value<<8)|raw[off+i];
   return value;
}
ChuLicenseStatus ChuVerifyLicense(const string token,const string publicHex,ChuLicenseClaims &claims)
{
   claims.account=0;claims.issued=0;claims.expires=0;
   if(token=="") return CHU_LICENSE_MISSING;
   if(publicHex=="") return CHU_LICENSE_UNCONFIGURED;
   uchar raw[91],key[32],sig[64],payload[27];
   if(!ChuDecodeHex(publicHex,key) || !ChuDecodeToken(token,raw)) return CHU_LICENSE_INVALID;
   for(int i=0;i<27;i++) payload[i]=raw[i];
   for(int i=0;i<64;i++) sig[i]=raw[27+i];
   if(!ChuEdVerify(key,sig,payload,27)) return CHU_LICENSE_INVALID;
   if(raw[0]!=67 || raw[1]!=72 || raw[2]!=1) return CHU_LICENSE_INVALID;
   ulong account=ChuReadU64(raw,3),issued=ChuReadU64(raw,11),expires=ChuReadU64(raw,19);
   if(account>CHU_MAX_ACCOUNT || issued==0 || issued>CHU_MAX_TIME ||
      (expires!=0 && (expires<=issued || expires>CHU_MAX_TIME))) return CHU_LICENSE_INVALID;
   claims.account=account;claims.issued=issued;claims.expires=expires;
   return CHU_LICENSE_VALID;
}
ChuLicenseStatus ChuLicenseAt(const ChuLicenseStatus verified,const ChuLicenseClaims &claims,const long account,const long now)
{
   if(verified!=CHU_LICENSE_VALID) return verified;
   if(account<=0 || (claims.account!=0 && claims.account!=(ulong)account)) return CHU_LICENSE_ACCOUNT;
   if(claims.expires!=0)
   {
      if(now<=0 || (ulong)now<claims.issued) return CHU_LICENSE_NOT_YET;
      if((ulong)now>=claims.expires) return CHU_LICENSE_EXPIRED;
   }
   return CHU_LICENSE_VALID;
}
bool ChuEntryPermitted(const ChuLicenseStatus status,const bool tradeAllowed)
{
   return tradeAllowed && status==CHU_LICENSE_VALID;
}
bool ChuStopPermitted(const ChuLicenseStatus status,const int direction,const double oldSL,const double newSL)
{
   if(status==CHU_LICENSE_VALID) return true;
   if(newSL<=0 || (direction!=1 && direction!=-1)) return false;
   return oldSL==0 || (oldSL>0 && direction*(newSL-oldSL)>=0);
}
string ChuLicenseCaption(const ChuLicenseStatus status)
{
   switch(status)
   {
      case CHU_LICENSE_VALID:return "Licensed";
      case CHU_LICENSE_ONLINE_WAIT:return "Journal: sin conexion";
      case CHU_LICENSE_MISSING:return "License Required";
      case CHU_LICENSE_UNCONFIGURED:return "License Key Setup Required";
      case CHU_LICENSE_ACCOUNT:return "Account Mismatch";
      case CHU_LICENSE_EXPIRED:return "License Expired";
      case CHU_LICENSE_NOT_YET:return "License Not Yet Valid";
      default:return "Invalid License";
   }
}
#endif
