import {z} from 'zod';

export const ACADEMIC_PROGRAMS_DRAFT='website.pages.draft';
const plain=(limit:number)=>z.string().max(limit*2).refine(value=>!/[<>@\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/u.test(value));
const text=(limit:number)=>plain(limit).refine(value=>!!value.trim()&&[...value].length<=limit);
// Match Java String.strip for permitted spacing characters, not JS trim's
// different nonbreaking spaces. Do not trim away disallowed control characters.
const storedText=(text:string)=>text.replace(/^[ \u1680\u2000-\u2006\u2008-\u200A\u205F\u3000]+|[ \u1680\u2000-\u2006\u2008-\u200A\u205F\u3000]+$/gu,'').normalize('NFC');
const editorialText=(limit:number)=>plain(limit).transform(storedText).pipe(text(limit));

function content(field:(limit:number)=>z.ZodType<string>){
  const heading=field(100);
  const program=z.strictObject({title:heading,summary:field(250)});
  const block=z.discriminatedUnion('kind',[
    z.strictObject({kind:z.enum(['OVERVIEW','LEARNING_APPROACH']),heading,body:field(480)}),
    z.strictObject({kind:z.literal('PROGRAMS'),heading,items:z.array(program).min(1).max(6)
      .refine(items=>new Set(items.map(item=>item.title.toLowerCase())).size===items.length)}),
  ]);
  return z.strictObject({title:heading,blocks:z.array(block).min(1).max(3).refine(blocks=>
    blocks.some(item=>item.kind==='PROGRAMS')&&new Set(blocks.map(item=>item.kind)).size===blocks.length)});
}
export const academicProgramsContent=content(text);
export const academicProgramsEditContent=content(editorialText);
export const academicProgramsDraft=z.strictObject({
  revision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),draft:academicProgramsContent.nullable(),
}).refine(value=>(value.revision===0)===(value.draft===null));


export type AcademicProgramsContent=z.output<typeof academicProgramsContent>;
export type AcademicProgramsBlock=AcademicProgramsContent['blocks'][number];
export const academicProgramsExpectedRevision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER-1);
export const academicProgramsReceipt=z.strictObject({revision:z.number().int().min(1).max(Number.MAX_SAFE_INTEGER)});

export function normalizePrograms(content:AcademicProgramsContent):AcademicProgramsContent{
  return {title:storedText(content.title),blocks:content.blocks.map(block=>block.kind==='PROGRAMS'
    ? {kind:block.kind,heading:storedText(block.heading),items:block.items.map(item=>({title:storedText(item.title),summary:storedText(item.summary)}))}
    : {kind:block.kind,heading:storedText(block.heading),body:storedText(block.body)})};
}
export function samePrograms(a:AcademicProgramsContent,b:AcademicProgramsContent|null){
  // The parser projects each closed object into stable field order.
  return !!b&&JSON.stringify(normalizePrograms(a))===JSON.stringify(normalizePrograms(b));
}
