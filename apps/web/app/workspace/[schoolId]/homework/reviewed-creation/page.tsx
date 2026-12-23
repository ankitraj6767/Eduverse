import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {z} from 'zod';
import {key,sessionToken} from '../../../../../lib/auth';
import {exactHomeworkIdSchema,homeworkUrl} from '../../../../../lib/homework-contracts';
import {currentReviewedHomeworkCatalogue,reviewedHomeworkClassLabel,sealInitialHomeworkCreation,sameReviewedHomeworkCatalogue} from '../../../../../lib/reviewed-homework-creation';
import {HomeworkFrame} from '../frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
import {ReviewedHomeworkCreationForm} from './form';
export const metadata:Metadata={title:'Review a homework draft creation',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
const query=z.strictObject({year:exactHomeworkIdSchema,class:exactHomeworkIdSchema});
export default async function ReviewedHomeworkCreationPage({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const school=exactHomeworkIdSchema.safeParse((await params).schoolId),selection=query.safeParse(await searchParams);
 if(!school.success||!selection.success)notFound();const token=await sessionToken();if(!token)redirect('/workspace');
 const scope={schoolId:school.data,yearId:selection.data.year,classId:selection.data.class};
 const loaded=await currentReviewedHomeworkCatalogue(token,scope).catch(()=>null);
 if(!loaded||await sessionToken()!==token)notFound();
 const classLabel=await reviewedHomeworkClassLabel(token,scope).catch(()=>null);
 if(!classLabel||await sessionToken()!==token)notFound();
 const fresh=await currentReviewedHomeworkCatalogue(token,scope).catch(()=>null);
 if(!fresh||!sameReviewedHomeworkCatalogue(loaded.catalogue,fresh.catalogue)||await sessionToken()!==token)notFound();
 const ticket=await sealInitialHomeworkCreation(key(),token,scope,fresh.catalogue).catch(()=>null);
 if(!ticket||await sessionToken()!==token)notFound();
 return <HomeworkFrame schoolId={fresh.school.id} schoolName={fresh.school.displayName} caption="Private class homework" title="Review a homework draft creation" beforeMain={<RetainedReportGuard/>}>
  <p><a href={homeworkUrl(scope)}>Back to this class homework</a></p>
  <p><strong>Selected class:</strong> {classLabel}</p>
  <p>Review one exact intended homework draft and separately confirm creation once. Review does not save or publish homework. Confirmation records a private draft creation only; later visibility is separate. This does not send a notification.</p>
  {fresh.catalogue.terms.length&&fresh.catalogue.subjects.length?<ReviewedHomeworkCreationForm key={ticket} scope={scope} ticket={ticket} catalogue={fresh.catalogue}/>:<p>No configured terms and subjects are available for this class.</p>}
 </HomeworkFrame>;
}
