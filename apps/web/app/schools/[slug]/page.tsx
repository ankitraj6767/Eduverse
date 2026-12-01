import { cache } from 'react';
import type { CSSProperties } from 'react';
import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ApiError, schoolBrand } from '../../../lib/api';
import { publishedForms } from '../../../lib/applicant-api';
import { publishedHomepage } from '../../../lib/school-homepage-api';
import { SCHOOL_ADMISSION_LIST_ID, SchoolAdmissionLinks, SchoolHomepageBlocks } from '../school-homepage-blocks';
import { publicSchoolReadableAccent, slugSchema } from '../../../lib/contracts';
import { EduverseMark, OrbitArtwork } from '../../mark';

export const dynamic = 'force-dynamic';

type Props = { params: Promise<{ slug: string }> };
const loadSchool = cache(async (slug: string) => {
  if (!slugSchema.safeParse(slug).success) notFound();
  try {
    const school = await schoolBrand(slug);
    if (school.slug !== slug) throw new Error('Brand identifier mismatch');
    return school;
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) notFound();
    throw error;
  }
});
export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const school = await loadSchool((await params).slug);
  return { title: school.displayName, description: 'The public school page for ' + school.displayName };
}
export default async function SchoolPage({ params }: Props) {
  const school = await loadSchool((await params).slug);
  const [admissions, homepage] = await Promise.all([
    publishedForms(school.slug).catch((error: unknown) => {
      if ((error instanceof ApiError && error.status >= 500 && error.status < 600) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    }),
    publishedHomepage(school.slug).catch((error: unknown) => {
      if (error instanceof ApiError && error.status === 404) notFound();
      return null;
    }),
  ]);
  const hasAdmissionsBlock = homepage?.some((block) => block.kind === 'ADMISSIONS');
  const hasOpenApplications = (admissions?.length ?? 0) > 0;
  const brand = publicSchoolReadableAccent(school.brandColor);
  const initials = school.displayName.split(/\s+/u).slice(0, 2).map((word) => [...word][0]).join('').toLocaleUpperCase();
  return <div className="page-shell" style={{ '--brand': brand, '--school-color': school.brandColor } as CSSProperties}>
    <header className="masthead">
      <Link className="wordmark school-wordmark" href={'/schools/' + school.slug}><span className="monogram" aria-hidden="true">{initials}</span><span>{school.displayName}</span></Link>
      <Link className="text-link" href="/workspace">School workspace <span aria-hidden="true">↗</span></Link>
    </header>
    <main id="content" tabIndex={-1}>
      <section className="home-grid school-hero" aria-labelledby="school-title">
        <div className="hero-copy">
          <p className="eyebrow">Official school page</p>
          <h1 id="school-title">{school.displayName}</h1>
          <p className="lead">Welcome to our school’s home on Eduverse. Staff and families with school access can sign in to the workspace.</p>
          <nav className="workspace-tools" aria-label="School actions">
            {hasOpenApplications ? <a href={'#' + SCHOOL_ADMISSION_LIST_ID} className="button">View open applications <span aria-hidden="true">↓</span></a> : null}
            <Link href="/workspace" className={hasOpenApplications ? 'button secondary' : 'button'}>Open school workspace <span aria-hidden="true">→</span></Link>
          </nav>
        </div>
        <div className="art-panel school-art"><OrbitArtwork /><span className="art-label">{school.displayName}</span></div>
      </section>
      {homepage === null
        ? <p role="status">School website content is temporarily unavailable.</p>
        : <SchoolHomepageBlocks blocks={homepage} admissions={{slug:school.slug,forms:admissions}}/>}
      {!hasAdmissionsBlock && (admissions === null || admissions.length > 0) && <section className="school-information" aria-labelledby="school-admissions">
        <div><p className="eyebrow">Admissions</p><h2 id="school-admissions">{admissions === null ? 'Online applications' : 'Open applications'}</h2></div>
        <SchoolAdmissionLinks slug={school.slug} forms={admissions}/>
      </section>}
      <section className="school-information" aria-labelledby="school-info">
        <div><p className="eyebrow">School information</p><h2 id="school-info">Local details</h2></div>
        <dl><div><dt>Time zone</dt><dd>{school.timezone.replaceAll('_', ' ')}</dd></div><div><dt>Language region</dt><dd>{school.locale}</dd></div></dl>
      </section>
    </main>
    <footer className="footer"><Link className="wordmark footermark" href="/"><EduverseMark />Powered by Eduverse</Link><span>{school.displayName}</span></footer>
  </div>;
}
