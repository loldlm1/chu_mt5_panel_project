#ifndef CSM_GUARDIAN_RULES
#define CSM_GUARDIAN_RULES
#include "JournalWire.mqh"
// Pure v1 decision over observed projections. This module never executes or queries the broker.
struct GuardianFact
{
   string id;
   bool actualKnown,projectedKnown,referenceKnown,reviewKnown,reviewSatisfied;
   double actual,projected,reference;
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
bool GuardianKnown(const bool known,const double number)
{return known && MathIsValidNumber(number) && number>=0;}
int GuardianFindFact(const string id,const GuardianFact &facts[])
{
   int found=-1;
   for(int i=0;i<ArraySize(facts);i++) if(facts[i].id==id){if(found>=0)return -1;found=i;}
   return found;
}
string GuardianEvaluateDetailed(const string json,const GuardianFact &facts[],const bool reliable,const bool stopValid,const string symbol,
                               double &observedLimit,double &observedValue)
{
   observedLimit=-1;observedValue=-1;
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
      double limit=0,reference=0,actual=facts[f].actual,projected=facts[f].projected;
      if(!GuardianDecimal(JournalField(rule,"limit"),limit) || limit<=0)return "unknown";
      string unit=JournalPlain(JournalField(rule,"unit"));
      bool count=code=="ideas" || code=="stops",lots=code=="lotage" || code=="idea_lots";
      if(count ? unit!="count" : lots ? unit!="lots" : (unit!="percent" && unit!="account_currency"))return "unknown";
      if(unit=="percent")
      {
         string basis=JournalPlain(JournalField(rule,"reference"));
         if(basis=="fixed") {if(!GuardianDecimal(JournalField(rule,"reference_amount"),reference))return "unknown";}
         else if(basis=="day_balance" && GuardianKnown(facts[f].referenceKnown,facts[f].reference))reference=facts[f].reference;
         else return "unknown";
         if(reference<=0 || limit>100)return "unknown";
         limit=limit*reference/100;
      }
      if(!MathIsValidNumber(limit) || limit<=0)return "unknown";
      bool loss=code=="daily_loss" || code=="total_loss";
      if(loss)
      {
         string basis=JournalPlain(JournalField(rule,"basis"));
         if(basis!="realized" && basis!="equity" && basis!="drawdown")return "unknown";
      }
      if(loss || code=="stops")
      {
         if(!GuardianKnown(facts[f].actualKnown,actual))return "unknown";
         if(actual>=limit){observedLimit=limit;observedValue=actual;return code;}
      }
      if(code=="stops")continue;
      if(!GuardianKnown(facts[f].projectedKnown,projected))return "unknown";
      if(projected>limit){observedLimit=limit;observedValue=projected;return code;}
   }
   return "allowed";
}
string GuardianEvaluate(const string json,const GuardianFact &facts[],const bool reliable,const bool stopValid,const string symbol)
{
   double limit=-1,observed=-1;
   return GuardianEvaluateDetailed(json,facts,reliable,stopValid,symbol,limit,observed);
}
#endif
