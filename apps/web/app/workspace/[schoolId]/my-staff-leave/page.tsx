import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { key } from '../../../../lib/auth';
import { checkMyStaffLeaveDetail, getMyStaffLeaveCapability, listMyStaffLeave, listMyStaffLeaveCategories, readKnownOwnLeave, readMyStaffLeave } from '../../../../lib/my-staff-leave-api';
import {
  canWithdrawMyStaffLeave, MY_STAFF_LEAVE_PAGE, myStaffLeaveQuery, myStaffLeaveStates, myStaffLeaveUrl,
  staffLeaveDayCount, type MyStaffLeaveRecord, type MyStaffLeaveSelection,
} from '../../../../lib/my-staff-leave-contracts';
import { openMyStaffLeave, sealMyStaffLeave } from '../../../../lib/my-staff-leave-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { StaffLeaveDraftForm, StaffLeaveWithdrawalForm } from './forms';
import { openKnownOwnLeave } from './reference-action';
import styles from './staff-leave.module.css';

export const metadata: Metadata = {
  title: 'My staff leave', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';
function LeaveDates({ startsOn, endsOn }: Pick<MyStaffLeaveRecord, 'startsOn' | 'endsOn'>) {
  return <><time dateTime={startsOn}>{startsOn}</time>{startsOn !== endsOn &&
    <> to <time dateTime={endsOn}>{endsOn}</time></>}</>;
}
function LeaveDetail({ item }: { item: MyStaffLeaveRecord }) {
  const count = staffLeaveDayCount(item.startsOn, item.endsOn);
  return <dl>
    <dt>Request reference</dt><dd><code>{item.id}</code></dd>
    <dt>Category</dt><dd>{item.categoryLabel}</dd>
    <dt>School-local dates</dt><dd><LeaveDates {...item} /> ({count} {count === 1 ? 'day' : 'days'})</dd>
    <dt>Status</dt><dd>{myStaffLeaveStates[item.state]}</dd>
  </dl>;
}
export default async function MyStaffLeave({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = myStaffLeaveQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const capability = await academicView(getMyStaffLeaveCapability(token, school.id));
  if (!capability.canRequest) notFound();
  const { selection } = query.data;
  const view = selection ? await openMyStaffLeave(key(), selection, token, school.id) : null;
  if (selection && (!view || view.kind === 'submit-review' || view.kind === 'withdraw-review')) notFound();
  const sign = (choice: MyStaffLeaveSelection) => sealMyStaffLeave(key(), token, school.id, choice);
  const link = async (choice: MyStaffLeaveSelection) => myStaffLeaveUrl(school.id, await sign(choice));
  const root = myStaffLeaveUrl(school.id);
  const [categoriesUrl, recordsUrl, knownUrl] = await Promise.all([
    link({ kind: 'categories' }), link({ kind: 'records' }), link({ kind: 'known' }),
  ]);
  const categories = view?.kind === 'categories' || view?.kind === 'category'
    ? await academicView(listMyStaffLeaveCategories(token, school.id, view.after)) : [];
  const records = view?.kind === 'records' ? await academicView(listMyStaffLeave(token, school.id, view.after)) : [];
  const item = view?.kind === 'known-detail' ? await academicView(readKnownOwnLeave(token, school.id, view.leave))
    : view?.kind === 'detail' ? await academicView(checkMyStaffLeaveDetail(token, school.id, view.leave))
    : view?.kind === 'withdraw' ? await academicView(readMyStaffLeave(token, school.id, view.leave)) : null;
  const pageCategories = categories.slice(0, MY_STAFF_LEAVE_PAGE);
  const pageRecords = records.slice(0, MY_STAFF_LEAVE_PAGE);
  const chosen = view?.kind === 'category' ? pageCategories.find(({ id }) => id === view.category) : null;
  // The selection is already sealed to this school/session. An earlier
  // choice may no longer be in the current page; do not render its draft.
  const categoryUnverified = view?.kind === 'category' && !chosen;
  const categoryLinks = view?.kind === 'categories' ? await Promise.all(pageCategories.map(async ({ id, label, code }) => ({
    label: label + ' (' + code + ')', url: await link({ kind: 'category', category: id, after: view.after }),
  }))) : [];
  const recordLinks = view?.kind === 'records' ? await Promise.all(pageRecords.map(async ({ id, categoryLabel, startsOn, endsOn, state }) => ({
    categoryLabel, startsOn, endsOn, state, url: await link({ kind: 'detail', leave: id }),
  }))) : [];
  const nextCategory = view?.kind === 'categories' && categories.length > MY_STAFF_LEAVE_PAGE
    ? await link({ kind: 'categories', after: pageCategories.at(-1)!.id }) : null;
  const nextRecord = view?.kind === 'records' && records.length > MY_STAFF_LEAVE_PAGE
    ? await link({ kind: 'records', after: pageRecords.at(-1)!.id }) : null;
  const withdrawUrl = view?.kind === 'detail' && item && canWithdrawMyStaffLeave(item)
    ? await link({ kind: 'withdraw', leave: item.id }) : null;
  const review = view?.kind === 'withdraw' && item && canWithdrawMyStaffLeave(item)
    ? await sign({ kind: 'withdraw-review', leave: item.id, revision: item.revision }) : null;
  const detailUrl = view?.kind === 'withdraw' && item ? await link({ kind: 'detail', leave: item.id }) : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="My staff leave">
    <RevalidatePrivatePage />
    <div className={styles.leave}>
      <p className="lead">Request leave using a school category and dates, or check your own requests. No reasons or documents are collected here.</p>
      <nav aria-label="My staff leave options" className={styles.actions}>
        {view && <a href={root}>Staff leave home</a>}
        <a className="button secondary" href={categoriesUrl}>Request leave</a>
        <a className="button secondary" href={recordsUrl}>View my requests</a>
        <a className="button secondary" href={knownUrl}>Check a known request reference</a>
      </nav>
      {view?.kind === 'known' && <section className="panel" aria-labelledby="known-own-leave">
        <h2 id="known-own-leave">Check a known request reference</h2>
        <p id="known-own-leave-guide">Enter a reference from the details of one of your own leave requests. This does not change any request.</p>
        {view.invalid && <p role="alert">Enter one full request reference. No request was opened.</p>}
        <form action={openKnownOwnLeave.bind(null,school.id)} aria-label="Check my exact leave reference">
          <label>Request reference<input name="reference" type="text" maxLength={64} autoComplete="off" spellCheck={false} required
            aria-describedby="known-own-leave-guide" aria-invalid={view.invalid || undefined}/></label>
          <p><button className="button secondary" type="submit">Check this reference</button></p>
        </form>
      </section>}
      {view?.kind === 'known-detail' && !item && <section className="panel" aria-labelledby="known-own-leave-unavailable">
        <h2 id="known-own-leave-unavailable">Request not verified</h2>
        <p role="status">This reference could not be verified in your current workspace. No leave request was changed.</p>
        <p><a className="button secondary" href={myStaffLeaveUrl(school.id,selection)}>Check this reference again</a></p>
      </section>}
      {view?.kind === 'detail' && !item && <section className="panel" aria-labelledby="own-leave-detail-unavailable">
        <h2 id="own-leave-detail-unavailable">Current leave status not verified</h2>
        <p role="alert">We could not verify the current recorded status. This check does not change any request.</p>
        <p><a className="button secondary" href={myStaffLeaveUrl(school.id,selection)}>Check this exact request again</a></p>
      </section>}
      {view?.kind === 'categories' && <section className="panel" aria-labelledby="staff-leave-categories">
        <h2 id="staff-leave-categories">Choose a leave category</h2>
        {categoryLinks.length ? <ul className="academic-list">{categoryLinks.map(({ label, url }) =>
          <li key={url}><a href={url}>{label}</a></li>)}</ul> : <p>No leave categories are available on this page.</p>}
        {(view.after || nextCategory) && <nav aria-label="Leave category pages" className="pagination">
          {view.after && <a href={categoriesUrl}>First page</a>}
          {nextCategory && <a href={nextCategory}>Next page</a>}
        </nav>}
      </section>}
      {categoryUnverified && <section className="panel" aria-labelledby="staff-leave-category-unverified">
        <h2 id="staff-leave-category-unverified">Choose a leave category again</h2>
        <p role="status">Could not confirm the selected leave category in the current list. No draft is ready for review.</p>
        <a className="button secondary" href={categoriesUrl}>Choose an available category</a>
      </section>}
      {view?.kind === 'category' && selection && chosen && <section className="panel" aria-labelledby="staff-leave-draft">
        <h2 id="staff-leave-draft">Draft a leave request</h2>
        <StaffLeaveDraftForm key={selection} school={school.id} selection={selection} category={chosen.label} categoryCode={chosen.code} schoolToday={capability.schoolToday} />
      </section>}
      {view?.kind === 'records' && <section className="panel" aria-labelledby="staff-leave-own">
        <h2 id="staff-leave-own">My leave requests</h2>
        {recordLinks.length ? <ul className="academic-list">{recordLinks.map(({ categoryLabel, startsOn, endsOn, state, url }) =>
          <li key={url}><div><a href={url}>{categoryLabel}: <LeaveDates startsOn={startsOn} endsOn={endsOn} /></a>
            <p>{myStaffLeaveStates[state]}</p></div></li>)}</ul> : <p>No requests are available on this page.</p>}
        {(view.after || nextRecord) && <nav aria-label="Leave request pages" className="pagination">
          {view.after && <a href={recordsUrl}>First page</a>}
          {nextRecord && <a href={nextRecord}>Next page</a>}
        </nav>}
      </section>}
      {item && <section className="panel" aria-labelledby="staff-leave-exact">
        <h2 id="staff-leave-exact">{view?.kind === 'withdraw' ? 'Review withdrawal' : 'Leave request details'}</h2>
        <LeaveDetail item={item} />
        {view?.kind === 'known-detail' && <p><a href={knownUrl}>Check another reference</a></p>}
        {withdrawUrl && <a className="button secondary" href={withdrawUrl}>Review withdrawal</a>}
        {detailUrl && <p><a href={detailUrl}>Back to current request</a></p>}
        {view?.kind === 'withdraw' && (review && detailUrl ? <StaffLeaveWithdrawalForm school={school.id} selection={review} readbackUrl={detailUrl} />
          : <p>This request can no longer be withdrawn.</p>)}
      </section>}
    </div>
  </HomeworkFrame>;
}
