#property strict
#include "../Experts/ChuSniper/LicenseValidation.mqh"
// RFC 8032 test key only. Never used by the distribution EA.
int passed=0,failed=0;
void Check(const bool condition,const string label)
{
   if(condition){passed++;Print("PASS ",label);}
   else{failed++;Print("FAIL ",label);}
}
void OnStart()
{
   string publicKey="d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a";
   string temporal="CHU1.Q0gBAAAAAAC8YU4AAAAAaxXwwAAAAABrPX3AkjjrJA2Nv7rv0JLU1qWbMsNnZQ4_CVPIqrf2GIRAhN2JgwsHVA6O08RMbLpEQ4o3bj1S6jovJkm23-kSih61AQ";
   string universal="CHU1.Q0gBAAAAAAAAAAAAAAAAaxXwwAAAAABrKbdAuVF3XeKDJPsuF6_0YZ9UW5__F8laZiGpHGkbW3MnWwfAT9s-wAHtz0MVkV56qp3QGKUvfdA0IumzPnnk-PGsCA";
   string lifetime="CHU1.Q0gBAAAAAAAAAAAAAAAAaxXwwAAAAAAAAAAArJgFbGNLWN0yHz76Vo1qm-nHTV_IAualDbSSPZa--ETazNnh59FsOMBH8QkiN3iKveF4gfeXl6TioZN4gRL9CQ";
   string boundLife="CHU1.Q0gBAAAAAAC8YU4AAAAAaxXwwAAAAAAAAAAA06trwvloRZpCQKZgcaqWnhhGsxcFBs56aT3DLshyzHCJshOa1qXBdvtHpeBB-q4IMk-vcbw2OFLOi2rnEwpIDg";
   ChuLicenseClaims claims;
   uchar pub[32],sig[64],empty[1];
   Check(ChuDecodeHex(publicKey,pub),"RFC public key");
   Check(ChuDecodeHex("e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",sig),"RFC signature hex");
   Check(ChuEdVerify(pub,sig,empty,0),"RFC8032 vector 1");
   sig[0]^=1;Check(!ChuEdVerify(pub,sig,empty,0),"RFC tamper rejection");
   Check(ChuVerifyLicense(temporal,publicKey,claims)==CHU_LICENSE_VALID,"Python account token signature");
   Check(claims.account==12345678 && claims.issued==1796600000 && claims.expires==1799192000,"exact signed claims");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,12345678,1796600000)==CHU_LICENSE_VALID,"issued inclusive");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,12345678,1796599999)==CHU_LICENSE_NOT_YET,"future issue");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,12345678,1799191999)==CHU_LICENSE_VALID,"last valid second");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,12345678,1799192000)==CHU_LICENSE_EXPIRED,"expiry exclusive");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,12345679,1796600000)==CHU_LICENSE_ACCOUNT,"wrong account");
   Check(ChuVerifyLicense(universal,publicKey,claims)==CHU_LICENSE_VALID,"Python universal temporary");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,987654321,1796600000)==CHU_LICENSE_VALID,"universal across accounts");
   Check(ChuVerifyLicense(lifetime,publicKey,claims)==CHU_LICENSE_VALID,"Python universal lifetime");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,987654321,32535215999)==CHU_LICENSE_VALID,"lifetime no expiry");
   Check(ChuVerifyLicense(boundLife,publicKey,claims)==CHU_LICENSE_VALID,"Python account lifetime");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,987654321,1796600000)==CHU_LICENSE_ACCOUNT,"lifetime still bound");
   Check(ChuVerifyLicense("",publicKey,claims)==CHU_LICENSE_MISSING,"missing license");
   Check(ChuVerifyLicense(temporal,"",claims)==CHU_LICENSE_UNCONFIGURED,"unconfigured production key");
   Check(ChuVerifyLicense(temporal+"=",publicKey,claims)==CHU_LICENSE_INVALID,"padding rejected");
   Check(ChuVerifyLicense("CHU2."+StringSubstr(temporal,5),publicKey,claims)==CHU_LICENSE_INVALID,"version rejected");
   string changed=temporal;StringSetCharacter(changed,20,StringGetCharacter(changed,20)=='A'?'B':'A');
   Check(ChuVerifyLicense(changed,publicKey,claims)==CHU_LICENSE_INVALID,"modified token rejected");
   Check(ChuEntryPermitted(CHU_LICENSE_VALID,true),"valid entry gate");
   Check(!ChuEntryPermitted(CHU_LICENSE_VALID,false),"existing permissions preserved");
   Check(!ChuEntryPermitted(CHU_LICENSE_MISSING,true),"missing license entry gate");
   Check(!ChuEntryPermitted(CHU_LICENSE_INVALID,true),"invalid license entry gate");
   Check(!ChuEntryPermitted(CHU_LICENSE_UNCONFIGURED,true),"unconfigured key entry gate");
   Check(!ChuEntryPermitted(CHU_LICENSE_NOT_YET,true),"not yet valid entry gate");
   Check(!ChuEntryPermitted(CHU_LICENSE_EXPIRED,true),"expired entry gate");
   Check(!ChuEntryPermitted(CHU_LICENSE_ACCOUNT,true),"wrong account entry gate");
   Check(ChuStopPermitted(CHU_LICENSE_EXPIRED,1,100,101),"expired BUY improving SL");
   Check(!ChuStopPermitted(CHU_LICENSE_EXPIRED,1,100,99),"expired BUY weakening SL blocked");
   Check(ChuStopPermitted(CHU_LICENSE_EXPIRED,-1,100,99),"expired SELL improving SL");
   Check(!ChuStopPermitted(CHU_LICENSE_EXPIRED,-1,100,101),"expired SELL weakening SL blocked");
   Check(ChuStopPermitted(CHU_LICENSE_MISSING,1,0,100),"missing license may add SL");
   Check(!ChuStopPermitted(CHU_LICENSE_MISSING,1,100,0),"missing license cannot remove SL");
   Check(ChuStopPermitted(CHU_LICENSE_VALID,1,100,99),"licensed existing BE retreat preserved");
   Print("CHU LICENSE TESTS: ",passed," passed, ",failed," failed");
}
