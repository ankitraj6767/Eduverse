import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { key,sessionToken } from '../../../../lib/auth';
import { LESSON_ASSIGNED } from '../../../../lib/dated-lesson-plan-contracts';
import { currentOriginalLessonAuthority } from '../../../../lib/original-lesson-api';
import { sealOriginalLesson,originalLessonPath } from '../../../../lib/original-lesson-ticket';
import { ApiError, response } from '../../../../lib/api';
import { assignedClasses } from '../../../../lib/assigned-class-api';
import { WEEKDAYS } from '../../../../lib/curriculum-contracts';
import {
  ownRegularTermsApiPath, ownRegularTimetableApiPath, ownRegularTimetablePath,
  regularId, verifiedOwnRegularTerms, verifiedOwnRegularTimetable,
} from '../../../../lib/own-regular-timetable';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';

export const metadata: Metadata = { title: 'My regular periods', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

async function checked<T>(load: Promise<T>) {
  return academicView(load.catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }));
}

export default async function MyRegularTimetablePage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { schoolId } = await params;
  const query = await searchParams;
  const { year: yearId, class: classId, term: termId } = query;
  if (!regularId(schoolId) || !regularId(yearId) || !regularId(classId) ||
      Object.keys(query).some((key) => !['year', 'class', 'term'].includes(key)) ||
      (termId !== undefined && !regularId(termId))) notFound();

  const { school, token } = await signedSchool(schoolId);
  const scope = { schoolId: school.id, yearId, classId };
  const retry = ownRegularTimetablePath(scope, termId);
  const chooser = ownRegularTimetablePath(scope);
  const back = '/workspace/' + school.id + '/my-classes?' + new URLSearchParams({ year: yearId, class: classId });
  const assignment = async () => {
    const rows = await checked(assignedClasses(token, school.id, { requireCompleteResponse: true }));
    if (rows === null) return null;
    const matches = rows.filter((row) => row.yearId === yearId && row.classId === classId);
    if (!matches.length && rows.length < 400) notFound();
    return matches.length === 1 ? matches[0] : null;
  };
  const group = await assignment();
  const readTerms = async () => {
    if (!group || termId !== undefined) return null;
    const terms = await checked(response(ownRegularTermsApiPath(scope), token)
      .then((reply) => verifiedOwnRegularTerms(reply, group)));
    if (!terms) return null;
    // The older term picker also serves broad academic readers. Never display its result
    // unless this particular signed-in account still has the exact class assignment.
    const confirmation = await assignment();
    return confirmation && confirmation.startsOn === group.startsOn && confirmation.endsOn === group.endsOn ? terms : null;
  };
  const readPeriods = async () => {
    if (!group || termId === undefined) return null;
    const selected = { ...scope, termId };
    return checked(response(ownRegularTimetableApiPath(selected), token)
      .then((reply) => verifiedOwnRegularTimetable(reply, selected, group)));
  };
  const terms = await readTerms();
  const schedule = await readPeriods();
  const originalLinks=new Map<string,string>();
  if(schedule&&school.permissions.includes(LESSON_ASSIGNED)){
    const authority=await currentOriginalLessonAuthority(token,{school:scope.schoolId,year:scope.yearId,cls:scope.classId}).catch(()=>null);
    if(authority&&group&&authority.assignment.startsOn===group.startsOn&&authority.assignment.endsOn===group.endsOn){
      for(const row of schedule.periods)try{
        originalLinks.set(row.id,originalLessonPath(school.id,await sealOriginalLesson(key(),token,{kind:'period',period:{school:school.id,year:yearId,cls:classId,term:schedule.termId,period:row.id,startsOn:schedule.termStartsOn,endsOn:schedule.termEndsOn,weekday:row.weekday}})));
      }catch{/* No original-only link when the exact sealed selection cannot be issued. */}
    }
    if(await sessionToken()!==token)originalLinks.clear();
  }

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Assigned class timetable" title="My regular periods">
    <RevalidatePrivatePage />
    <p><a href={back}>Back to assigned class</a></p>
    <p>Your recurring periods only, in the school’s local time. This is not a schedule for a specific date and does not reflect closures or substitute assignments.</p>
    {group && termId === undefined && terms ? <section className="panel" aria-labelledby="own-regular-term-heading">
      <h2 id="own-regular-term-heading">Choose a term for your regular periods</h2>
      {terms.length ? <ul className="academic-list">{terms.map((term) => <li key={term.id}>
        <span><strong>{term.label}</strong> {term.startsOn} to {term.endsOn}</span>
        <a className="button secondary" href={ownRegularTimetablePath(scope, term.id)}
          aria-label={'View my regular periods for ' + term.label}>View my regular periods</a>
      </li>)}</ul> : <p>No terms are recorded for this assigned class.</p>}
    </section> : group && schedule ? <section className="panel" aria-labelledby="own-regular-periods-heading">
      <h2 id="own-regular-periods-heading">Your recorded regular periods</h2>
      <p>Term: <time>{schedule.termStartsOn}</time> to <time>{schedule.termEndsOn}</time></p>
      <p><a href={chooser}>Choose another term</a></p>
      <p><a className="text-link" href={'/workspace/'+school.id+'/my-regular-timetable/day/'+yearId+'/'+classId+'/'+schedule.termId}>Check my regular periods for a date</a></p>
      {schedule.periods.length ? <ul className="academic-list">{schedule.periods.map((period) => <li key={period.id}>
        <strong>{period.subjectLabel} ({period.subjectCode})</strong>
        <span>{WEEKDAYS[period.weekday - 1]} · <time>{period.startsAt}</time>–<time>{period.endsAt}</time></span>
        {originalLinks.has(period.id)&&<a className="text-link" href={originalLinks.get(period.id)}>Plan this original assigned lesson</a>}
      </li>)}</ul> : <p>No regular periods are recorded for you in this class and term.</p>}
    </section> : <section className="panel" aria-labelledby="own-regular-unavailable">
      <h2 id="own-regular-unavailable">Regular timetable unavailable</h2>
      <p role="status">This selection could not be verified. No terms or periods are shown.</p>
      <a className="button secondary" href={retry}>Check this selection again</a>
    </section>}
  </HomeworkFrame>;
}
