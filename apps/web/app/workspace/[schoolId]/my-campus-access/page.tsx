import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {ApiError} from '../../../../lib/api';
import {ASSIGNED_CAMPUS_READ,UnverifiedAssignedCampus,assignedCampusPath,knownCampusReference,myCampusQuery,
  readAssignedCampus} from '../../../../lib/assigned-campus-api';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';

export const metadata:Metadata={title:'Check assigned campus',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function AssignedCampusPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(ASSIGNED_CAMPUS_READ))notFound();
  const query=myCampusQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const campus=knownCampusReference.safeParse(query.data.campus);
  const path=assignedCampusPath(school.id);
  const read=campus.success ? await academicView(readAssignedCampus(token,school.id,campus.data)
    .then(record=>({kind:'verified' as const,record})).catch((error:unknown)=>{
      if(error instanceof ApiError && (error.status===403||error.status===404))return {kind:'unavailable' as const};
      if(error instanceof UnverifiedAssignedCampus||error instanceof SyntaxError||error instanceof TypeError||
        (error instanceof DOMException&&error.name==='TimeoutError')||
        (error instanceof ApiError&&[502,503,504].includes(error.status)))return {kind:'unverified' as const};
      throw error;
    })) : null;
  const invalid=query.data.campus!==undefined&&!campus.success;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private campus access" title="Check assigned campus">
    <RevalidatePrivatePage />
    <section className="panel" aria-labelledby="assigned-campus-heading">
      <h2 id="assigned-campus-heading">Known campus reference</h2>
      <p id="assigned-campus-guide">Enter the full reference for a campus you already know. This does not list assignments or grant access.</p>
      <form action={path} method="get" aria-label="Check a known assigned campus">
        <p><label>Campus reference<input name="campus" type="text" required maxLength={64} autoComplete="off"
          spellCheck={false} aria-describedby="assigned-campus-guide" aria-invalid={invalid||undefined} /></label></p>
        <p><button className="button secondary" type="submit">Check campus</button></p>
      </form>
      {invalid&&<p role="alert">Enter the full campus reference. No campus was checked.</p>}
      {read?.kind==='unavailable'&&<p role="alert">This campus is not available to your account in this school.</p>}
      {read?.kind==='unverified'&&campus.success&&<>
        <p role="alert">Current assigned campus information could not be verified. No campus details are shown.</p>
        <p><a className="button secondary" href={assignedCampusPath(school.id,campus.data)}>Check this campus again</a></p>
      </>}
    </section>
    {read?.kind==='verified'&&<section className="panel" aria-labelledby="assigned-campus-result">
      <h2 id="assigned-campus-result">Recorded assigned campus</h2>
      <dl><div><dt>Name</dt><dd>{read.record.label}</dd></div><div><dt>Code</dt><dd>{read.record.code}</dd></div></dl>
      <p>This confirms only the current campus catalogue entry. It does not authorize access to campus records.</p>
    </section>}
  </HomeworkFrame>;
}
