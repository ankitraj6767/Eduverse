import {z} from 'zod';

export const CAMPUS_DIRECTORY_READ='campuses.directory.read';
export const CAMPUS_DIRECTORY_MANAGE='campuses.directory.manage';
export const CAMPUS_DIRECTORY_GRANTS=[CAMPUS_DIRECTORY_READ,CAMPUS_DIRECTORY_MANAGE] as const;
export const CAMPUS_PAGE_SIZE=30;
export const campusId=z.string().length(36).regex(/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/);
const canonicalCode=z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$(?![\s\S])/);
const REVISION_LIMIT=Number.MAX_SAFE_INTEGER;
export const campusRevision=z.number().int().min(0).max(REVISION_LIMIT);
const canonicalLabel=z.string().refine(value=>[...value].length<=100&&/^[\p{L}\p{M}\p{N} .,'’()&_–—-]+$/u.test(value)&&/[\p{L}\p{Nd}]/u.test(value));
// Java String.strip follows Character.isWhitespace rather than JavaScript trim.
export const stripCampusText=(value:string)=>value.replace(/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/gu,'');
const codeInput=z.string().max(128).transform(stripCampusText).pipe(
  z.string().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$/)).transform(code=>code.toUpperCase());
export const campusLabelInput=z.string().max(256).transform(value=>stripCampusText(value).normalize('NFC')).pipe(canonicalLabel);
export const campusCreateInput=z.strictObject({code:codeInput,label:campusLabelInput});
export const campusCapabilities=z.strictObject({canRead:z.boolean(),canManage:z.boolean()});
export const campusRow=z.strictObject({
  id:campusId,code:canonicalCode,label:canonicalLabel.refine(label=>label===stripCampusText(label)&&label===label.normalize('NFC')),
  state:z.enum(['ACTIVE','RETIRED']),revision:campusRevision,
});
export const campusReceipt=z.strictObject({id:campusId,revision:campusRevision});
export type CampusRow=z.output<typeof campusRow>;
export type CampusCapabilities=z.output<typeof campusCapabilities>;
export type CampusReceipt=z.output<typeof campusReceipt>;
export const campusPath=(school:string,record?:string)=>'/workspace/'+campusId.parse(school)+'/campuses'+(record===undefined?'':'/'+campusId.parse(record));
export const campusGrants=(permissions:readonly string[],caps:CampusCapabilities)=>({
  canRead:caps.canRead&&permissions.includes(CAMPUS_DIRECTORY_READ),
  canManage:caps.canManage&&permissions.includes(CAMPUS_DIRECTORY_MANAGE),
});
export const canEditCampus=(row:CampusRow)=>row.state==='ACTIVE';
export const canRetireCampus=(row:CampusRow)=>canEditCampus(row)&&row.revision<REVISION_LIMIT;
export const sameCampusSnapshot=(left:CampusRow,right:CampusRow)=>
  left.id===right.id&&left.code===right.code&&left.label===right.label&&left.state===right.state&&left.revision===right.revision;
const campusPageFilter=z.enum(['active','retired']);
export const campusSearch=z.strictObject({after:campusId.optional(),state:campusPageFilter.optional()});
export type CampusSearch=z.output<typeof campusSearch>;
export function campusBrowsePath(school:string,context:CampusSearch={},record?:string){
  const path=campusPath(school,record);
  const {after,state}=campusSearch.parse(context);
  const query=new URLSearchParams({...(after?{after}:{}),...(state?{state}:{})});
  return query.size?path+'?'+query:path;
}
export function campusRowsForPage(rows:readonly CampusRow[],state?:CampusSearch['state']){
  if(!state)return rows;
  return rows.filter(row=>row.state===(state==='active'?'ACTIVE':'RETIRED'));
}
export function parseCampusPage(input:unknown,after?:string){
  const rows=z.array(campusRow).max(CAMPUS_PAGE_SIZE+1).parse(input);
  let cursor=after===undefined?undefined:campusId.parse(after);
  for(const row of rows){
    if(cursor!==undefined&&row.id<=cursor)throw Error('Invalid campus directory ordering');
    cursor=row.id;
  }
  const visible=rows.slice(0,CAMPUS_PAGE_SIZE);
  return {rows:visible,next:rows.length>CAMPUS_PAGE_SIZE?visible.at(-1)?.id:undefined};
}
export function checkedCampusUpdate(receipt:CampusReceipt,prior:CampusRow,label?:string){
  const unchanged=label!==undefined&&label===prior.label;
  const expected=prior.revision+(unchanged?0:1);
  if(receipt.id!==prior.id||receipt.revision!==expected)throw Error('Exact campus update not confirmed');
  return unchanged;
}
