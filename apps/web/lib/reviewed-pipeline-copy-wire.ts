const MAX_BYTES=32_768;
const acceptedEncoding=new Set(['identity','gzip','br','deflate']);
const privateDirectives=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
function invalid(){return Error('Unverified private pipeline response');}
function privateWire(r:Response,allowed:number[],json:boolean){
  const directives=(r.headers.get('cache-control')??'').split(',').map(v=>v.trim().toLowerCase());
  const mime=r.headers.get('content-type')??'',length=r.headers.get('content-length'),age=r.headers.get('age'),encoding=r.headers.get('content-encoding');
  return allowed.includes(r.status)&&!r.redirected&&!r.headers.has('content-range')&&
    directives.includes('no-store')&&directives.every(v=>privateDirectives.has(v))&&new Set(directives).size===directives.length&&
    (age===null||age==='0')&&(encoding===null||acceptedEncoding.has(encoding.trim().toLowerCase()))&&
    (length===null||(/^(?:0|[1-9][0-9]{0,4})$/.test(length)&&Number(length)<=MAX_BYTES))&&
    (!json||/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime));
}
// Parse once to validate grammar, then scan quoted tokens and braces to reject
// duplicate object property names, including escaped aliases. Nested arrays
// don't alter the object stack; a colon after a valid string token is a key.
export function parseExactPipelineJson(raw:string):unknown{
  const value:unknown=JSON.parse(raw),objects:Set<string>[]=[],property=/\s*:/y;
  for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
    if(token[0]==='{'){objects.push(new Set());continue;}
    if(token[0]==='}'){objects.pop();continue;}
    property.lastIndex=token.index+token[0].length;
    if(!property.test(raw))continue;
    const name:string=JSON.parse(token[0]),fields=objects.at(-1);
    if(!fields||fields.has(name))throw invalid();
    fields.add(name);
  }
  return value;
}
export async function readPipelineCopyPrivateWire(r:Response,allowed:number[],json:boolean){
  if(!privateWire(r,allowed,json)){void r.body?.cancel().catch(()=>{});throw invalid();}
  const reader=r.body?.getReader(),length=r.headers.get('content-length');
  // Fetch supplies decoded bytes. An encoded content-length is not the decoded
  // size; bound the decoded stream regardless and compare only identity framing.
  const encoding=r.headers.get('content-encoding')?.trim().toLowerCase(),identity=!encoding||encoding==='identity';
  if(!reader){
    if(json||(length!==null&&Number(length)!==0))throw invalid();
    return null;
  }
  try{
    const decoder=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});let size=0,text='';
    for(;;){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;
      if(size>MAX_BYTES)throw invalid();
      if(json)text+=decoder.decode(value,{stream:true});}
    if(identity&&length!==null&&Number(length)!==size)throw invalid();
    return json?parseExactPipelineJson(text+decoder.decode()):null;
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
