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
   // Adversarial vectors: RFC 8032 test key, never the distribution key.
   string rfcSignature="e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b";
   Check(ChuDecodeHex(rfcSignature,sig) && ChuDecodeHex(publicKey,pub),"restore RFC vector");
   Check(ChuVerifyLicense(temporal,"3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",claims)==CHU_LICENSE_INVALID,"wrong public key");
   uchar badPoint[32],raw[91];
   Check(ChuDecodeHex("0100000000000000000000000000000000000000000000000000000000000000",badPoint) && !ChuEdVerify(badPoint,sig,empty,0),"reject A identity");
   ChuDecodeHex(rfcSignature,sig);
   for(int i=0;i<32;i++) sig[i]=badPoint[i];
   Check(!ChuEdVerify(pub,sig,empty,0),"reject R identity");
   ChuDecodeHex(rfcSignature,sig);
   Check(ChuDecodeHex("0000000000000000000000000000000000000000000000000000000000000000",badPoint) && !ChuEdVerify(badPoint,sig,empty,0),"reject A order-four point");
   ChuDecodeHex(rfcSignature,sig);
   for(int i=0;i<32;i++) sig[i]=badPoint[i];
   Check(!ChuEdVerify(pub,sig,empty,0),"reject R order-four point");
   ChuDecodeHex(rfcSignature,sig);
   Check(ChuDecodeHex("edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",badPoint) && !ChuEdVerify(badPoint,sig,empty,0),"reject A noncanonical y=p");
   ChuDecodeHex(rfcSignature,sig);
   for(int i=0;i<32;i++) sig[i]=badPoint[i];
   Check(!ChuEdVerify(pub,sig,empty,0),"reject R noncanonical y=p");
   ChuDecodeHex(rfcSignature,sig);
   for(int i=0;i<32;i++) sig[32+i]=CHU_L[i];
   Check(!ChuEdVerify(pub,sig,empty,0),"reject S equal to L");
   sig[32]++;Check(!ChuEdVerify(pub,sig,empty,0),"reject S greater than L");
   string noncanonical=StringSubstr(temporal,0,126)+"R";
   Check(!ChuDecodeToken(noncanonical,raw),"reject noncanonical base64url tail bits");
   Check(ChuVerifyLicense(noncanonical,publicKey,claims)==CHU_LICENSE_INVALID,"noncanonical token invalid");
   Check(ChuVerifyLicense("CHU1.WFgBAAAAAAAAAAAAAAAAaxXwwAAAAAAAAAAAG6QiJjLl25TLz3rhOao1tIi00jZXldjxbqWtzrDGd8cKlzyZN5Mj__lpmfsWX7ZpHnBDMwkdjewzgL5CDaMfAg",publicKey,claims)==CHU_LICENSE_INVALID,"wrong signed product");
   Check(ChuVerifyLicense("CHU1.Q0gCAAAAAAAAAAAAAAAAaxXwwAAAAAAAAAAAMYZBq3EZgYSvCfOn7uoGz8IbPi1oNT6D4O0emWsa7iAHysQPYqAFB_LBN1REgjCIIUlYti0DPxj8FhGIkDQnAA",publicKey,claims)==CHU_LICENSE_INVALID,"wrong signed version");
   Check(ChuVerifyLicense("CHU1.Q0gBgAAAAAAAAAAAAAAAaxXwwAAAAAAAAAAAkCNwDUYhoEl-NSfEu1OhvqGt5QBvcTFF2Rtd0tu9uMv34EbmolibdFqEvZqwFNizy17B7BaHV25d6elrCPmYAA",publicKey,claims)==CHU_LICENSE_INVALID,"signed account overflow");
   Check(ChuVerifyLicense("CHU1.Q0gBAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVmiu_Gq8cCOwnxrVIZ2RC6lMVNf1Dtm3ddIjwDAp-Sn0H_5pdjWU7tC0362wQHwxpqaGTCqQpS3De1M3Ve6KAg",publicKey,claims)==CHU_LICENSE_INVALID,"signed zero issuance");
   Check(ChuVerifyLicense("CHU1.Q0gBAAAAAAAAAAAAAAAHkz__gAAAAAAAAAAAjSP4k1Hh5f1VtO_xcnyxsth8uWh8UYCWbLIsckzvc9SRWTUkPvDf4KB6x3drEdwhIftc5KIAMWnWTEDEN-MkBg",publicKey,claims)==CHU_LICENSE_INVALID,"signed issuance overflow");
   Check(ChuVerifyLicense("CHU1.Q0gBAAAAAAAAAAAAAAAAaxXwwAAAAABrFfDAa77sJdx4d-3HjWWNiN4rLU_ct_A2NWSKjo0x5TrWxWJqnhzL24htPAXIkPnSA25-o5do0c8FJenvXtp3J2jyAw",publicKey,claims)==CHU_LICENSE_INVALID,"signed expiry equals issuance");
   Check(ChuVerifyLicense("CHU1.Q0gBAAAAAAAAAAAAAAAAaxXwwAAAAABrFfC_TouKxAvCo1yR2-suvCg9JHGxyvhSeArloeIPc04ypXiy2CRl6z0z4FPgs54z9vXBkio1Siytnx24AYf_lbE6CQ",publicKey,claims)==CHU_LICENSE_INVALID,"signed expiry before issuance");
   Check(ChuVerifyLicense("CHU1.Q0gBAAAAAAAAAAAAAAAAaxXwwAAAAAeTP_-AWkesP5BC8fzuy4qj7SLIyZHpxj60LnB5YyoNEs98KGa7XuZ6ZkntlhaauSmADJaE5eTI2LqFPdk4W7qH_ceIAw",publicKey,claims)==CHU_LICENSE_INVALID,"signed expiry overflow");
   Check(ChuVerifyLicense("CHU1.Q0gBf_________8AAAAHkz__fwAAAAAAAAAAW1bUm3sHPRYpTdCj_JtwlBK2C1Gn-vFVgaNWvoTuocXA9LhbSMW0xuM_5zFwP4hzoP9cP4ejUwcP3xfM_9afBg",publicKey,claims)==CHU_LICENSE_VALID,"signed maximum account and issue");
   Check(ChuLicenseAt(CHU_LICENSE_VALID,claims,(long)CHU_MAX_ACCOUNT,(long)CHU_MAX_TIME)==CHU_LICENSE_VALID,"maximum account lifetime valid");
   // Replacement policy only; actual broker deletion/send/alert still requires Demo QA.
   Check(ChuVerifyLicense(temporal,publicKey,claims)==CHU_LICENSE_VALID,"replacement policy fixture");
   Check(ChuEntryPermitted(ChuLicenseAt(CHU_LICENSE_VALID,claims,12345678,1799191999),true),"replacement pre-delete valid");
   Check(!ChuEntryPermitted(ChuLicenseAt(CHU_LICENSE_VALID,claims,12345678,1799192000),true),"replacement pre-send expired denied");
   Print("CHU LICENSE TESTS: ",passed," passed, ",failed," failed");
}
