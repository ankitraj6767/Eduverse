const PAGE = 12;
type Context = Readonly<{
  id:string;kind:string;day:string;templateVersion:number;state:'OPEN'|'CLOSED';revision:number;
  items:readonly {code:string;checked:boolean}[];
}>;
export type ChecklistHistoryChange = { revision:number; code:string; checked:boolean };

export class UnverifiedChecklistHistory extends Error {
  constructor(){super('Unverified checklist item history');}
}
const verified = (value:unknown): value is Record<string,unknown> =>
  !!value && typeof value==='object' && !Array.isArray(value);

export async function readWholeChecklistJson(response:Response):Promise<unknown>{
  const mime=response.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
  if(response.status!==200||response.headers.has('content-range')||!response.body||mime!=='application/json'||
      response.headers.get('cache-control')?.trim().toLowerCase()!=='no-store'){
    void response.body?.cancel().catch(()=>{});
    throw new UnverifiedChecklistHistory();
  }
  const reader=response.body.getReader();
  try{
    const decoder=new TextDecoder('utf-8',{fatal:true});
    let count=0,text='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      count+=value.byteLength;
      if(count>12_288)throw new UnverifiedChecklistHistory();
      text+=decoder.decode(value,{stream:true});
    }
    return JSON.parse(text+decoder.decode()) as unknown;
  } catch { throw new UnverifiedChecklistHistory(); }
  finally { await reader.cancel().catch(()=>{});reader.releaseLock(); }
}

export function parseChecklistHistory(value:unknown,day:Context,after?:number):
  {changes:ChecklistHistoryChange[];nextAfter:number|null}{
  if(!verified(value)||Object.keys(value).length!==8||value.id!==day.id||
      value.kind!==day.kind||value.day!==day.day||value.templateVersion!==day.templateVersion||
      value.state!==day.state||value.revision!==day.revision||!Array.isArray(value.changes))
    throw new UnverifiedChecklistHistory();
  const bound=day.revision-(day.state==='CLOSED'?1:0);
  const start=after??1;
  if(!Number.isSafeInteger(start)||start<1||(after!==undefined&&(after<2||after>=bound))||bound<start)
    throw new UnverifiedChecklistHistory();
  const hasNext=bound-start>PAGE;
  const nextAfter=hasNext?start+PAGE:null;
  if(value.changes.length!==Math.min(PAGE,bound-start)||value.nextAfter!==nextAfter)
    throw new UnverifiedChecklistHistory();
  const manifest=new Map(day.items.map(x=>[x.code,x.checked]));
  const latest=new Map<string,boolean>();
  const changes=value.changes.map((entry:unknown,i:number)=>{
    if(!verified(entry)||Object.keys(entry).length!==3||entry.revision!==start+i+1||
        typeof entry.code!=='string'||!manifest.has(entry.code)||typeof entry.checked!=='boolean')
      throw new UnverifiedChecklistHistory();
    latest.set(entry.code,entry.checked);
    return {revision:start+i+1,code:entry.code,checked:entry.checked};
  });
  if(!hasNext&&[...latest].some(([code,checked])=>manifest.get(code)!==checked))
    throw new UnverifiedChecklistHistory();
  return {changes,nextAfter};
}
