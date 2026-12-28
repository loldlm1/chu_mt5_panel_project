#ifndef CSM_GUARDIAN_AMOUNT
#define CSM_GUARDIAN_AMOUNT

// Keep decimal amounts through additions and subtractions. A v1 reference
// and rate can each have eight decimal places, plus two for division by 100.
// Separate the whole part so 12-digit balances still fit. Even a full
// history of 20,000 deals with four components each fits in a signed long.
#define GUARDIAN_SCALE 1000000000000000000
long GuardianCommonFactor(long a,long b)
{
   while(b>0){long r=a%b;a=b;b=r;}
   return a;
}
struct GuardianAmount
{
   long whole,fraction;
   // Keep the remaining fraction of a unit after division. Three
   // one-third allocations must still make one charge.
   long remainder,denominator;

   void AddParts(const long units,const long digits)
   {
      whole+=units;fraction+=digits;
      whole+=fraction/GUARDIAN_SCALE;
      fraction%=GUARDIAN_SCALE;
      if(fraction<0){whole--;fraction+=GUARDIAN_SCALE;}
   }
   bool AddAmount(const GuardianAmount &other)
   {
      if(other.remainder>0)
      {
         if(remainder==0){remainder=other.remainder;denominator=other.denominator;}
         else
         {
            long common=GuardianCommonFactor(denominator,other.denominator);
            long scale=other.denominator/common;
            if(denominator>LONG_MAX/2/scale)return false;
            remainder=remainder*scale+other.remainder*(denominator/common);
            denominator*=scale;
            if(remainder>=denominator){AddParts(0,1);remainder-=denominator;}
            common=GuardianCommonFactor(remainder,denominator);
            remainder/=common;denominator/=common;
         }
      }
      AddParts(other.whole,other.fraction);
      return true;
   }
   // Only unallocated history and balance amounts are subtracted.
   void Subtract(const GuardianAmount &other)
   {
      AddParts(-other.whole,-other.fraction);
   }
   bool Add(const double value)
   {
      if(!MathIsValidNumber(value) || MathAbs(value)>=1000000000000.0)return false;
      if(value==0)return true;
      // Use the eight-place path only for an exact round trip. Keep finer
      // broker values when representable. Never round an excess into a tie.
      double ticks=MathRound(value*100000000.0);
      if(MathAbs(ticks)<9007199254740992.0 && ticks/100000000.0==value)
      {
         AddParts((long)ticks/100000000,((long)ticks%100000000)*10000000000);
         return true;
      }
      double magnitude=MathAbs(value);
      for(int places=8;places<=16;places++)
      {
         string text=DoubleToString(magnitude,places);
         if(StringToDouble(text)!=magnitude)continue;
         int point=StringFind(text,".");
         if(point<1)return false;
         long sign=value<0?-1:1;
         AddParts(sign*StringToInteger(StringSubstr(text,0,point)),
                  sign*StringToInteger(StringSubstr(StringSubstr(text,point+1)+"0000000000",0,18)));
         return true;
      }
      double digits=MathRound(value*GUARDIAN_SCALE);
      if(magnitude>=1 || digits/GUARDIAN_SCALE!=value)return false;
      AddParts(0,(long)digits);
      return true;
   }
   int Compare(const GuardianAmount &other) const
   {
      if(whole!=other.whole)return whole>other.whole?1:-1;
      if(fraction!=other.fraction)return fraction>other.fraction?1:-1;
      // Compare reciprocals successively to avoid overflow in a cross product.
      long a=remainder,b=denominator,c=other.remainder,d=other.denominator;
      int sign=1;
      while(a>0 && c>0)
      {
         if(b/a!=d/c)return b/a<d/c?sign:-sign;
         long left=b%a,right=d%c;
         b=a;a=left;d=c;c=right;sign=-sign;
      }
      return a==c?0:a>c?sign:-sign;
   }
   void Raise(const GuardianAmount &other)
   {
      if(Compare(other)>=0)return;
      whole=other.whole;fraction=other.fraction;
      remainder=other.remainder;denominator=other.denominator;
   }
   bool Positive() const
   {
      return whole>0 || (whole==0 && (fraction>0 || remainder>0));
   }
   // Long division of amount * part / basis, one decimal digit at a
   // time. Each step is less than 19 * basis. Rates on v1 references
   // divide exactly. An allocated charge can have a recurring fraction.
   bool Scale(const long part,const long basis)
   {
      if(whole<0 || remainder>0 || part<=0 || part>basis || basis>LONG_MAX/20)return false;
      if(part==basis)return true;
      string text=IntegerToString(whole)+IntegerToString(fraction,18,'0');
      long units=0,digits=0;
      for(int i=0;i<StringLen(text);i++)
      {
         long next=remainder*10+(StringGetCharacter(text,i)-48)*part;
         if(i<StringLen(text)-18)units=units*10+next/basis;
         else digits=digits*10+next/basis;
         remainder=next%basis;
      }
      if(remainder>0)
      {
         long common=GuardianCommonFactor(remainder,basis);
         denominator=basis/common;remainder/=common;
      }
      whole=0;fraction=0;
      AddParts(units,digits);
      return true;
   }
   // Broker estimates and existing reservation records still use doubles.
   double Value() const
   {
      if(fraction==0 && remainder==0)return (double)whole;
      long units=whole<0?-(whole+1):whole;
      long digits=whole<0?GUARDIAN_SCALE-fraction:fraction;
      double result=StringToDouble((whole<0?"-":"")+IntegerToString(units)+"."+IntegerToString(digits,18,'0'));
      return remainder==0?result:result+((double)remainder/denominator)/GUARDIAN_SCALE;
   }
   // Only the v1 event rounds. A comparison never uses the rounded text.
   string Wire() const
   {
      if(whole<0)return "null";
      long units=whole,digits=(fraction+5000000000)/10000000000;
      if(digits==100000000){units++;digits=0;}
      if(units>=1000000000000)return "null";
      return "\""+IntegerToString(units)+"."+IntegerToString(digits,8,'0')+"\"";
   }
};
#endif
