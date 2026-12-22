import 'server-only';
import {ApiError,response} from './api';
import {configurationComparison,configurationComparisonId,configurationComparisonScope,configurationYearOptions,matchesConfigurationComparison,
  type ConfigurationComparisonScope} from './academic-configuration-comparison-contracts';

export class IncompleteConfigurationComparison extends ApiError {
  constructor(){super(502);}
}
const limit=2_000_000;
async function privateJson(reply:Response,strict:boolean):Promise<unknown>{
  const failure=()=>new IncompleteConfigurationComparison();
  const directives=(reply.headers.get('cache-control')??'').toLowerCase().split(',').map(part=>part.trim());
  const allowed=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
  const privateCache=strict?directives.length===1&&directives[0]==='no-store':
    directives.includes('no-store')&&directives.every(part=>allowed.has(part))&&new Set(directives).size===directives.length;
  const length=reply.headers.get('content-length'),encoding=reply.headers.get('content-encoding')?.trim().toLowerCase();
  const plain=!encoding||encoding==='identity';
  if(reply.status!==200||reply.redirected||reply.headers.has('content-range')||!privateCache||
    !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test((reply.headers.get('content-type')??'').trim())||
    (length!==null&&(!/^\d{1,7}$/.test(length)||Number(length)>limit))||!reply.body){
    void reply.body?.cancel().catch(()=>{});
    throw failure();
  }
  const bytes=new Uint8Array(limit),reader=reply.body.getReader();
  let offset=0;
  try{
    while(true){
      const part=await reader.read();
      if(part.done)break;
      if(part.value.length>limit-offset){void reader.cancel().catch(()=>{});throw failure();}
      bytes.set(part.value,offset);offset+=part.value.length;
    }
    if(length!==null&&plain&&offset!==Number(length))throw failure();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const value:unknown=JSON.parse(raw);
    // Reject duplicated keys, including escaped property names. JSON.parse has
    // already validated grammar; a quoted string token is never a brace token.
    const objects:Set<string>[]=[],isProperty=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      isProperty.lastIndex=token.index+token[0].length;
      if(!isProperty.test(raw))continue;
      const name:string=JSON.parse(token[0]),fields=objects.at(-1);
      if(!fields||fields.has(name))throw failure();
      fields.add(name);
    }
    return value;
  }catch{throw failure();}finally{reader.releaseLock();}
}
const base=(scope:{school:string})=>'/api/v1/schools/'+scope.school+'/academic-years';
export async function readConfigurationYearOptions(token:string,school:string){
  const pathSchool=configurationComparisonId.parse(school);
  const result=configurationYearOptions.safeParse(await privateJson(await response(base({school:pathSchool}),token),false));
  if(!result.success)throw new IncompleteConfigurationComparison();
  return result.data;
}
export async function readAcademicConfigurationComparison(token:string,raw:ConfigurationComparisonScope){
  const scope=configurationComparisonScope.parse(raw);
  const path=base(scope)+'/'+scope.sourceYearId+'/configuration-comparison?'+new URLSearchParams({targetYearId:scope.targetYearId});
  const result=configurationComparison.safeParse(await privateJson(await response(path,token),true));
  if(!result.success||!matchesConfigurationComparison(scope,result.data))throw new IncompleteConfigurationComparison();
  return result.data;
}
