import {z} from 'zod';
import {canonicalIsbn} from './staff-library-contracts';
const uuid=z.uuid().refine(v=>v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
const text=(max:number)=>z.string().min(1).max(max).refine(v=>v.trim()===v&&!/[\p{Cc}\p{Cf}\p{Cs}]/u.test(v));
const isbn=z.string().regex(/^97[89][0-9]{10}$/).refine(v=>canonicalIsbn(v)===v).nullable();
export const draftTitle=z.strictObject({title:text(180),author:text(160).nullable(),isbn});
export type DraftTitle=z.output<typeof draftTitle>;
export const replacementScope=z.strictObject({school:uuid,book:uuid});
export type ReplacementScope=z.output<typeof replacementScope>;
export const replacementReview=z.strictObject({schoolId:uuid,originalId:uuid,revision:z.literal(0),original:draftTitle});
export type ReplacementReview=z.output<typeof replacementReview>;
export const sameTitle=(a:DraftTitle,b:DraftTitle)=>a.title===b.title&&a.author===b.author&&a.isbn===b.isbn;
export const sameReview=(a:ReplacementReview,b:ReplacementReview)=>a.schoolId===b.schoolId&&a.originalId===b.originalId&&a.revision===b.revision&&sameTitle(a.original,b.original);
export const replacementSelection=z.strictObject({review:replacementReview,target:draftTitle})
  .refine(v=>!sameTitle(v.review.original,v.target)&&(v.target.isbn===null||v.target.isbn!==v.review.original.isbn));
export type ReplacementSelection=z.output<typeof replacementSelection>;
export const replacementProposal=z.strictObject({scope:replacementScope,selection:replacementSelection})
  .refine(v=>v.scope.school===v.selection.review.schoolId&&v.scope.book===v.selection.review.originalId);
export const replacementConfirmation=z.strictObject({scope:replacementScope,ticket:z.string().min(1).max(8000),confirmed:z.literal(true)});
export const replacementReceipt=z.strictObject({schoolId:uuid,originalId:uuid,originalRevision:z.literal(1),replacementId:uuid,replacementRevision:z.literal(0),original:draftTitle,replacement:draftTitle})
  .refine(v=>v.originalId!==v.replacementId);
export type ReplacementReceipt=z.output<typeof replacementReceipt>;
export const replacementBase=(scope:ReplacementScope)=>'/api/v1/schools/'+replacementScope.parse(scope).school+'/library/books/'+replacementScope.parse(scope).book;
export const replacementPath=(scope:ReplacementScope)=>'/workspace/'+replacementScope.parse(scope).school+'/library/'+replacementScope.parse(scope).book+'/draft-replacement';
export function replacementBody(raw:ReplacementSelection){
  const {review,target}=replacementSelection.parse(raw);
  return {expectedRevision:0,expectedTitle:review.original.title,expectedAuthor:review.original.author,expectedIsbn:review.original.isbn,...target};
}
export function verifyReplacement(raw:unknown,scope:ReplacementScope,selection:ReplacementSelection){
  const receipt=replacementReceipt.parse(raw);
  if(receipt.schoolId!==scope.school||receipt.originalId!==scope.book||!sameTitle(receipt.original,selection.review.original)||!sameTitle(receipt.replacement,selection.target))
    throw Error('Unverified exact replacement receipt');
  return receipt;
}
export type ReplacementPrepared={kind:'review';ticket:string;selection:ReplacementSelection}|{kind:'unavailable'|'stale'};
export type ReplacementOutcome={kind:'recorded';receipt:ReplacementReceipt}|{kind:'unavailable'|'stale'|'uncertain'};
