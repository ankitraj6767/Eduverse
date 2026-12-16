import { notFound } from 'next/navigation';
import { ApiError, schoolBrand } from '../../../../lib/api';
import { publishedFormPage } from '../../../../lib/applicant-api';
import { applicantFormKey, applicantSchool } from '../../../../lib/applicant-contracts';
import { SchoolAdmissionLinks } from '../../school-homepage-blocks';

export const dynamic = 'force-dynamic';

export default async function PublicAdmissionCatalogue({ params, searchParams }: {
  params: Promise<{ slug: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const slug = applicantSchool.safeParse((await params).slug);
  const after = applicantFormKey.optional().safeParse((await searchParams).after);
  if (!slug.success || !after.success) notFound();

  const school = await schoolBrand(slug.data).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 404) notFound();
    throw error;
  });
  if (school.slug !== slug.data) notFound();
  const catalogue = '/schools/' + school.slug + '/admission-forms';
  const href = (cursor?: string) => cursor ? catalogue + '?' + new URLSearchParams({ after: cursor }) : catalogue;
  const page = await publishedFormPage(school.slug, after.data).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 404) notFound();
    return null;
  });

  return <main className="page-shell">
    <p><a href={'/schools/' + school.slug}>Back to school home</a></p>
    <h1>Published admission forms</h1>
    <p>{school.displayName}</p>
    {page === null ? <>
      <p role="status">This page of published forms could not be verified.</p>
      <p><a href={href(after.data)}>Retry this page</a></p>
    </> : <>
      {after.data && page.items.length === 0
        ? <p>No more published forms.</p>
        : <SchoolAdmissionLinks slug={school.slug} forms={page.items} showEmpty showCatalogueLink={false}/>}
      {page.nextAfter && <p><a href={href(page.nextAfter)}>Next page of published forms</a></p>}
    </>}
    {after.data && <p><a href={href()}>First page of published forms</a></p>}
  </main>;
}
