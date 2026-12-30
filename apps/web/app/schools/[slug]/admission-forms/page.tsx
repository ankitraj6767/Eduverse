import { Suspense } from 'react';
import { notFound } from 'next/navigation';
import { ApiError, schoolBrand } from '../../../../lib/api';
import { publishedFormPage } from '../../../../lib/applicant-api';
import { applicantFormKey, applicantSchool } from '../../../../lib/applicant-contracts';
import { publishedAcademicPrograms } from '../../../../lib/public-academic-programs-api';
import { publicHomepageLanguage } from '../../../../lib/public-school-language';
import { SchoolAdmissionLinks } from '../../school-homepage-blocks';

export const dynamic = 'force-dynamic';

async function CatalogueProgramsLink({slug,englishOverride,label}:{
  slug:string;englishOverride:boolean;label:string;
}) {
  if (!await publishedAcademicPrograms(slug)) return null;
  const href = '/schools/' + slug + '/academic-programs' + (englishOverride ? '?language=en' : '');
  return <p><a href={href}>{label}</a></p>;
}

export default async function PublicAdmissionCatalogue({ params, searchParams }: {
  params: Promise<{ slug: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const slug = applicantSchool.safeParse((await params).slug);
  const query = await searchParams;
  const after = applicantFormKey.optional().safeParse(query.after);
  if (!slug.success || !after.success) notFound();

  const school = await schoolBrand(slug.data).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 404) notFound();
    throw error;
  });
  if (school.slug !== slug.data) notFound();
  const { canSwitch, englishOverride, copy } = publicHomepageLanguage(school.locale, query.language);
  const home = '/schools/' + school.slug;
  const catalogue = home + '/admission-forms';
  const href = (cursor?: string, useEnglish = englishOverride) => {
    const params = new URLSearchParams();
    if (cursor) params.set('after', cursor);
    if (useEnglish) params.set('language', 'en');
    return catalogue + (params.size ? '?' + params : '');
  };
  const authoredLang = canSwitch ? '' : undefined;
  const page = await publishedFormPage(school.slug, after.data).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 404) notFound();
    return null;
  });

  return <main id="content" tabIndex={-1} className="page-shell" lang={copy.lang}>
    <p><a href={home + (englishOverride ? '?language=en' : '')}>{copy.backHome}</a></p>
    {canSwitch && <nav className="workspace-tools" aria-label={copy.languageOptions}>
      <a className="text-link" href={href(after.data, false)} lang="hi" aria-current={copy.lang === 'hi' ? 'true' : undefined}>हिन्दी</a>
      <a className="text-link" href={href(after.data, true)} lang="en" aria-current={copy.lang === 'en' ? 'true' : undefined}>English</a>
    </nav>}
    <h1>{copy.catalogueTitle}</h1>
    <p lang={authoredLang}>{school.displayName}</p>
    {page !== null && <Suspense fallback={null}>
      <CatalogueProgramsLink slug={school.slug} englishOverride={englishOverride} label={copy.programs}/>
    </Suspense>}
    {page === null ? <>
      <p role="status">{copy.catalogueUnverified}</p>
      <p><a href={href(after.data)}>{copy.catalogueRetry}</a></p>
    </> : <>
      {after.data && page.items.length === 0
        ? <p>{copy.catalogueEnd}</p>
        : <SchoolAdmissionLinks slug={school.slug} forms={page.items} copy={copy} authoredLang={authoredLang} englishOverride={englishOverride} showEmpty showCatalogueLink={false}/>}
      {page.nextAfter && <p><a href={href(page.nextAfter)}>{copy.catalogueNext}</a></p>}
    </>}
    {after.data && <p><a href={href()}>{copy.catalogueFirst}</a></p>}
  </main>;
}
