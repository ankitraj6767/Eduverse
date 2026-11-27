import { z } from 'zod';
import { calendarDay } from './calendar-event-contracts.ts';

const id=z.uuid().refine((value)=>value===value.toLowerCase());
const opaque=z.string().min(80).max(2600).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const MEMBER_RECOGNITION_PAGE=24;
export const memberRecognitionCaps=z.object({canReadSelf:z.boolean(),canReadLinkedChildren:z.boolean()});
export const memberRecognitionItem=z.object({
  id,kind:z.enum(['ACADEMIC','SPORT','ARTS','SERVICE','TEAMWORK','OTHER_POSITIVE']),
  title:z.string().max(100).regex(/^[^\p{Cc}\p{Cf}\p{Zl}\p{Zp}]+$/u).trim().min(1),
  recordedOn:calendarDay,releasedOn:calendarDay,
});
export const recognitionOwner=z.discriminatedUnion('kind',[
  z.object({kind:z.literal('self')}),
  z.object({kind:z.literal('child'),child:id,childAfter:id.optional()}),
]);
export const memberRecognitionChoice=z.discriminatedUnion('kind',[
  z.object({kind:z.literal('list'),owner:recognitionOwner,after:id.optional()}),
  z.object({kind:z.literal('detail'),owner:recognitionOwner,record:id,listAfter:id.optional()}),
]);
export const memberRecognitionQuery=z.strictObject({selection:opaque.optional()});
export type RecognitionOwner=z.output<typeof recognitionOwner>;
export type MemberRecognitionChoice=z.output<typeof memberRecognitionChoice>;
export const recognitionKindLabel={
  ACADEMIC:'Academic',SPORT:'Sport',ARTS:'Arts',SERVICE:'Service',TEAMWORK:'Teamwork',OTHER_POSITIVE:'Positive recognition',
} as const;
export function memberRecognitionUrl(school:string,selection?:string){
  const root='/workspace/'+school+'/my-recognition';
  return selection?root+'?'+new URLSearchParams({selection}):root;
}
export function orderedRecognitionPage(rows:{id:string}[],after?:string){
  return rows.every(({id})=>{
    if(after&&id<=after)return false;
    after=id;
    return true;
  });
}
