import {customPageLinkPath,customPublicPageDocument,customPublicSchoolSlug} from './custom-public-page-contracts.ts';

/** Inert presentation only. Caller must independently establish published
 * document ownership and canonical school slug before using a future route. */
export function CustomPublicPageRenderer({verifiedSchoolSlug,document}:{verifiedSchoolSlug:unknown;document:unknown}){
  const school=customPublicSchoolSlug.safeParse(verifiedSchoolSlug),page=customPublicPageDocument.safeParse(document);
  if(!school.success||!page.success)return null;
  return <article>
    <h1>{page.data.title}</h1>
    {page.data.blocks.map((entry,index)=>{
      switch(entry.kind){
        case 'HERO':
        case 'TEXT':
          return <section key={index}><h2>{entry.heading}</h2><p>{entry.body}</p></section>;
        case 'FAQ':
          return <section key={index}><h2>{entry.heading}</h2><dl>{entry.questions.map((item,q)=>
            <div key={q}><dt>{item.question}</dt><dd>{item.answer}</dd></div>)}</dl></section>;
        case 'SCHOOL_LINK':{
          const href=customPageLinkPath(school.data,entry.target);
          return href?<p key={index}><a href={href}>{entry.heading}</a></p>:null;
        }
      }
    })}
  </article>;
}
