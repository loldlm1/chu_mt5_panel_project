#ifndef CHU_LICENSE_RUNTIME_MQH
#define CHU_LICENSE_RUNTIME_MQH
#include "LicenseValidation.mqh"
#include "LicensePublicKey.mqh"
input string LicenseKey=""; // License Key
ChuLicenseClaims chuClaims;
ChuLicenseStatus chuVerified=CHU_LICENSE_MISSING,chuLicenseStatus=CHU_LICENSE_MISSING;

// Signature only at initialization; time and account checked on every entry.
void ChuRefreshLicense()
{
   ChuLicenseStatus next=ChuLicenseAt(chuVerified,chuClaims,AccountInfoInteger(ACCOUNT_LOGIN),(long)TimeGMT());
   if(next!=chuLicenseStatus){chuLicenseStatus=next;panelDirty=true;}
}
void ChuInitializeLicense()
{
   chuVerified=ChuVerifyLicense(LicenseKey,CHU_LICENSE_PUBLIC_KEY,chuClaims);
   ChuRefreshLicense();
}
bool ChuRequireEntryLicense()
{
   ChuRefreshLicense();
   if(ChuEntryPermitted(chuLicenseStatus,true)) return true;
   csmPanelStatus=ChuLicenseCaption(chuLicenseStatus);panelDirty=true;
   return false;
}
bool ChuRequireProtectiveStop(const int direction,const double oldSL,const double newSL)
{
   ChuRefreshLicense();
   return ChuStopPermitted(chuLicenseStatus,direction,oldSL,newSL);
}
#endif
