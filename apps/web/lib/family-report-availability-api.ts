import 'server-only';

import {response} from './api';
import {parseReportAvailabilityWire,REPORT_AVAILABILITY_MAX_BYTES,reportAvailabilityApiPath,type ReportAvailabilityScope} from './family-report-availability-contracts';

export async function checkExactReportAvailability(token:string,scope:ReportAvailabilityScope){
  const result=await response(reportAvailabilityApiPath(scope),token);
  const reader=result.body?.getReader();
  if(!reader)throw Error('Invalid report availability response.');
  try{
    if(!result.headers.get('cache-control')?.split(',').some(item=>item.trim().toLowerCase()==='no-store')||
        result.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase()!=='application/json')
      throw Error('Invalid report availability response.');
    let length=0,text='';
    const decoder=new TextDecoder('utf-8',{fatal:true});
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      length+=value.byteLength;
      if(length>REPORT_AVAILABILITY_MAX_BYTES)throw Error('Invalid report availability response.');
      text+=decoder.decode(value,{stream:true});
    }
    return parseReportAvailabilityWire(text+decoder.decode());
  }finally{await reader.cancel().catch(()=>{});reader.releaseLock();}
}
