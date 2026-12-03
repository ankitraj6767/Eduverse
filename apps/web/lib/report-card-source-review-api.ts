import 'server-only';

import {response} from './api';
import {parseReleasedReportSources,releasedReportSourceQueryParams,reportSourceProof,type ReportSourceProof} from './report-card-source-review-contracts';

export class IncompleteReportSourceReview extends Error {
  constructor() { super('Incomplete released report source response'); }
}

export async function getReleasedReportSources(token:string,raw:ReportSourceProof,compareAttendance=false){
  const {schoolId,yearId,termId,studentId,version}=reportSourceProof.parse(raw);
  const exact='/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/terms/'+termId+'/students/'+studentId+'/report-card/source-review?'
    +releasedReportSourceQueryParams(version,compareAttendance);
  const result=await response(exact,token);
  // A valid-looking marker is not evidence if the exact source response is incomplete.
  if(result.status!==200||result.headers.has('content-range')){
    void result.body?.cancel().catch(()=>{});
    throw new IncompleteReportSourceReview();
  }
  return parseReleasedReportSources(await result.json(),version,compareAttendance);
}
