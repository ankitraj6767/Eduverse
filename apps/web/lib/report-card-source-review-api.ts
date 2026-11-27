import 'server-only';

import {response} from './api';
import {releasedReportSources,reportSourceProof,reportSourcesMatchRelease,type ReportSourceProof} from './report-card-source-review-contracts';

export async function getReleasedReportSources(token:string,raw:ReportSourceProof){
  const {schoolId,yearId,termId,studentId,version}=reportSourceProof.parse(raw);
  const exact='/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/terms/'+termId+'/students/'+studentId+'/report-card/source-review?'
    +new URLSearchParams({version:String(version)});
  const value=releasedReportSources.parse(await(await response(exact,token)).json());
  if(!reportSourcesMatchRelease(value,version))throw Error('Unexpected released report source review version.');
  return value;
}
