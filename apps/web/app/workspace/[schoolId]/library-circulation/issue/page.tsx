import type {Metadata} from 'next';
import Link from 'next/link';
import {HomeworkFrame} from '../../homework/frame';
import {circulationAccess} from '../access';
import {ReviewIssueForm} from './review';

export const metadata:Metadata = {title:'Review a library loan',robots:{index:false,follow:false}};
export const dynamic = 'force-dynamic';
export default async function ReviewIssue({params}: {params:Promise<{schoolId:string}>}) {
  const {school,schoolToday,base} = await circulationAccess((await params).schoolId,true);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Review a library loan" caption="Staff circulation">
    <Link prefetch={false} className="text-link" href={base}>Back to circulation</Link>
    <p>Search for the exact available copy and eligible borrower. Review both before recording an issue.</p>
    <ReviewIssueForm school={school.id} base={base} schoolToday={schoolToday}/>
  </HomeworkFrame>;
}
