#ifndef CHU_LICENSE_ED25519_MQH
#define CHU_LICENSE_ED25519_MQH
// Verification-only adaptation of TweetNaCl (see docs/licensing-crypto.md).
// No private key operations. SHA-512 is restricted to one block (message <=47 bytes).
struct ChuFe { long v[16]; };
struct ChuPoint { ChuFe x,y,z,t; };
const long CHU_D[16]={0x78a3,0x1359,0x4dca,0x75eb,0xd8ab,0x4141,0x0a4d,0x0070,0xe898,0x7779,0x4079,0x8cc7,0xfe73,0x2b6f,0x6cee,0x5203};
const long CHU_D2[16]={0xf159,0x26b2,0x9b94,0xebd6,0xb156,0x8283,0x149a,0x00e0,0xd130,0xeef3,0x80f2,0x198e,0xfce7,0x56df,0xd9dc,0x2406};
const long CHU_X[16]={0xd51a,0x8f25,0x2d60,0xc956,0xa7b2,0x9525,0xc760,0x692c,0xdc5c,0xfdd6,0xe231,0xc0a4,0x53fe,0xcd6e,0x36d3,0x2169};
const long CHU_Y[16]={0x6658,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666,0x6666};
const long CHU_I[16]={0xa0b0,0x4a0e,0x1b27,0xc4ee,0xe478,0xad2f,0x1806,0x2f43,0xd7a7,0x3dfb,0x0099,0x2b4d,0xdf0b,0x4fc1,0x2480,0x2b83};
const uchar CHU_L[32]={0xed,0xd3,0xf5,0x5c,0x1a,0x63,0x12,0x58,0xd6,0x9c,0xf7,0xa2,0xde,0xf9,0xde,0x14,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0x10};
long ChuFloor(const long x,const long n){return x>=0?x/n:-((-x+n-1)/n);}
void ChuFeConst(ChuFe &r,const long &a[]){for(int i=0;i<16;i++)r.v[i]=a[i];}
void ChuFeOne(ChuFe &r,const long a=0){for(int i=0;i<16;i++)r.v[i]=0;r.v[0]=a;}
void ChuCarry(ChuFe &o){for(int i=0;i<16;i++){o.v[i]+=65536;long c=ChuFloor(o.v[i],65536);o.v[(i+1)%16]+=(c-1)*(i==15?38:1);o.v[i]-=c*65536;}}
void ChuSwap(ChuFe &p,ChuFe &q,const int b){long mask=-(long)b;for(int i=0;i<16;i++){long t=mask&(p.v[i]^q.v[i]);p.v[i]^=t;q.v[i]^=t;}}
void ChuPackFe(uchar &o[],const ChuFe &n){ChuFe m,t;t=n;ChuCarry(t);ChuCarry(t);ChuCarry(t);for(int j=0;j<2;j++){m.v[0]=t.v[0]-0xffed;for(int i=1;i<15;i++){m.v[i]=t.v[i]-0xffff-(ChuFloor(m.v[i-1],65536)&1);m.v[i-1]&=0xffff;}m.v[15]=t.v[15]-0x7fff-(ChuFloor(m.v[14],65536)&1);int b=(int)(ChuFloor(m.v[15],65536)&1);m.v[14]&=0xffff;ChuSwap(t,m,1-b);}for(int i=0;i<16;i++){o[2*i]=(uchar)(t.v[i]&255);o[2*i+1]=(uchar)(t.v[i]>>8);}}
bool ChuEq32(const uchar &a[],const uchar &b[]){int d=0;for(int i=0;i<32;i++)d|=a[i]^b[i];return d==0;}
bool ChuEqFe(const ChuFe &a,const ChuFe &b){uchar c[32],d[32];ChuPackFe(c,a);ChuPackFe(d,b);return ChuEq32(c,d);}
int ChuParity(const ChuFe &a){uchar d[32];ChuPackFe(d,a);return d[0]&1;}
void ChuUnpackFe(ChuFe &o,const uchar &n[]){for(int i=0;i<16;i++)o.v[i]=n[2*i]+((long)n[2*i+1]<<8);o.v[15]&=0x7fff;}
void ChuA(ChuFe &o,const ChuFe &a,const ChuFe &b){for(int i=0;i<16;i++)o.v[i]=a.v[i]+b.v[i];}
void ChuZ(ChuFe &o,const ChuFe &a,const ChuFe &b){for(int i=0;i<16;i++)o.v[i]=a.v[i]-b.v[i];}
void ChuM(ChuFe &o,const ChuFe &a,const ChuFe &b){long t[31];for(int i=0;i<31;i++)t[i]=0;for(int i=0;i<16;i++)for(int j=0;j<16;j++)t[i+j]+=a.v[i]*b.v[j];for(int i=0;i<15;i++)t[i]+=38*t[i+16];for(int i=0;i<16;i++)o.v[i]=t[i];ChuCarry(o);ChuCarry(o);}
void ChuS(ChuFe &o,const ChuFe &a){ChuM(o,a,a);}
void ChuInv(ChuFe &o,const ChuFe &a){ChuFe c;c=a;for(int i=253;i>=0;i--){ChuS(c,c);if(i!=2&&i!=4)ChuM(c,c,a);}o=c;}
void ChuPow(ChuFe &o,const ChuFe &a){ChuFe c;c=a;for(int i=250;i>=0;i--){ChuS(c,c);if(i!=1)ChuM(c,c,a);}o=c;}
void ChuPointAdd(ChuPoint &p,const ChuPoint &q){ChuFe a,b,c,d,t,e,f,g,h,k;ChuFeConst(k,CHU_D2);ChuZ(a,p.y,p.x);ChuZ(t,q.y,q.x);ChuM(a,a,t);ChuA(b,p.x,p.y);ChuA(t,q.x,q.y);ChuM(b,b,t);ChuM(c,p.t,q.t);ChuM(c,c,k);ChuM(d,p.z,q.z);ChuA(d,d,d);ChuZ(e,b,a);ChuZ(f,d,c);ChuA(g,d,c);ChuA(h,b,a);ChuM(p.x,e,f);ChuM(p.y,h,g);ChuM(p.z,g,f);ChuM(p.t,e,h);}
void ChuPointSwap(ChuPoint &p,ChuPoint &q,const int b){ChuSwap(p.x,q.x,b);ChuSwap(p.y,q.y,b);ChuSwap(p.z,q.z,b);ChuSwap(p.t,q.t,b);}
void ChuPointPack(uchar &r[],const ChuPoint &p){ChuFe tx,ty,zi;ChuInv(zi,p.z);ChuM(tx,p.x,zi);ChuM(ty,p.y,zi);ChuPackFe(r,ty);r[31]^=(uchar)(ChuParity(tx)<<7);}
void ChuScalar(ChuPoint &p,ChuPoint &q,const uchar &s[]){ChuFeOne(p.x);ChuFeOne(p.y,1);ChuFeOne(p.z,1);ChuFeOne(p.t);for(int i=255;i>=0;i--){int b=(s[i/8]>>(i&7))&1;ChuPointSwap(p,q,b);ChuPointAdd(q,p);ChuPointAdd(p,p);ChuPointSwap(p,q,b);}}
void ChuBase(ChuPoint &p,const uchar &s[]){ChuPoint q;ChuFeConst(q.x,CHU_X);ChuFeConst(q.y,CHU_Y);ChuFeOne(q.z,1);ChuM(q.t,q.x,q.y);ChuScalar(p,q,s);}
bool ChuUnpackNeg(ChuPoint &r,const uchar &p[]){ChuFe t,chk,num,den,den2,den4,den6,k,zero;ChuFeConst(k,CHU_D);ChuFeOne(zero);ChuFeOne(r.z,1);ChuUnpackFe(r.y,p);ChuS(num,r.y);ChuM(den,num,k);ChuZ(num,num,r.z);ChuA(den,r.z,den);ChuS(den2,den);ChuS(den4,den2);ChuM(den6,den4,den2);ChuM(t,den6,num);ChuM(t,t,den);ChuPow(t,t);ChuM(t,t,num);ChuM(t,t,den);ChuM(t,t,den);ChuM(r.x,t,den);ChuS(chk,r.x);ChuM(chk,chk,den);if(!ChuEqFe(chk,num)){ChuFeConst(k,CHU_I);ChuM(r.x,r.x,k);}ChuS(chk,r.x);ChuM(chk,chk,den);if(!ChuEqFe(chk,num))return false;if(ChuParity(r.x)==(p[31]>>7))ChuZ(r.x,zero,r.x);ChuM(r.t,r.x,r.y);uchar roundtrip[32];ChuPointPack(roundtrip,r);roundtrip[31]^=128;return ChuEq32(roundtrip,p);}
// Check trusted public keys are nonidentity members of the prime-order subgroup.
bool ChuIdentity(const ChuPoint &p){uchar a[32],b[32];for(int i=0;i<32;i++)b[i]=0;b[0]=1;ChuPointPack(a,p);return ChuEq32(a,b);}
bool ChuPrimeOrder(const ChuPoint &p){if(ChuIdentity(p))return false;ChuPoint q,r;q=p;ChuScalar(r,q,CHU_L);return ChuIdentity(r);}
bool ChuCanonicalScalar(const uchar &s[]){for(int i=31;i>=0;i--){if(s[i]<CHU_L[i])return true;if(s[i]>CHU_L[i])return false;}return false;}
void ChuReduce(uchar &r[]){long x[64];for(int i=0;i<64;i++){x[i]=r[i];r[i]=0;}long carry;int i,j;for(i=63;i>=32;i--){carry=0;for(j=i-32;j<i-12;j++){x[j]+=carry-16*x[i]*CHU_L[j-(i-32)];carry=ChuFloor(x[j]+128,256);x[j]-=carry*256;}x[j]+=carry;x[i]=0;}carry=0;for(j=0;j<32;j++){x[j]+=carry-ChuFloor(x[31],16)*CHU_L[j];carry=ChuFloor(x[j],256);x[j]&=255;}for(j=0;j<32;j++)x[j]-=carry*CHU_L[j];for(i=0;i<32;i++){x[i+1]+=ChuFloor(x[i],256);r[i]=(uchar)(x[i]&255);}}
// TweetNaCl SHA-512 compression; fixed one-block message for this protocol.
const ulong CHU_K[80]={
0x428a2f98d728ae22,0x7137449123ef65cd,0xb5c0fbcfec4d3b2f,0xe9b5dba58189dbbc,
0x3956c25bf348b538,0x59f111f1b605d019,0x923f82a4af194f9b,0xab1c5ed5da6d8118,
0xd807aa98a3030242,0x12835b0145706fbe,0x243185be4ee4b28c,0x550c7dc3d5ffb4e2,
0x72be5d74f27b896f,0x80deb1fe3b1696b1,0x9bdc06a725c71235,0xc19bf174cf692694,
0xe49b69c19ef14ad2,0xefbe4786384f25e3,0x0fc19dc68b8cd5b5,0x240ca1cc77ac9c65,
0x2de92c6f592b0275,0x4a7484aa6ea6e483,0x5cb0a9dcbd41fbd4,0x76f988da831153b5,
0x983e5152ee66dfab,0xa831c66d2db43210,0xb00327c898fb213f,0xbf597fc7beef0ee4,
0xc6e00bf33da88fc2,0xd5a79147930aa725,0x06ca6351e003826f,0x142929670a0e6e70,
0x27b70a8546d22ffc,0x2e1b21385c26c926,0x4d2c6dfc5ac42aed,0x53380d139d95b3df,
0x650a73548baf63de,0x766a0abb3c77b2a8,0x81c2c92e47edaee6,0x92722c851482353b,
0xa2bfe8a14cf10364,0xa81a664bbc423001,0xc24b8b70d0f89791,0xc76c51a30654be30,
0xd192e819d6ef5218,0xd69906245565a910,0xf40e35855771202a,0x106aa07032bbd1b8,
0x19a4c116b8d2d0c8,0x1e376c085141ab53,0x2748774cdf8eeb99,0x34b0bcb5e19b48a8,
0x391c0cb3c5c95a63,0x4ed8aa4ae3418acb,0x5b9cca4f7763e373,0x682e6ff3d6b2b8a3,
0x748f82ee5defb2fc,0x78a5636f43172f60,0x84c87814a1f0ab72,0x8cc702081a6439ec,
0x90befffa23631e28,0xa4506cebde82bde9,0xbef9a3f7b2c67915,0xc67178f2e372532b,
0xca273eceea26619c,0xd186b8c721c0c207,0xeada7dd6cde0eb1e,0xf57d4f7fee6ed178,
0x06f067aa72176fba,0x0a637dc5a2c898a6,0x113f9804bef90dae,0x1b710b35131c471b,
0x28db77f523047d84,0x32caab7b40c72493,0x3c9ebe0a15c9bebc,0x431d67c49c100d4c,
0x4cc5d4becb3e42b6,0x597f299cfc657e2a,0x5fcb6fab3ad6faec,0x6c44198c4a475817};
ulong ChuRot(const ulong x,const int n){return (x>>n)|(x<<(64-n));}
bool ChuHash(uchar &out[],const uchar &msg[],const int n){if(n<0||n>111)return false;uchar block[128];for(int i=0;i<128;i++)block[i]=0;for(int i=0;i<n;i++)block[i]=msg[i];block[n]=128;block[126]=(uchar)((n*8)>>8);block[127]=(uchar)(n*8);ulong z[8]={0x6a09e667f3bcc908,0xbb67ae8584caa73b,0x3c6ef372fe94f82b,0xa54ff53a5f1d36f1,0x510e527fade682d1,0x9b05688c2b3e6c1f,0x1f83d9abfb41bd6b,0x5be0cd19137e2179};ulong a[8],b[8],w[16];for(int i=0;i<8;i++)a[i]=z[i];for(int i=0;i<16;i++){w[i]=0;for(int j=0;j<8;j++)w[i]=(w[i]<<8)|block[8*i+j];}for(int i=0;i<80;i++){for(int j=0;j<8;j++)b[j]=a[j];ulong e=a[4],f=a[5],g=a[6],v=a[0];ulong t=a[7]+(ChuRot(e,14)^ChuRot(e,18)^ChuRot(e,41))+((e&f)^(~e&g))+CHU_K[i]+w[i%16];b[7]=t+(ChuRot(v,28)^ChuRot(v,34)^ChuRot(v,39))+((v&a[1])^(v&a[2])^(a[1]&a[2]));b[3]+=t;for(int j=0;j<8;j++)a[(j+1)%8]=b[j];if(i%16==15)for(int j=0;j<16;j++){ulong x=w[(j+1)%16],y=w[(j+14)%16];w[j]+=w[(j+9)%16]+(ChuRot(x,1)^ChuRot(x,8)^(x>>7))+(ChuRot(y,19)^ChuRot(y,61)^(y>>6));}}for(int i=0;i<8;i++){ulong v=a[i]+z[i];for(int j=7;j>=0;j--){out[8*i+j]=(uchar)v;v>>=8;}}return true;}
// Caller supplies exactly 32-byte public key, 64-byte signature and n-byte message.
bool ChuEdVerify(const uchar &key[],const uchar &sig[],const uchar &msg[],const int n){if(n<0||n>47)return false;uchar s[32],r[32],h[64],m[111],computed[32];for(int i=0;i<32;i++){r[i]=sig[i];s[i]=sig[32+i];m[i]=r[i];m[32+i]=key[i];}if(!ChuCanonicalScalar(s))return false;ChuPoint p,q,rpoint;if(!ChuUnpackNeg(q,key)||!ChuPrimeOrder(q)||!ChuUnpackNeg(rpoint,r)||!ChuPrimeOrder(rpoint))return false;for(int i=0;i<n;i++)m[64+i]=msg[i];if(!ChuHash(h,m,64+n))return false;ChuReduce(h);ChuScalar(p,q,h);ChuBase(q,s);ChuPointAdd(p,q);ChuPointPack(computed,p);return ChuEq32(computed,r);}
#endif
