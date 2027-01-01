#ifndef CSM_STORAGE_PROFILE
#define CSM_STORAGE_PROFILE
// The loopback build may share a terminal with an installed release.
// Keep both account-scoped and origin-scoped storage private to that build.
#ifdef CHU_JOURNAL_QA
#define CSM_FILES "CSM_QA\\"
#define CSM_OBJECTS "CSMQ_"
#define CSM_MARKER "ChuSniper_QA_StateIdentity"
#define CSM_PERMISSION "CSQ."
#else
#define CSM_FILES ""
#define CSM_OBJECTS "CSM_"
#define CSM_MARKER "ChuSniper_StateIdentity"
#define CSM_PERMISSION "CSJ."
#endif
string JournalAccountFolder(const string identity){return CSM_FILES+"CSJ\\acct-"+identity+"\\";}
string JournalSyncFolder(const string scope){return CSM_FILES+"CSJ\\sync-"+scope+"\\";}
#endif
