import 'server-only';

import {response} from './api';
import {parseReleasedReportSources,releasedReportSourceQueryParams,reportSourceProof,type ReportSourceProof} from './report-card-source-review-contracts';

export async function getReleasedReportSources(token:string,raw:ReportSourceProof,compareAttendance=false){
  const {schoolId,yearId,termId,studentId,version}=reportSourceProof.parse(raw);
  const exact='/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/terms/'+termId+'/students/'+studentId+'/report-card/source-review?'
    +releasedReportSourceQueryParams(version,compareAttendance);
  return parseReleasedReportSources(await(await response(exact,token)).json(),version,compareAttendance);
}
