'use server';
import {headers} from 'next/headers';
import {ApiError} from '../../../../lib/api';
import {appOrigin} from '../../../../lib/auth';
import {createCanteenCategory,createCanteenMenu,editCanteenMenu,moveCanteenMenu,readCanteenCategoryContext,readCanteenMenu,readCanteenMenuActions,
  updateCanteenCategory} from '../../../../lib/staff-canteen-api';
import {canteenCategory,canteenCategoryContext,canteenCategoryInput,canteenDateAllowed,canteenId,canteenMenu,canteenMenuDraft,
  canteenMenuTransition,canteenNewCategory,canteenScope,menuTargetAllowed,sameCanteenContents,sameCanteenContext,sameCanteenReview,
  type CanteenCategoryReceipt,type CanteenReceipt} from '../../../../lib/staff-canteen-contracts';
import {staffCanteenAccess} from './access';

export type CanteenSave={kind:'idle'|'invalid'|'stale'|'uncertain'|'saved';message?:string;receipt?:CanteenCategoryReceipt|CanteenReceipt};
const invalid:CanteenSave={kind:'invalid',message:'Check and confirm the exact category, current school schedule and reviewed values.'};
const stale:CanteenSave={kind:'stale',message:'This category, menu revision or schedule changed, or the action is no longer permitted. Verify the exact record before trying again.'};
async function confirmed(form:FormData){
  return (await headers()).get('origin')===appOrigin()&&form.get('confirmed')==='yes';
}
function failure(cause:unknown,writing:boolean):CanteenSave{
  if(cause instanceof ApiError){
    if(cause.status===403||cause.status===404)return {kind:'invalid',message:'This exact canteen category or menu is not available for this action.'};
    if(cause.status===401)return {kind:'invalid',message:'Sign in again before changing the canteen schedule.'};
    if(cause.status===409)return stale;
    if(cause.status===400)return {kind:'invalid',message:'The server rejected the values. Check exact school-local dates, hours and plain food names. Missing or ambiguous local times are not accepted.'};
  }
  return writing?{kind:'uncertain',message:'The change was not confirmed. Verify the exact category or menu before trying again. No automatic retry was made.'}:
    {kind:'invalid',message:'The reviewed values could not be confirmed. Nothing was submitted.'};
}
export async function saveCategory(rawSchool:unknown,rawPrior:unknown,form:FormData):Promise<CanteenSave>{
  if(!await confirmed(form))return invalid;
  const school=canteenId.safeParse(rawSchool),before=canteenCategory.nullable().safeParse(rawPrior);
  if(!school.success||!before.success)return invalid;
  const access=await staffCanteenAccess(school.data,'canConfigureCategories');
  const prior=before.data;
  if(!prior){
    const input=canteenNewCategory.safeParse({code:form.get('code'),label:form.get('label')});
    if(!input.success)return invalid;
    try{
      const receipt=await createCanteenCategory(access.token,access.school.id,input.data);
      return {kind:'saved',receipt,message:'Meal category created. No menu was published.'};
    }catch(cause){return failure(cause,true);}
  }
  const input=canteenCategoryInput.safeParse({label:form.get('label'),enabled:form.get('enabled'),expectedRevision:String(prior.revision)});
  if(!input.success||(prior.enabled===input.data.enabled&&prior.label===input.data.label))return invalid;
  const scope={schoolId:access.school.id,categoryId:prior.id};
  try{
    if(!sameCanteenContext(prior,await readCanteenCategoryContext(access.token,scope)))return stale;
  }catch(cause){return failure(cause,false);}
  try{
    const receipt=await updateCanteenCategory(access.token,scope,input.data);
    return {kind:'saved',receipt,message:'Meal category settings confirmed. Previously published menu snapshots are unchanged.'};
  }catch(cause){return failure(cause,true);}
}
export async function saveMenuDraft(rawScope:unknown,rawCategory:unknown,rawMenu:unknown,rawZone:unknown,rawBody:unknown,form:FormData):Promise<CanteenSave>{
  return saveDraft(rawScope,rawCategory,rawMenu,rawZone,rawBody,form);
}
export async function saveMenuDraftFromPublished(rawScope:unknown,rawCategory:unknown,rawSource:unknown,rawZone:unknown,rawBody:unknown,form:FormData):Promise<CanteenSave>{
  return saveDraft(rawScope,rawCategory,null,rawZone,rawBody,form,{menu:rawSource});
}
async function saveDraft(rawScope:unknown,rawCategory:unknown,rawMenu:unknown,rawZone:unknown,rawBody:unknown,form:FormData,copy?:{menu:unknown}):Promise<CanteenSave>{
  if(!await confirmed(form))return invalid;
  const scope=canteenScope.safeParse(rawScope),category=canteenCategoryContext.safeParse(rawCategory),
    before=canteenMenu.nullable().safeParse(rawMenu),input=canteenMenuDraft.safeParse(rawBody);
  if(!scope.success||!category.success||!before.success||!input.success||scope.data.categoryId!==category.data.id)return invalid;
  const parsedSource=copy?canteenMenu.safeParse(copy.menu):null;
  if(parsedSource&&!parsedSource.success)return invalid;
  const source=parsedSource?.data;
  if(source&&(source.state!=='PUBLISHED'||source.servingOn===input.data.servingOn))return invalid;
  const prior=before.data,access=await staffCanteenAccess(scope.data.schoolId,'canDraft');
  if(source&&!access.grants.canRead)return invalid;
  if(access.caps.timezone!==rawZone||!canteenDateAllowed(input.data.servingOn,access.caps.schoolToday))return stale;
  if(prior&&(!access.grants.canRead||prior.state!=='DRAFT'||prior.servingOn!==input.data.servingOn||prior.revision>=Number.MAX_SAFE_INTEGER||
    (prior.timezone===access.caps.timezone&&prior.categoryLabel===category.data.label&&sameCanteenContents(prior,input.data))))return invalid;
  try{
    const fresh=await readCanteenCategoryContext(access.token,scope.data);
    if(!sameCanteenContext(category.data,fresh)||!prior&&!fresh.enabled)return stale;
    if(source&&!sameCanteenReview(source,await readCanteenMenu(access.token,scope.data,source.id)))return stale;
    if(prior&&(!sameCanteenReview(prior,await readCanteenMenu(access.token,scope.data,prior.id))||
      !(await readCanteenMenuActions(access.token,scope.data,prior.id)).canEdit))return stale;
  }catch(cause){return failure(cause,false);}
  try{
    const {servingOn:_day,...definition}=input.data;
    const receipt=prior?await editCanteenMenu(access.token,scope.data,prior.id,{...definition,expectedRevision:prior.revision}):
      await createCanteenMenu(access.token,scope.data,input.data);
    if(source&&receipt.id===source.id)throw Error('A separate menu draft was not confirmed');
    return {kind:'saved',receipt,message:source?'A separate menu draft was saved. The source menu was not changed and the new draft was not published.':
      'Menu draft saved. It has not been published.'};
  }catch(cause){return failure(cause,true);}
}
export async function changeMenuState(rawScope:unknown,rawCategory:unknown,rawReview:unknown,form:FormData):Promise<CanteenSave>{
  if(!await confirmed(form))return invalid;
  const scope=canteenScope.safeParse(rawScope),before=canteenMenu.safeParse(rawReview),category=canteenCategoryContext.safeParse(rawCategory);
  if(!scope.success||!before.success||!category.success||scope.data.categoryId!==category.data.id)return invalid;
  const input=canteenMenuTransition.safeParse({state:form.get('target'),expectedRevision:before.data.revision});
  if(!input.success)return invalid;
  const access=await staffCanteenAccess(scope.data.schoolId,'canRead');
  if(!menuTargetAllowed(access.grants,before.data.state,input.data.state))return invalid;
  try{
    const freshCategory=await readCanteenCategoryContext(access.token,scope.data);
    const fresh=await readCanteenMenu(access.token,scope.data,before.data.id);
    if(!sameCanteenContext(freshCategory,category.data)||!sameCanteenReview(before.data,fresh))return stale;
    const flags=await readCanteenMenuActions(access.token,scope.data,fresh.id);
    const allowed=input.data.state==='PUBLISHED'?flags.canPublish:fresh.state==='DRAFT'?flags.canAbandon:flags.canWithdraw;
    if(!allowed)return stale;
  }catch(cause){return failure(cause,false);}
  try{
    const receipt=await moveCanteenMenu(access.token,scope.data,before.data.id,input.data);
    return {kind:'saved',receipt,message:receipt.state==='PUBLISHED'?'Reviewed menu published to active school members. No notice was sent.':
      'Menu withdrawn permanently. No notice was sent.'};
  }catch(cause){return failure(cause,true);}
}
