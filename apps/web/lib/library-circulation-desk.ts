export type LoanDeskFocus='open'|'returned';
export function isLoanDeskFocus(input:unknown):input is LoanDeskFocus{
  return input==='open'||input==='returned';
}
export function loanDeskSearch(after?:string,focus?:LoanDeskFocus){
  const params=new URLSearchParams();
  if(after)params.set('after',after);
  if(focus)params.set('focus',focus);
  return params.size?'?'+params.toString():'';
}
export function loanDeskPage<T extends {id:string;returnedOn:string|null}>(page:readonly T[],limit:number,focus?:LoanDeskFocus){
  const ordinary=page.slice(0,limit);
  const rows=!focus?ordinary:ordinary.filter(({returnedOn})=>focus==='open'?returnedOn===null:returnedOn!==null);
  // Native continuation is from the last ordinary row, even when no rows in this page match.
  return {rows,more:page.length>limit?ordinary.at(-1)?.id:undefined};
}
export class UnverifiedLoanLedger extends Error{
  constructor(){super('Unverified library ledger page');}
}
export async function readWholeLoanLedger(result:Response):Promise<unknown>{
  if(result.status!==200||result.headers.has('Content-Range')||
    result.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedLoanLedger();
  }
  try{return await result.json();}
  catch{throw new UnverifiedLoanLedger();}
}
