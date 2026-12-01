import {z} from 'zod';

export const ACADEMIC_PROGRAMS_DRAFT='website.pages.draft';
const text=(limit:number)=>z.string().max(limit*2).refine(value=>
  !!value.trim()&&[...value].length<=limit&&!/[<>@\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/u.test(value));
const heading=text(100);
const program=z.strictObject({title:heading,summary:text(250)});
const block=z.discriminatedUnion('kind',[
  z.strictObject({kind:z.enum(['OVERVIEW','LEARNING_APPROACH']),heading,body:text(480)}),
  z.strictObject({kind:z.literal('PROGRAMS'),heading,items:z.array(program).min(1).max(6)
    .refine(items=>new Set(items.map(item=>item.title.toLowerCase())).size===items.length)}),
]);
const draft=z.strictObject({title:heading,blocks:z.array(block).min(1).max(3).refine(blocks=>
  blocks.some(item=>item.kind==='PROGRAMS')&&new Set(blocks.map(item=>item.kind)).size===blocks.length)});
export const academicProgramsDraft=z.strictObject({
  revision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),draft:draft.nullable(),
}).refine(value=>(value.revision===0)===(value.draft===null));
