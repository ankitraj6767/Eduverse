import 'server-only';
import {z} from 'zod';
import {response} from '../../../lib/api';

const maxBytes=512;
const accentColor=/^#[0-9a-fA-F]{6}$/;
const projection=z.strictObject({schoolId:z.uuid(),schemaVersion:z.literal(1),accent:z.string().regex(accentColor)});
// The native response is three flat canonical scalars. Require exactly three
// literal members so JSON.parse cannot hide a duplicate behind a valid value.
const member=String.raw`(?:"schoolId"\s*:\s*"[0-9a-f-]{36}"|"schemaVersion"\s*:\s*1|"accent"\s*:\s*"#[0-9a-fA-F]{6}")`;
const wireShape=new RegExp(String.raw`^\s*\{\s*${member}(?:\s*,\s*${member}){2}\s*\}\s*$`);

async function currentAccent(token:string,schoolId:string){
  const result=await response('/api/v1/schools/'+z.uuid().parse(schoolId)+'/workspace-appearance',token);
  const reader=result.body?.getReader();
  if(!reader)return null;
  try{
    const cache=result.headers.get('cache-control')?.toLowerCase().split(',').map(part=>part.trim())??[];
    if(result.status!==200||result.headers.has('content-range')||!cache.includes('no-store')||!cache.includes('private')||
        result.headers.get('content-type')?.split(';')[0].trim().toLowerCase()!=='application/json')return null;
    const decoder=new TextDecoder('utf-8',{fatal:true});
    let bytes=0,text='';
    for(;;){
      const {value,done}=await reader.read();
      if(done)break;
      bytes+=value.byteLength;
      if(bytes>maxBytes)return null;
      text+=decoder.decode(value,{stream:true});
    }
    text+=decoder.decode();
    if(!wireShape.test(text))return null;
    const data=projection.safeParse(JSON.parse(text));
    return data.success&&data.data.schoolId===schoolId?data.data.accent:null;
  }finally{
    await reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}

export async function SchoolWorkspaceAccent({token,schoolId}:{token:string;schoolId:string}){
  const accent=await currentAccent(token,schoolId).catch(()=>null);
  if(!accent)return null;
  return <svg viewBox="0 0 12 12" width="12" height="12" aria-hidden="true" data-workspace-accent=""
    style={{marginInlineEnd:'.4rem',verticalAlign:'-0.075rem'}}>
    <circle cx="6" cy="6" r="5" fill={accent}/>
  </svg>;
}
