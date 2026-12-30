import {z} from 'zod';

const id=z.uuid().refine(value=>value===value.toLowerCase()&&value!=='00000000-0000-0000-0000-000000000000');
const draftId=id.refine(value=>/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(value));
const plain=(max:number,empty=false)=>z.string().max(max).refine(value=>
  value===value.trim()&&(empty||value.length>0)&&!/[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]/u.test(value));
const question=z.strictObject({
  key:z.string().regex(/^[a-z][a-z0-9-]{0,23}$/),label:plain(100),required:z.boolean(),
  options:z.array(plain(60)).min(2).max(10).refine(values=>new Set(values).size===values.length),
});
export const reviewedFormSchool=id;
export const reviewedFormFields=z.strictObject({
  pipelineId:id,formKey:z.string().max(48).regex(/^[a-z0-9]+(-[a-z0-9]+)*$/),
  title:plain(100),guidance:plain(600,true),
  questions:z.array(question).max(8).refine(values=>new Set(values.map(v=>v.key)).size===values.length),
});
export const reviewedFormReceipt=reviewedFormFields.extend({id:draftId,enabled:z.literal(false),revision:z.literal(0)});
export const reviewedFormBasis=z.strictObject({school:id,slug:z.string().max(63),displayName:z.string().max(160),
  pipelineLabel:z.string().min(1).max(160),fields:reviewedFormFields});
export type ReviewedFormFields=z.infer<typeof reviewedFormFields>;
export type ReviewedFormBasis=z.infer<typeof reviewedFormBasis>;
export type ReviewedFormReceipt=z.infer<typeof reviewedFormReceipt>;
export function sameReviewedForm(fields:ReviewedFormFields,receipt:ReviewedFormFields){
  return fields.pipelineId===receipt.pipelineId&&fields.formKey===receipt.formKey&&fields.title===receipt.title&&
    fields.guidance===receipt.guidance&&fields.questions.length===receipt.questions.length&&
    fields.questions.every((q,i)=>{const r=receipt.questions[i];return q.key===r.key&&q.label===r.label&&q.required===r.required&&
      q.options.length===r.options.length&&q.options.every((option,j)=>option===r.options[j]);});
}


/** Synchronous ownership gate for one mounted review document. */
export function createReviewedFormLifecycle(){
  let mounted=false,closed=false,active=false,epoch=0;
  return {
    mount(){mounted=true;},
    unmount(){mounted=false;active=false;epoch++;},
    close(){closed=true;active=false;epoch++;},
    begin(visible:boolean){
      if(!mounted||closed||active||!visible)return null;
      active=true;return ++epoch;
    },
    accepts(capture:number,visible:boolean){return mounted&&!closed&&active&&epoch===capture&&visible;},
    finish(capture:number){if(epoch===capture)active=false;},
  };
}
