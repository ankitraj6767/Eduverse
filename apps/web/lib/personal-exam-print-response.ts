/** Private single-result display requires an entire, uncached native release response. */
export class UnverifiedOwnExamPrint extends Error {
  constructor(){super('Cannot verify the current own released exam result');}
}
const MAX_PRINT_BYTES=8*1024;
export async function readOwnExamPrintJson(result:Response):Promise<unknown>{
  const reader=result.body?.getReader();
  if(!reader)throw new UnverifiedOwnExamPrint();
  try{
    if(result.status!==200||result.headers.has('content-range')||
      !result.headers.get('cache-control')?.split(',').some(part=>part.trim().toLowerCase()==='no-store')||
      result.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase()!=='application/json')
      throw new UnverifiedOwnExamPrint();
    const decoder=new TextDecoder('utf-8',{fatal:true});
    let total=0,text='';
    for(;;){
      const next=await reader.read();
      if(next.done)break;
      total+=next.value.byteLength;
      if(total>MAX_PRINT_BYTES)throw new UnverifiedOwnExamPrint();
      text+=decoder.decode(next.value,{stream:true});
    }
    return JSON.parse(text+decoder.decode());
  }catch{
    throw new UnverifiedOwnExamPrint();
  }finally{
    await reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
}
