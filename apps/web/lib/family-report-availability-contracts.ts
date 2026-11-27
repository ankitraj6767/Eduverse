import {z} from 'zod';

export const REPORT_AVAILABILITY_MAX_BYTES=8*1024;
const id=z.uuid();
export const reportAvailabilityScope=z.discriminatedUnion('mode',[
  z.strictObject({schoolId:id,mode:z.literal('student')}),
  z.strictObject({schoolId:id,mode:z.literal('children'),child:id}),
]);
const wireId=id.refine(value=>value===value.toLowerCase());
const reference=z.strictObject({
  yearId:wireId,termId:wireId,version:z.number().int().min(1).max(Number.MAX_SAFE_INTEGER),
});
export const reportAvailabilityReferences=z.array(reference).max(20).refine(rows=>
  new Set(rows.map(({yearId,termId})=>yearId+':'+termId)).size===rows.length);
export type ReportAvailabilityScope=z.output<typeof reportAvailabilityScope>;
export type ReportAvailabilityState={kind:'idle'|'available'|'none'|'unavailable'};
export function reportAvailabilityApiPath(raw:ReportAvailabilityScope){
  const selected=reportAvailabilityScope.parse(raw);
  const root='/api/v1/schools/'+selected.schoolId+'/my-report-card-availability';
  return selected.mode==='children'?root+'/children/'+selected.child:root;
}
export function summarizeReportAvailability(raw:unknown):ReportAvailabilityState{
  return {kind:reportAvailabilityReferences.parse(raw).length?'available':'none'};
}

// Exact wire grammar: a bounded array of flat objects, no nested or duplicate members.
export function parseReportAvailabilityWire(raw:string):ReportAvailabilityState{
  if(raw.length>REPORT_AVAILABILITY_MAX_BYTES||new TextEncoder().encode(raw).byteLength>REPORT_AVAILABILITY_MAX_BYTES)
    throw Error('Invalid report availability response.');
  const quoted=/"(?:[^"\\\u0000-\u001f]|\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4}))*"/y;
  const positive=/[1-9][0-9]*/y;
  let at=0;
  const invalid=():never=>{throw Error('Invalid report availability response.');};
  const space=()=>{while(at<raw.length&&(' \t\n\r'.includes(raw[at])))at++;};
  const take=(char:string)=>{space();if(raw[at]!==char)return false;at++;return true;};
  const requireChar=(char:string)=>{if(!take(char))invalid();};
  const token=(pattern:RegExp)=>{
    space();pattern.lastIndex=at;
    const matched=pattern.exec(raw)??invalid();
    at=pattern.lastIndex;
    return matched[0];
  };
  // Only a matched scalar string is decoded, so JSON.parse cannot ever collapse keys.
  const readString=():string=>JSON.parse(token(quoted));
  const rows:Record<string,string|number>[]=[];
  requireChar('[');
  if(!take(']')){
    do{
      if(rows.length>=20)invalid();
      requireChar('{');
      const seen=new Set<string>(), row:Record<string,string|number>={};
      do{
        const name=readString();
        if(seen.has(name))invalid();
        seen.add(name);
        requireChar(':');
        if(name==='yearId'||name==='termId')row[name]=readString();
        else if(name==='version')row.version=Number(token(positive));
        else invalid();
      }while(take(','));
      requireChar('}');
      rows.push(row);
    }while(take(','));
    requireChar(']');
  }
  space();
  if(at!==raw.length)invalid();
  return summarizeReportAvailability(rows);
}
