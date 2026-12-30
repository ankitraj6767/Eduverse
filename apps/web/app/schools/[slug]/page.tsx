import { publicHomepageLanguage, publicSchoolCopy } from '../../../lib/public-school-language';
import { cache, Suspense } from 'react';
import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { ApiError, schoolBrand } from '../../../lib/api';
import { publicSchoolUrl } from '../../../lib/public-school-url';
import { publishedForms } from '../../../lib/applicant-api';
import { publishedAcademicPrograms } from '../../../lib/public-academic-programs-api';
import { publishedHomepage } from '../../../lib/school-homepage-api';
import { SCHOOL_ADMISSION_LIST_ID, SchoolAdmissionLinks, SchoolHomepageBlocks } from '../school-homepage-blocks';
import { slugSchema } from '../../../lib/contracts';
import { EduverseMark } from '../../mark';
import { SchoolBrandArtwork, SchoolBrandDetails, SchoolWordmark, schoolBrandStyle } from '../school-brand-identity';

export const dynamic = 'force-dynamic';

type Props = {
  params: Promise<{ slug: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
};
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
export async function generateMetadata({ params }: Pick<Props, 'params'>): Promise<Metadata> {
  const school = await loadSchool((await params).slug);
  const canonical = publicSchoolUrl(school.slug);
  return {
    title: school.displayName,
    description: publicSchoolCopy(school.locale).description(school.displayName),
    ...(canonical ? { alternates: { canonical } } : {}),
  };
}
async function ProgramsLink({programs,href,label}:{
  programs:ReturnType<typeof publishedAcademicPrograms>; href:string; label:string;
}) {
  return await programs ? <Link className="button secondary" href={href} prefetch={false}>{label}</Link> : null;
}
export default async function SchoolPage({ params, searchParams }: Props) {
  const school = await loadSchool((await params).slug);
  const { canSwitch, englishOverride, copy } = publicHomepageLanguage(school.locale, (await searchParams).language);
  const schoolPath = '/schools/' + school.slug;
  const authoredLang = canSwitch ? '' : undefined;
  const programs = publishedAcademicPrograms(school.slug);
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
  return <div className="page-shell" lang={copy.lang} style={schoolBrandStyle(school.brandColor)}>
    <header className="masthead">
      <Link className="wordmark school-wordmark" href={schoolPath}><SchoolWordmark name={school.displayName} nameLanguage={authoredLang} /></Link>
      <Link className="text-link" href="/workspace">{copy.workspace} <span aria-hidden="true">↗</span></Link>
    </header>
    <main id="content" tabIndex={-1}>
      <section className="home-grid school-hero" aria-labelledby="school-title">
        <div className="hero-copy">
          <p className="eyebrow">{copy.official}</p>
          <h1 id="school-title" lang={authoredLang}>{school.displayName}</h1>
          <p className="lead">{copy.welcome}</p>
          {canSwitch && <nav className="workspace-tools" aria-label={copy.languageOptions}>
            <Link className="text-link" href={schoolPath} lang="hi" aria-current={copy.lang === 'hi' ? 'true' : undefined}>हिन्दी</Link>
            <Link className="text-link" href={schoolPath + '?language=en'} lang="en" aria-current={copy.lang === 'en' ? 'true' : undefined}>English</Link>
          </nav>}
          <nav className="workspace-tools" aria-label={copy.actions}>
            {hasOpenApplications ? <a href={'#' + SCHOOL_ADMISSION_LIST_ID} className="button">{copy.viewApplications} <span aria-hidden="true">↓</span></a> : null}
            <Suspense fallback={null}>
              <ProgramsLink programs={programs} href={schoolPath+'/academic-programs'+(englishOverride?'?language=en':'')} label={copy.programs}/>
            </Suspense>
            <Link href="/workspace" className={hasOpenApplications ? 'button secondary' : 'button'}>{copy.openWorkspace} <span aria-hidden="true">→</span></Link>
          </nav>
        </div>
        <SchoolBrandArtwork name={school.displayName} nameLanguage={authoredLang} />
      </section>
      {homepage && homepage.length > 0 && <nav className="workspace-tools" aria-label={copy.onThisPage}>
        {homepage.map(block => <a className="text-link" key={block.kind} href={'#school-section-' + block.kind}>{copy.sections[block.kind]}</a>)}
      </nav>}
      {homepage === null
        ? <p role="status">{copy.unavailable}</p>
        : <SchoolHomepageBlocks blocks={homepage} copy={copy} authoredLang={authoredLang} admissions={{slug:school.slug,forms:admissions,englishOverride}}/>}
      {!hasAdmissionsBlock && (admissions === null || admissions.length > 0) && <section className="school-information" aria-labelledby="school-admissions">
        <div><p className="eyebrow">{copy.admission}</p><h2 id="school-admissions">{admissions === null ? copy.online : copy.open}</h2></div>
        <SchoolAdmissionLinks slug={school.slug} forms={admissions} copy={copy} authoredLang={authoredLang} englishOverride={englishOverride}/>
      </section>}
      <section className="school-information" aria-labelledby="school-info">
        <div><p className="eyebrow">{copy.information}</p><h2 id="school-info">{copy.details}</h2></div>
        <SchoolBrandDetails timezone={school.timezone} locale={school.locale} copy={copy} />
      </section>
    </main>
    <footer className="footer"><Link className="wordmark footermark" href="/"><EduverseMark />{copy.powered}</Link><span lang={authoredLang}>{school.displayName}</span></footer>
  </div>;
}
