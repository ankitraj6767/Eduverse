const id=/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/;
const directoryCursor=/^[A-Za-z0-9._-]{0,40}$/;
const dateText=/^\d{4}-\d{2}-\d{2}$/;
const MAX_PLACEMENTS=100; // The existing scoped native list's hard limit.
const MAX_WIRE_BYTES=262_144;
type Placement={
  yearId:string;yearLabel:string;startsOn:string;endsOn:string;
  classId:string;classLabel:string;section:string;
};
type PlacementHistory={items:Placement[];mayHaveOlderRows:boolean};

export function canReadRecordedPlacementHistory(permissions:readonly string[]) {
  return permissions.includes('academics.read')&&permissions.includes('students.read');
}
function exactId(value:unknown):value is string {
  return typeof value==='string'&&id.test(value);
}
function ids(school:string,student:string){
  if(!exactId(school)||!exactId(student))throw new Error('Invalid placement history selector');
}
export function recordedPlacementHistoryPath(school:string,student:string,from=''){
  ids(school,student);
  if(!directoryCursor.test(from))throw new Error('Invalid student directory cursor');
  return '/workspace/'+school+'/students/'+student+'/placements'+(from?'?'+new URLSearchParams({from}):'');
}
export function recordedPlacementHistoryApiPath(school:string,student:string){
  ids(school,student);
  return '/api/v1/schools/'+school+'/students/'+student+'/placements';
}
export function recordedPlacementRosterPath(school:string,yearId:string,classId:string){
  ids(school,yearId);
  if(!exactId(classId))throw new Error('Invalid placement class selector');
  return '/workspace/'+school+'/academics?'+new URLSearchParams({year:yearId,class:classId});
}
function day(value:unknown):value is string{
  if(typeof value!=='string'||!dateText.test(value)||value<'1900-01-01')return false;
  const parsed=new Date(value+'T00:00:00.000Z');
  return Number.isFinite(parsed.getTime())&&parsed.toISOString().slice(0,10)===value;
}
function label(value:unknown,max:number):value is string{
  return typeof value==='string'&&value.trim().length>0&&[...value].length<=max;
}
function decode(body:unknown):PlacementHistory|null{
  if(!Array.isArray(body)||body.length>MAX_PLACEMENTS)return null;
  const items:Placement[]=[];
  const years=new Set<string>();
  let prior:Placement|undefined;
  for(const row of body){
    if(!row||typeof row!=='object'||Array.isArray(row))return null;
    const {yearId,yearLabel,startsOn,endsOn,classId,classLabel,section}=row as Record<string,unknown>;
    if(!exactId(yearId)||!exactId(classId)||!label(yearLabel,100)||!label(classLabel,100)||!label(section,80)||
      !day(startsOn)||!day(endsOn)||startsOn>endsOn||years.has(yearId))return null;
    // Native sorts by descending year start and then ascending UUID. Do not sort a mismatched reply into an apparently valid history.
    if(prior&&(startsOn>prior.startsOn||startsOn===prior.startsOn&&yearId<=prior.yearId))return null;
    prior={yearId,yearLabel,startsOn,endsOn,classId,classLabel,section};
    years.add(yearId);
    items.push(prior);
  }
  return {items,mayHaveOlderRows:items.length===MAX_PLACEMENTS};
}

export async function readRecordedPlacementHistory(response:Response):Promise<PlacementHistory|null>{
  if(!response.body)return null;
  if(response.status!==200||response.headers.has('Content-Range')||
    response.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
    void response.body.cancel().catch(()=>{});
    return null;
  }
  const reader=response.body.getReader();
  const utf8=new TextDecoder('utf-8',{fatal:true});
  let size=0,text='';
  try{
    while(true){
      const {done,value}=await reader.read();
      if(done)break;
      size+=value.byteLength;
      if(size>MAX_WIRE_BYTES)return null;
      text+=utf8.decode(value,{stream:true});
    }
    return decode(JSON.parse(text+utf8.decode()));
  }catch{return null;}
  finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
