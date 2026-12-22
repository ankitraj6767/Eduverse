const privateCache=new Set(['no-store','private','no-cache','max-age=0','must-revalidate']);
export const invalid=()=>new Error('Unverified private withdrawal response');
export function privateHeaders(result:Response,status:readonly number[]){
  const directives=result.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase())??[];
  const distinct=new Set(directives);
  const age=result.headers.get('age');
  if(!status.includes(result.status)||result.redirected||result.headers.has('content-range')||
    !distinct.has('no-store')||distinct.size!==directives.length||directives.some(value=>!privateCache.has(value))||
    (age!==null&&age!=='0')){
    void result.body?.cancel().catch(()=>{});
    throw invalid();
  }
}
export async function readWithdrawalPrivateJson(result:Response,status:readonly number[]=[200],max=4096):Promise<unknown>{
  privateHeaders(result,status);
  const mime=result.headers.get('content-type')?.trim()??'',length=result.headers.get('content-length');
  const encoding=result.headers.get('content-encoding')?.trim().toLowerCase(),identity=!encoding||encoding==='identity';
  if(!/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime)||
    (length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>max))||!result.body){
    void result.body?.cancel().catch(()=>{});throw invalid();
  }
  const reader=result.body.getReader(),bytes=new Uint8Array(max);
  let offset=0;
  try{
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      if(value.byteLength>max-offset)throw invalid();
      bytes.set(value,offset);offset+=value.byteLength;
    }
    if(identity&&length!==null&&offset!==Number(length))throw invalid();
    const raw=new TextDecoder('utf-8',{fatal:true,ignoreBOM:true}).decode(bytes.subarray(0,offset));
    const parsed:unknown=JSON.parse(raw);
    const objects:Set<string>[]=[],property=/\s*:/y;
    for(const token of raw.matchAll(/"(?:[^"\\]|\\.)*"|[{}]/gs)){
      if(token[0]==='{'){objects.push(new Set());continue;}
      if(token[0]==='}'){objects.pop();continue;}
      property.lastIndex=token.index+token[0].length;
      if(!property.test(raw))continue;
      const field:string=JSON.parse(token[0]),known=objects.at(-1);
      if(!known||known.has(field))throw invalid();
      // JSON.parse would accept a numeric revision encoded 1.0 or 1e0;
      // exact server contract uses a canonical positive integer.
      if((field==='revision')&&!/^\s*:\s*[1-9][0-9]{0,15}(?=\s*[,}])/.test(raw.slice(token.index+token[0].length)))throw invalid();
      known.add(field);
    }
    return parsed;
  }finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}

/** Only exact private no-store 404 is an absent authored view. Ignore its
 * problem body rather than treating it as a successful JSON projection. */
export function verifyWithdrawalMissing(result:Response){
  privateHeaders(result,[404]);
  const length=result.headers.get('content-length');
  void result.body?.cancel().catch(()=>{});
  if(length!==null&&(!/^\d{1,6}$/.test(length)||Number(length)>4096))throw invalid();
}
/** Native probe does not reserve authority across its network wait. */
export async function proveWithdrawalAvailability(
  membership:()=>Promise<unknown>,probe:()=>Promise<void>,
){
  if(!await membership())return false;
  await probe();
  return Boolean(await membership());
}
