#ifndef CHU_LICENSE_RUNTIME_MQH
#define CHU_LICENSE_RUNTIME_MQH
#include "LicenseValidation.mqh"
#include "LicensePublicKey.mqh"
ChuLicenseClaims chuClaims;
ChuLicenseStatus chuVerified=CHU_LICENSE_MISSING,chuLicenseStatus=CHU_LICENSE_MISSING;

// Signature only at initialization; time and account checked on every entry.
void ChuRefreshLicenseAt(const long now)
{
   ChuLicenseStatus next=ChuLicenseAt(chuVerified,chuClaims,AccountInfoInteger(ACCOUNT_LOGIN),now);
   if(next!=chuLicenseStatus)
   {
      if(csmPanelStatus==ChuLicenseCaption(chuLicenseStatus))csmPanelStatus=ChuLicenseCaption(next);
      chuLicenseStatus=next;panelDirty=true;
   }
}
void ChuRefreshLicense(){ChuRefreshLicenseAt((long)TimeGMT());}
void ChuInitializeLicense()
{
   chuVerified=ChuVerifyLicense(LicenseKey,CHU_LICENSE_PUBLIC_KEY,chuClaims);
   ChuRefreshLicense();
}
bool ChuRequireEntryLicenseAt(const long now)
{
   ChuRefreshLicenseAt(now);
   if(ChuEntryPermitted(chuLicenseStatus,true)) return true;
   csmPanelStatus=ChuLicenseCaption(chuLicenseStatus);panelDirty=true;
   return false;
}
bool ChuRequireEntryLicense(){return ChuRequireEntryLicenseAt((long)TimeGMT());}
bool ChuRequireProtectiveStop(const int direction,const double oldSL,const double newSL)
{
   ChuRefreshLicense();
   return ChuStopPermitted(chuLicenseStatus,direction,oldSL,newSL);
}
#endif
