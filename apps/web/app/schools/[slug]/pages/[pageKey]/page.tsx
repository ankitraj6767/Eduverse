import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {customPublicPagesEnabled,publicPageScope,readPublishedPage} from '../../../../../lib/custom-public-page-api';
import {CustomPublicPageRenderer} from '../../../../../lib/custom-public-page-renderer';
import {customPageLinkPath} from '../../../../../lib/custom-public-page-contracts';

// No discovery, indexing, static pre-generation, canonical redirect or
// fallback to a homepage, draft, earlier publication, or another school.
export const metadata:Metadata={title:'School custom page',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export const revalidate=0;
export default async function PublicCustomPage({params,searchParams}:{
  params:Promise<{slug:string;pageKey:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  if(!customPublicPagesEnabled()||Object.keys(await searchParams).length)notFound();
  const scope=publicPageScope.safeParse(await params);
  if(!scope.success)notFound();
  const published=await readPublishedPage(scope.data);
  if(!published||!customPublicPagesEnabled())notFound();
  const home=customPageLinkPath(scope.data.slug,'HOME');
  if(!home)notFound();
  return <main><nav aria-label="School website"><a href={home}>Return to school website</a></nav><CustomPublicPageRenderer verifiedSchoolSlug={scope.data.slug} document={published}/></main>;
}
