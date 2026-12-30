import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { schoolBrand } from '../../../../lib/api';
import { slugSchema } from '../../../../lib/contracts';
import { publishedAcademicPrograms } from '../../../../lib/public-academic-programs-api';
import { publicHomepageLanguage } from '../../../../lib/public-school-language';
import { schoolBrandStyle } from '../../school-brand-identity';

export const dynamic = 'force-dynamic';
export const metadata: Metadata = {title:'Academic programs',robots:{index:false,follow:false}};

export default async function AcademicProgramsPage({params,searchParams}:{
  params:Promise<{slug:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}) {
  const slug = slugSchema.safeParse((await params).slug);
  if (!slug.success) notFound();
  const [brand,programs] = await Promise.all([
    schoolBrand(slug.data).catch(() => null), publishedAcademicPrograms(slug.data),
  ]);
  if (!brand || brand.slug !== slug.data || !programs) notFound();
  const {canSwitch,englishOverride,copy} = publicHomepageLanguage(brand.locale,(await searchParams).language);
  const home = '/schools/' + slug.data + (englishOverride ? '?language=en' : '');
  const authoredLang = canSwitch ? '' : undefined;
  return <main id="content" tabIndex={-1} className="page-shell" lang={copy.lang} style={schoolBrandStyle(brand.brandColor)}>
    <p><a href={home}>{copy.backHome}</a></p>
    {canSwitch && <nav className="workspace-tools" aria-label={copy.languageOptions}>
      <a className="text-link" href={'/schools/' + slug.data + '/academic-programs'} lang="hi" aria-current={copy.lang === 'hi' ? 'true' : undefined}>हिन्दी</a>
      <a className="text-link" href={'/schools/' + slug.data + '/academic-programs?language=en'} lang="en" aria-current={copy.lang === 'en' ? 'true' : undefined}>English</a>
    </nav>}
    <p className="eyebrow">{copy.programs}</p>
    <p lang={authoredLang}>{brand.displayName}</p>
    <h1 lang={authoredLang}>{programs.title}</h1>
    {programs.blocks.map(block=><section className="panel" key={block.kind} aria-labelledby={'programs-'+block.kind}>
      <h2 id={'programs-'+block.kind} lang={authoredLang}>{block.heading}</h2>
      {block.kind==='PROGRAMS' ? <ul lang={authoredLang}>{block.items.map(item=><li key={item.title}>
        <h3>{item.title}</h3><p>{item.summary}</p>
      </li>)}</ul> : <p lang={authoredLang}>{block.body}</p>}
    </section>)}
  </main>;
}
