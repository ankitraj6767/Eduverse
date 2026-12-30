import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {response} from '../../../../../../../lib/api';
import {readPipelineCopyPrivateWire} from '../../../../../../../lib/reviewed-pipeline-copy-wire';
import {reviewedContext,reviewedScope} from '../../../../../../../lib/reviewed-recognition-draft';
import {HomeworkFrame} from '../../../../homework/frame';
import {staffRecognitionAccess} from '../access';
import {RecognitionAuthor} from './editor';
export const metadata:Metadata={title:'Reviewed private recognition draft',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ReviewedRecognition({params}:{params:Promise<{schoolId:string;studentId:string}>}){
  const scope=reviewedScope.safeParse(await params);if(!scope.success)notFound();
  const {school,token}=await staffRecognitionAccess(scope.data.schoolId,'canDraft');
  const source='/api/v1/schools/'+scope.data.schoolId+'/students/'+scope.data.studentId+'/recognition';
  const ctx=reviewedContext.parse(await readPipelineCopyPrivateWire(await response(source+'/draft-context',token),[200],true));
  return <><p id="checking-reviewed-recognition" hidden role="status">This private review is closed. Reload for new authorization.</p>
    <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Reviewed private recognition draft" caption="Positive achievements">
      <p><a href={'/workspace/'+school.id+'/students/'+scope.data.studentId+'/recognition'}>Back to recognition</a></p>
      <p>This exact student's private recognition does not affect marks, rankings or certificates. A separate reviewer and publisher are required.</p>
      <RecognitionAuthor scope={scope.data} placements={ctx.placements}/>
    </HomeworkFrame></>;
}
