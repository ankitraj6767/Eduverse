import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import {
  getSportsTeams, sportsQuery, sportsReadUnavailable, sportsTeamsUrl, SPORTS_PAGE_SIZE,
  SPORTS_TEAMS_MANAGE, SPORTS_TEAMS_READ,
} from '../../../../lib/sports-team-api';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { SportsTeamForm } from './team-form';

export const dynamic = 'force-dynamic';
export const metadata: Metadata = { title: 'Sports teams', robots: { index: false, follow: false }, referrer: 'no-referrer' };

export default async function SportsTeamsPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = sportsQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  if (!school.permissions.includes(SPORTS_TEAMS_READ)) notFound();
  const { after } = query.data;
  const root = sportsTeamsUrl(school.id);
  const rows = await academicView(getSportsTeams(token, school.id, after)).catch((error: unknown) => {
    if (sportsReadUnavailable(error)) return null;
    throw error;
  });
  const page = rows?.slice(0, SPORTS_PAGE_SIZE);
  const next = rows && rows.length > SPORTS_PAGE_SIZE && page?.at(-1)?.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="Sports teams">
    <RevalidatePrivatePage />
    <section className="panel" aria-labelledby="sports-catalogue">
      <h2 id="sports-catalogue">School team catalogue</h2>
      {!page ? <><p role="status">The team catalogue is temporarily unavailable.</p>
        <p><a href={sportsTeamsUrl(school.id, after)}>Check this page again</a></p></>
        : <>
          {page.length ? <ul className="academic-list">{page.map(({ id, code, label }) =>
            <li key={id}><div><strong>{label}</strong><p>{code}</p></div></li>)}</ul> : <p>No teams on this page.</p>}
          {(after || next) && <nav className="pagination" aria-label="Sports team pages">
            {after && <a href={root}>First page</a>}
            {next && <a href={sportsTeamsUrl(school.id, next)}>Next page</a>}
          </nav>}
        </>}
    </section>
    {page && school.permissions.includes(SPORTS_TEAMS_MANAGE) && <section className="panel" aria-labelledby="sports-team-new">
      <h2 id="sports-team-new">Register a sports team</h2>
      <SportsTeamForm key={school.id} school={school.id} list={root} />
    </section>}
  </HomeworkFrame>;
}
