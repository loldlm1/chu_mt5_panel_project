#ifndef CSM_LIVE_INVENTORY
#define CSM_LIVE_INVENTORY
bool DistinctTickets(const ulong &values[],const int count)
{
   if(count<2)return count==0 || values[0]!=0;
   ulong sorted[];
   if(ArrayCopy(sorted,values,0,0,count)!=count || !ArraySort(sorted) || !sorted[0])return false;
   for(int i=1;i<count;i++)if(sorted[i-1]==sorted[i])return false;
   return true;
}
// Keep the index order for an independent membership check. Tickets and
// stable identifiers are separate namespaces. An order can share a number
// with its position, but neither list can contain a repeated member.
struct LiveInventory
{
   ulong positions[],identifiers[],orders[];
   bool Start(const int np,const int no)
   {
      if(GetLastError()!=0 || np<0 || no<0)return false;
      return ArrayResize(positions,np)==np && ArrayResize(identifiers,np)==np && ArrayResize(orders,no)==no;
   }
   bool Position(const int i,const ulong ticket,const ulong identifier)
   {
      if(GetLastError()!=0 || !ticket || !identifier)return false;
      positions[i]=ticket;identifiers[i]=identifier;
      return true;
   }
   bool Order(const int i,const ulong ticket)
   {
      if(GetLastError()!=0 || !ticket)return false;
      orders[i]=ticket;
      return true;
   }
   bool Complete(const int np,const int no)
   {
      return GetLastError()==0 && np==ArraySize(positions) && no==ArraySize(orders) &&
         DistinctTickets(positions,np) && DistinctTickets(identifiers,np) && DistinctTickets(orders,no);
   }
};
#endif
