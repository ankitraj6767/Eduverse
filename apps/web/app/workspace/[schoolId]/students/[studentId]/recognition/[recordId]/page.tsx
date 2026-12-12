import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../lib/api';
import {IncompleteRecognitionActions,IncompleteRecognitionDetail,readExactRecognition,readRecognitionActions} from '../../../../../../../lib/staff-recognition-api';
import {recognitionId,recognitionKindLabel,recognitionScope,recognitionStateLabel,recognitionTransitions,staffRecognitionPath}
  from '../../../../../../../lib/staff-recognition-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {staffRecognitionAccess} from '../access';
import {RecognitionStateForm} from '../forms';

export const metadata:Metadata={title:'Exact positive recognition',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactRecognition({params,searchParams}:{
  params:Promise<{schoolId:string;studentId:string;recordId:string}>;searchParams:Promise<{after?:string|string[]}>}){
  const raw=await params,scope=recognitionScope.safeParse(raw),record=recognitionId.safeParse(raw.recordId);
  const after=recognitionId.optional().safeParse((await searchParams).after);
  if(!scope.success||!record.success)notFound();
  const {school,token,grants}=await staffRecognitionAccess(scope.data.schoolId,'canRead');
  // This is only a list return, not part of this record's selector or authority.
  const listAfter=after.success&&after.data&&after.data<record.data?after.data:undefined;
  const row=await academicView(readExactRecognition(token,scope.data,record.data)).catch<null>((error:unknown)=>{
    if(error instanceof IncompleteRecognitionDetail||(error instanceof ApiError&&[502,503,504].includes(error.status))||
      (error instanceof DOMException&&error.name==='TimeoutError'))return null;
    throw error;
  });
  if(row===null)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Exact positive recognition" caption="Positive achievements">
    <p role="alert">This exact recognition could not be verified. No recognition details or review options are shown.</p>
    <p><a href={staffRecognitionPath(scope.data,record.data,listAfter)}>Check this recognition again</a></p>
    <p><a href={staffRecognitionPath(scope.data,undefined,listAfter)}>Back to this student's recognition</a></p>
  </HomeworkFrame>;
  const terminal=row.state==='WITHDRAWN'||row.state==='DECLINED';
  const unverified=Symbol('unverified recognition review options');
  const actions=!terminal&&(grants.canReview||grants.canPublish)?
    await academicView(readRecognitionActions(token,scope.data,record.data)).catch<typeof unverified>((error:unknown)=>{
      if(error instanceof IncompleteRecognitionActions||(error instanceof ApiError&&[502,503,504].includes(error.status))||
        (error instanceof DOMException&&error.name==='TimeoutError'))return unverified;
      throw error;
    }):null;
  const choices=recognitionTransitions(grants,row,actions===unverified?null:actions);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Exact positive recognition" caption="Positive achievements">
    <p><a href={staffRecognitionPath(scope.data,undefined,listAfter)}>Back to this student's recognition</a></p>
    <section className="panel" aria-labelledby="recognition-title">
      <h2 id="recognition-title">{row.title}</h2>
      <p>{recognitionKindLabel[row.kind]} · {recognitionStateLabel[row.state]} · Revision {row.revision}</p>
      <p>{row.academicYearLabel} · {row.classLabel}{row.section?' · Section '+row.section:''}</p>
      <p>Recorded <time dateTime={row.recordedOn}>{row.recordedOn}</time>
        {row.releasedOn&&<> · First released <time dateTime={row.releasedOn}>{row.releasedOn}</time></>}</p>
      <p className="hint">Recognition {row.id}</p>
      {actions===unverified?<><p role="alert">Review options could not be verified. No recognition change can be submitted from this view.</p>
        <p><a href={staffRecognitionPath(scope.data,row.id,listAfter)}>Check review options again</a></p></>:
        choices.length>0?<RecognitionStateForm scope={scope.data} prior={row} choices={choices}/>:
        <p>No recognition change is available to this signed-in staff account for this exact record.</p>}
    </section>
  </HomeworkFrame>;
}
