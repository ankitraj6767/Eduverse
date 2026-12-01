import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {readExactRecognition,readRecognitionActions} from '../../../../../../../lib/staff-recognition-api';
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
  const row=await academicView(readExactRecognition(token,scope.data,record.data));
  // This is only a list return, not part of this record's selector or authority.
  const listAfter=after.success&&after.data&&after.data<row.id?after.data:undefined;
  const actions=grants.canReview||grants.canPublish?await academicView(readRecognitionActions(token,scope.data,record.data)):null;
  const choices=recognitionTransitions(grants,row,actions);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Exact positive recognition" caption="Positive achievements">
    <p><a href={staffRecognitionPath(scope.data,undefined,listAfter)}>Back to this student's recognition</a></p>
    <section className="panel" aria-labelledby="recognition-title">
      <h2 id="recognition-title">{row.title}</h2>
      <p>{recognitionKindLabel[row.kind]} · {recognitionStateLabel[row.state]} · Revision {row.revision}</p>
      <p>{row.academicYearLabel} · {row.classLabel}{row.section?' · Section '+row.section:''}</p>
      <p>Recorded <time dateTime={row.recordedOn}>{row.recordedOn}</time>
        {row.releasedOn&&<> · First released <time dateTime={row.releasedOn}>{row.releasedOn}</time></>}</p>
      <p className="hint">Recognition {row.id}</p>
      {choices.length>0?<RecognitionStateForm scope={scope.data} prior={row} choices={choices}/>:
        <p>No recognition change is available to this signed-in staff account for this exact record.</p>}
    </section>
  </HomeworkFrame>;
}
