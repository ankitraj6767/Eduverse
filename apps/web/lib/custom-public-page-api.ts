import 'server-only';
import {z} from 'zod';
import {customPublicPageDocument,customPublicSchoolSlug,type CustomPublicPageDocument} from './custom-public-page-contracts.ts';
import {readPrivatePageJson} from './custom-page-private-wire.ts';

// This is a standalone published projection, never a private draft read.
// Mirror CustomPageInput.pageKey with exact ASCII characters and no alias.
const reserved=new Set(['home','homepage','academic-programs','programs','admissions','admission-forms','apply','application','sign-in','login','workspace','admin','api','sitemap','robots','assets','files','media']);
const key=z.string().max(40).regex(/^[a-z][a-z0-9-]{0,39}$/).refine(v=>!/[^a-z0-9-]/.test(v)&&!v.endsWith('-')&&!v.includes('--')&&!reserved.has(v));
export const publicPageScope=z.strictObject({slug:customPublicSchoolSlug,pageKey:key});
export type PublicPageScope=z.infer<typeof publicPageScope>;
const published=z.strictObject({slug:customPublicSchoolSlug,pageKey:key,schemaVersion:z.literal(1),title:z.unknown(),blocks:z.unknown()});
export function customPublicPagesEnabled(){return process.env.EDUVERSE_CUSTOM_PUBLIC_PAGES_PUBLIC_ENABLED==='true';}
export function verifyPublishedPage(raw:unknown,scope:PublicPageScope):CustomPublicPageDocument{
  const p=published.parse(raw),exact=publicPageScope.parse(scope);
  if(p.slug!==exact.slug||p.pageKey!==exact.pageKey)throw Error('Unverified published page');
  return customPublicPageDocument.parse({schemaVersion:p.schemaVersion,title:p.title,blocks:p.blocks});
}
export async function readPublishedPage(raw:PublicPageScope):Promise<CustomPublicPageDocument|null>{
  if(!customPublicPagesEnabled())return null;
  const scope=publicPageScope.safeParse(raw);if(!scope.success)return null;
  try{
    const origin=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
    if(!['http:','https:'].includes(origin.protocol))return null;
    const path='/api/v1/public/schools/'+scope.data.slug+'/pages/'+scope.data.pageKey;
    // Anonymous, exact, fresh response only. No cookies, authentication,
    // private endpoints, metadata discovery or fallback to another document.
    const response=await fetch(new URL(path,origin.origin),{method:'GET',headers:{Accept:'application/json'},
      credentials:'omit',cache:'no-store',redirect:'error',signal:AbortSignal.timeout(8_000)});
    return verifyPublishedPage(await readPrivatePageJson(response,[200]),scope.data);
  }catch{return null;}
}
