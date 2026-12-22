import {z} from 'zod';
import {slugSchema} from './contracts.ts';

/** Inert canonical stored model only. No fetch, publication or authorization. */
const MAX_BYTES=24*1024;
const forbidden=/[\p{Cc}\p{Cs}\p{Cf}\p{Zl}\p{Zp}<>@\\]/u;
const javaStripEdge=/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]$/u;
const explicitLink=/(?:(?:javascript|data|mailto|tel|sms|http|https|ftp|file|blob|ws|wss)\s*:|\bwww[.\u3002\uff0e\uff61])/iu;
const relativePath=/(?:^|[\p{Zs}(\[])\/[a-z0-9]/iu;
const privateId=/\b[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\b/iu;
const encodedHtml=/&(?:lt|gt|#0*(?:60|62)|#x0*(?:3c|3e));/iu;
const dot='[.\\u3002\\uff0e\\uff61]',domainLabel='[\\p{L}\\p{M}\\p{N}-]+';
const bareDomain=new RegExp('(?<![\\p{L}\\p{M}\\p{N}-])'+domainLabel+'(?:'+dot+domainLabel+')*'+dot+
  '(?:xn--[a-z0-9-]+|\\p{L}[\\p{L}\\p{M}]{1,23})(?![\\p{L}\\p{M}\\p{N}-])','iu');
const degree='(?:(?:B|M)\\.(?:Tech|Sc|Com|Ed)|Ph\\.D)';
const standaloneDegree=new RegExp('(^|[\\p{Zs}(\\[\\x22\\x27\\u2018\\u201C])'+degree+'\\.?(?=$|[\\p{Zs})\\]\\x22\\x27\\u2019\\u201D,;!])','gu');
const urlLikeDegree=new RegExp('(?<![\\p{L}\\p{N}])'+degree+'(?![\\p{L}\\p{N}])','iu');

// The native parser emits NFC and Java-stripped text. Reject noncanonical
// stored values, rather than normalizing or interpreting content at render time.
// These lexical limits are not a personally-identifying-information detector.
function plain(limit:number){
  return z.string().refine(value=>{
    if(value.length>limit*2||Array.from(value).length>limit||!value.length||javaStripEdge.test(value)||
      forbidden.test(value)||value!==value.normalize('NFC')||value.includes('//')||
      explicitLink.test(value)||relativePath.test(value)||privateId.test(value)||encodedHtml.test(value))return false;
    const nonDegrees=value.replace(standaloneDegree,'$1 ');
    return !bareDomain.test(nonDegrees)&&!urlLikeDegree.test(nonDegrees);
  });
}
const heading=plain(100);
const hero=z.strictObject({kind:z.literal('HERO'),heading,body:plain(600)});
const prose=z.strictObject({kind:z.literal('TEXT'),heading,body:plain(600)});
const question=z.strictObject({question:plain(160),answer:plain(480)});
const faq=z.strictObject({kind:z.literal('FAQ'),heading,questions:z.array(question).min(1).max(6)});
export const customPublicSchoolSlug=slugSchema.refine(v=>!/[^a-z0-9-]/.test(v));
export const customPageLinkTarget=z.enum(['HOME','ADMISSIONS']);
const schoolLink=z.strictObject({kind:z.literal('SCHOOL_LINK'),heading,target:customPageLinkTarget});
const block=z.discriminatedUnion('kind',[hero,prose,faq,schoolLink]);
export const customPublicPageDocument=z.strictObject({schemaVersion:z.literal(1),title:heading,blocks:z.array(block).min(1).max(8)})
  .superRefine((document,ctx)=>{
    const links=new Set<string>();let hasFAQ=false,hasContent=false;
    const issue=(message:string,path:(string|number)[])=>ctx.addIssue({code:'custom',message,path});
    for(const [index,entry] of document.blocks.entries()){
      if(entry.kind==='HERO'&&index!==0)issue('Hero must be first and unique',['blocks',index]);
      if(entry.kind!=='SCHOOL_LINK')hasContent=true;
      if(entry.kind==='FAQ'){
        if(hasFAQ)issue('Only one FAQ',['blocks',index]);hasFAQ=true;
        const questions=new Set<string>();
        for(const [q,item] of entry.questions.entries()){
          const key=item.question.toLowerCase();
          if(questions.has(key))issue('Duplicate question',['blocks',index,'questions',q]);
          questions.add(key);
        }
      }
      if(entry.kind==='SCHOOL_LINK'){
        if(links.has(entry.target))issue('Duplicate school link',['blocks',index]);
        links.add(entry.target);
      }
    }
    if(!hasContent)issue('At least one content block required',['blocks']);
    if(new TextEncoder().encode(JSON.stringify(document)).byteLength>MAX_BYTES)issue('Document too large',[]);
  });
export type CustomPublicPageDocument=z.infer<typeof customPublicPageDocument>;
export type CustomPageLinkTarget=z.infer<typeof customPageLinkTarget>;
/** School slug comes from an authoritative school, not page content. */
export function customPageLinkPath(schoolSlug:unknown,target:unknown):string|null{
  const school=customPublicSchoolSlug.safeParse(schoolSlug),link=customPageLinkTarget.safeParse(target);
  if(!school.success||!link.success)return null;
  const base='/schools/'+school.data;
  return link.data==='HOME'?base:base+'/admission-forms';
}
