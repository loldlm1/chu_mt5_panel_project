#ifndef CSM_GUARDIAN_RULES
#define CSM_GUARDIAN_RULES
#include "JournalWire.mqh"
#include "GuardianAmount.mqh"
// Pure v1 decision over observed projections. This module never executes or queries the broker.
struct GuardianFact
{
   string id;
   bool actualKnown,projectedKnown,referenceKnown,reviewKnown,reviewSatisfied;
   GuardianAmount actual,projected,reference;
};
// Split complete JSON array elements, retaining nested arrays/objects and strings.
// A malformed array is not an empty rule set.
bool GuardianArray(const string json,string &items[])
{
   ArrayResize(items,0);
   string s=JournalCompact(json);int n=StringLen(s);
   if(n<2 || StringGetCharacter(s,0)!=91 || StringGetCharacter(s,n-1)!=93) return false;
   if(n==2) return true;
   int start=1;bool quoted=false,escaped=false;string stack="";
   for(int i=1;i<n;i++)
   {
      ushort ch=StringGetCharacter(s,i);
      if(quoted){if(escaped) escaped=false;else if(ch==92) escaped=true;else if(ch==34) quoted=false;continue;}
      if(ch==34){quoted=true;continue;}
      if(ch==123 || ch==91){stack+=ShortToString(ch);continue;}
      if((ch==125 || ch==93) && StringLen(stack)>0)
      {
         int last=StringLen(stack)-1;ushort open=StringGetCharacter(stack,last);
         if((ch==125 && open!=123)||(ch==93 && open!=91)) return false;
         stack=StringSubstr(stack,0,last);continue;
      }
      if(StringLen(stack)==0 && (ch==44 || ch==93))
      {
         if(i==start || (ch==93 && i!=n-1) || ArraySize(items)>=512) return false;
         int count=ArraySize(items);if(ArrayResize(items,count+1)!=count+1) return false;
         items[count]=StringSubstr(s,start,i-start);start=i+1;
         if(ch==93) return true;
      }
      else if(ch==125 || ch==93) return false;
   }
   return false;
}
bool GuardianDecimal(const string json,double &value)
{
   string s=JournalPlain(json);int n=StringLen(s);value=0;
   if(n<1 || n>22) return false;
   int whole=0,frac=0;bool dot=false;
   for(int i=0;i<n;i++)
   {
      ushort ch=StringGetCharacter(s,i);
      if(ch==46 && !dot && whole>0){dot=true;continue;}
      if(ch<48 || ch>57) return false;
      if(dot) frac++;else whole++;
   }
   if(whole<1 || whole>12 || frac>8 || (dot && frac==0)) return false;
   value=StringToDouble(s);return MathIsValidNumber(value) && value>=0;
}
// Keep all 12 + 8 digits of a validated v1 limit even when two adjacent
// decimal values would map to the same double.
bool GuardianExact(const string json,GuardianAmount &amount)
{
   double checked=0;
   if(!GuardianDecimal(json,checked))return false;
   ZeroMemory(amount);
   string text=JournalPlain(json);
   int point=StringFind(text,".");
   amount.whole=StringToInteger(point<0?text:StringSubstr(text,0,point));
   amount.fraction=point<0?0:StringToInteger(StringSubstr(StringSubstr(text,point+1)+"00000000",0,8))*10000000000;
   return true;
}
bool GuardianLimit(const string rule,const GuardianFact &fact,GuardianAmount &limit)
{
   if(!GuardianExact(JournalField(rule,"limit"),limit) || !limit.Positive())return false;
   if(JournalPlain(JournalField(rule,"unit"))!="percent")return true;
   if(limit.whole>100 || (limit.whole==100 && limit.fraction>0))return false;
   GuardianAmount reference={};
   string basis=JournalPlain(JournalField(rule,"reference"));
   if(basis=="fixed")
   {
      if(!GuardianExact(JournalField(rule,"reference_amount"),reference))return false;
   }
   else if(basis=="day_balance" && fact.referenceKnown)reference=fact.reference;
   else return false;
   if(!reference.Positive() || reference.whole>=1000000000000)return false;

   // One hundred percent in the grant's eight-place units is 10^10.
   long rate=limit.whole*100000000+limit.fraction/10000000000;
   limit=reference;
   return limit.Scale(rate,10000000000);
}
int GuardianFindFact(const string id,const GuardianFact &facts[])
{
   int found=-1;
   for(int i=0;i<ArraySize(facts);i++) if(facts[i].id==id){if(found>=0)return -1;found=i;}
   return found;
}
string GuardianEvaluateDetailed(const string json,const GuardianFact &facts[],const bool reliable,const bool stopValid,const string symbol,
                               string &observedLimit,string &observedValue)
{
   observedLimit="null";observedValue="null";
   if(!reliable) return "unknown";
   if(!stopValid) return "stop";
   string rules[],seen="|";
   if(!GuardianArray(json,rules)) return "unknown";
   for(int i=0;i<ArraySize(rules);i++)
   {
      string rule=rules[i],id=JournalPlain(JournalField(rule,"id")),code=JournalPlain(JournalField(rule,"code"));
      if(id=="" || StringFind(id,"|")>=0 || StringFind(seen,"|"+id+"|")>=0) return "unknown";
      seen+=id+"|";
      int f=GuardianFindFact(id,facts);
      if(code=="symbol")
      {
         string symbols[];if(!GuardianArray(JournalField(rule,"symbols"),symbols) || ArraySize(symbols)==0) return "unknown";
         bool allowed=false;
         for(int j=0;j<ArraySize(symbols);j++) if(symbols[j]==JournalQuote(symbol)) allowed=true;
         if(!allowed)return "symbol";
         continue;
      }
      if(code=="window" || code=="review" || code=="funding")
      {
         string flag=JournalField(rule,"satisfied");
         if(flag=="false")return code;
         if(flag!="true")return "unknown";
         if(code=="review")
         {
            if(f<0 || !facts[f].reviewKnown)return "unknown";
            if(!facts[f].reviewSatisfied)return code;
         }
         continue;
      }
      if(code!="idea_risk" && code!="account_risk" && code!="daily_loss" && code!="total_loss" && code!="ideas" &&
         code!="stops" && code!="lotage" && code!="idea_lots")return "unknown";
      if(f<0)return "unknown";
      GuardianAmount limit={};
      if(!GuardianLimit(rule,facts[f],limit))return "unknown";
      string unit=JournalPlain(JournalField(rule,"unit"));
      bool count=code=="ideas" || code=="stops",lots=code=="lotage" || code=="idea_lots";
      if(count ? unit!="count" : lots ? unit!="lots" : (unit!="percent" && unit!="account_currency"))return "unknown";
      bool loss=code=="daily_loss" || code=="total_loss";
      if(loss)
      {
         string basis=JournalPlain(JournalField(rule,"basis"));
         if(basis!="realized" && basis!="equity" && basis!="drawdown")return "unknown";
      }
      if(loss || code=="stops")
      {
         if(!facts[f].actualKnown || facts[f].actual.whole<0)return "unknown";
         if(facts[f].actual.Compare(limit)>=0)
         {observedLimit=limit.Wire();observedValue=facts[f].actual.Wire();return code;}
      }
      if(code=="stops")continue;
      if(!facts[f].projectedKnown || facts[f].projected.whole<0)return "unknown";
      if(facts[f].projected.Compare(limit)>0)
      {observedLimit=limit.Wire();observedValue=facts[f].projected.Wire();return code;}
   }
   return "allowed";
}
string GuardianEvaluate(const string json,const GuardianFact &facts[],const bool reliable,const bool stopValid,const string symbol)
{
   string limit,observed;
   return GuardianEvaluateDetailed(json,facts,reliable,stopValid,symbol,limit,observed);
}
#endif
