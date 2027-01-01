#ifndef CHU_LICENSE_RUNTIME_MQH
#define CHU_LICENSE_RUNTIME_MQH
#include "LicenseValidation.mqh"
#include "LicensePublicKey.mqh"
ChuLicenseClaims chuClaims;
bool chuOnline=false;
ChuLicenseStatus chuVerified=CHU_LICENSE_MISSING,chuLicenseStatus=CHU_LICENSE_MISSING;

// Signature only at initialization; time and account checked on every entry.
void ChuRefreshLicenseAt(const long now)
{
   ChuLicenseStatus next=chuOnline?(JournalOnlineFresh()?CHU_LICENSE_VALID:CHU_LICENSE_ONLINE_WAIT):
      ChuLicenseAt(chuVerified,chuClaims,AccountInfoInteger(ACCOUNT_LOGIN),now);
   if(next!=chuLicenseStatus)
   {
      if(csmPanelStatus==ChuLicenseCaption(chuLicenseStatus))csmPanelStatus=ChuLicenseCaption(next);
      chuLicenseStatus=next;panelDirty=true;
   }
}
void ChuRefreshLicense(){ChuRefreshLicenseAt((long)TimeGMT());}
void ChuInitializeLicense(const bool online)
{
   chuOnline=online;
   chuVerified=online?CHU_LICENSE_MISSING:ChuVerifyLicense(LicenseKey,CHU_LICENSE_PUBLIC_KEY,chuClaims);
   // Reinitialization may briefly retain the previous chart's connector.
   if(online)chuLicenseStatus=CHU_LICENSE_ONLINE_WAIT;
   else ChuRefreshLicense();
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
