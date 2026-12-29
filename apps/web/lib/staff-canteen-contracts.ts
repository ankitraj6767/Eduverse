import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';

export const CANTEEN_READ='canteen.read';
export const CANTEEN_CONFIGURE='canteen.categories.manage';
export const CANTEEN_DRAFT='canteen.menus.manage';
export const CANTEEN_PUBLISH='canteen.menus.publish';
export const STAFF_CANTEEN_GRANTS=[CANTEEN_READ,CANTEEN_CONFIGURE,CANTEEN_DRAFT,CANTEEN_PUBLISH];
export const CANTEEN_PAGE=20;
export const canteenId=z.uuid().transform(id=>id.toLowerCase());
export const canteenScope=z.object({schoolId:canteenId,categoryId:canteenId});
const plain=(max:number)=>z.string().max(max).refine(value=>!/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(value)).transform(value=>value.trim()).pipe(z.string().min(1));
const timezone=plain(64);
export const canteenStaffCapability=z.object({
  canRead:z.boolean(),canConfigureCategories:z.boolean(),canDraft:z.boolean(),canPublish:z.boolean(),
  schoolToday:calendarDay,timezone,guidance:plain(240),
});
const revision=z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision=revision.max(Number.MAX_SAFE_INTEGER-1);
const revisionFromInput=z.string().max(16).regex(/^(0|[1-9]\d*)$/).transform(Number).pipe(expectedRevision);
export const canteenCategoryCode=z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/);
const label=plain(100);
export const canteenCategoryContext=z.object({id:canteenId,label,enabled:z.boolean()});
export const canteenCategory=canteenCategoryContext.extend({code:canteenCategoryCode,revision});
export const canteenCategoryReceipt=z.object({id:canteenId,revision});
export const canteenNewCategory=z.object({
  code:z.string().max(32).refine(value=>/^[\x20-\x7e]+$/.test(value)).transform(text=>text.trim().toUpperCase()).pipe(canteenCategoryCode),
  label,
});
export const canteenCategoryUpdate=z.object({label,enabled:z.boolean(),expectedRevision});
export const canteenCategoryInput=canteenCategoryUpdate.extend({
  enabled:z.enum(['enabled','disabled']).transform(state=>state==='enabled'),expectedRevision:revisionFromInput,
});
export const canteenMenuState=z.enum(['DRAFT','PUBLISHED','WITHDRAWN']);
export const canteenMenuTarget=z.enum(['PUBLISHED','WITHDRAWN']);
export const canteenMenuStateLabel={DRAFT:'Draft',PUBLISHED:'Published to school members',WITHDRAWN:'Withdrawn'};
export const canteenWallTime=z.string().regex(/^(?:[01]\d|2[0-3]):[0-5]\d$/);
export const canteenFood=plain(80);
export const canteenFoods=z.array(canteenFood).min(1).max(12)
  .refine(foods=>new Set(foods.map(food=>food.toLowerCase())).size===foods.length);
const schedule={startsAt:canteenWallTime,endsAt:canteenWallTime,foods:canteenFoods};
const ordered=({startsAt,endsAt}:{startsAt:string;endsAt:string})=>startsAt<endsAt;
export const canteenMenuDraft=z.object({...schedule,servingOn:calendarDay}).refine(ordered);
export const canteenMenuEdit=z.object({...schedule,expectedRevision}).refine(ordered);
export const canteenMenuTransition=z.object({state:canteenMenuTarget,expectedRevision});
export const canteenMenuReceipt=z.object({id:canteenId,state:canteenMenuState,revision});
export const canteenMenu=canteenMenuReceipt.extend({...schedule,categoryLabel:label,servingOn:calendarDay,timezone}).refine(ordered);
// A malformed or out-of-order page is unavailable, never an empty verified page.
export function parseCanteenMenuPage(raw:unknown,after?:string){
  const cursor=canteenId.optional().safeParse(after);
  const parsed=z.array(canteenMenu).max(CANTEEN_PAGE+1).safeParse(raw);
  if(!cursor.success||!parsed.success)return null;
  if(parsed.data.some((row,index)=>row.id<=(index?parsed.data[index-1].id:cursor.data??'')))return null;
  return parsed.data;
}
export const canteenServingDate=calendarDay.refine(day=>day>='1900-01-01'&&day<='9999-12-31');
export const canteenServingDayQuery=z.strictObject({day:canteenServingDate,after:canteenId.optional()});
export const canteenServingDay=z.strictObject({schoolId:canteenId,categoryId:canteenId,servingOn:canteenServingDate,
  current:z.strictObject({id:canteenId,state:z.enum(['DRAFT','PUBLISHED']),revision}).nullable()});
export const canteenArchivedDispositionQuery=z.strictObject({day:canteenServingDate,menuAfter:canteenId.optional()});
export const canteenArchivedDisposition=z.strictObject({schoolId:canteenId,categoryId:canteenId,menuId:canteenId,
  servingOn:canteenServingDate,revision,
  disposition:z.enum(['ABANDONED_DRAFT','PUBLISHED_THEN_WITHDRAWN']),
}).refine(row=>row.revision>=(row.disposition==='ABANDONED_DRAFT'?1:2));
export const canteenMenuActions=z.object({canEdit:z.boolean(),canPublish:z.boolean(),canAbandon:z.boolean(),canWithdraw:z.boolean()});

export type CanteenScope=z.output<typeof canteenScope>;
export type CanteenCapability=z.output<typeof canteenStaffCapability>;
export type CanteenCategory=z.output<typeof canteenCategory>;
export type CanteenCategoryContext=z.output<typeof canteenCategoryContext>;
export type CanteenNewCategory=z.output<typeof canteenNewCategory>;
export type CanteenCategoryUpdate=z.output<typeof canteenCategoryUpdate>;
export type CanteenCategoryReceipt=z.output<typeof canteenCategoryReceipt>;
export type CanteenDraft=z.output<typeof canteenMenuDraft>;
export type CanteenEdit=z.output<typeof canteenMenuEdit>;
export type CanteenMenu=z.output<typeof canteenMenu>;
export type CanteenActions=z.output<typeof canteenMenuActions>;
export type CanteenTransition=z.output<typeof canteenMenuTransition>;
export type CanteenReceipt=z.output<typeof canteenMenuReceipt>;
export type CanteenStage=z.output<typeof canteenMenuState>;
export type CanteenMenuTarget=z.output<typeof canteenMenuTarget>;

export function canteenGrants(permissions:string[],caps:CanteenCapability){
  return {canRead:caps.canRead&&permissions.includes(CANTEEN_READ),canConfigureCategories:caps.canConfigureCategories&&permissions.includes(CANTEEN_CONFIGURE),
    canDraft:caps.canDraft&&permissions.includes(CANTEEN_DRAFT),canPublish:caps.canPublish&&permissions.includes(CANTEEN_PUBLISH)};
}
export type CanteenGrants=ReturnType<typeof canteenGrants>;
export function canteenPath(school:string,category?:string,menu?:string,after?:string){
  const base='/workspace/'+canteenId.parse(school)+'/staff-canteen'+(category?'/'+canteenId.parse(category):'')+(menu?'/'+canteenId.parse(menu):'');
  return after?base+'?'+new URLSearchParams({after:canteenId.parse(after)}):base;
}
export function canteenServingDayPath(scope:CanteenScope,selection?:z.output<typeof canteenServingDayQuery>){
  const base=canteenPath(scope.schoolId,scope.categoryId)+'/serving-date';
  if(!selection)return base;
  const {day,after}=canteenServingDayQuery.parse(selection);
  return base+'?'+new URLSearchParams({day,...(after?{after}:{})});
}
export function canteenArchivedDispositionPath(scope:CanteenScope,rawMenuId:string,raw:z.output<typeof canteenArchivedDispositionQuery>){
  const menuId=canteenId.parse(rawMenuId),{day,menuAfter}=canteenArchivedDispositionQuery.parse(raw);
  return canteenPath(scope.schoolId,scope.categoryId,menuId)+'/archived-disposition?'+
    new URLSearchParams({day,...(menuAfter&&menuAfter<menuId?{menuAfter}:{})});
}
export function copyCanteenMenuPath(scope:CanteenScope,menu:string){
  return canteenPath(scope.schoolId,scope.categoryId,menu)+'/copy-draft';
}
export function canteenLastDay(today:string){
  const day=Date.parse(calendarDay.parse(today))+90*86400000;
  return new Date(Math.min(day,Date.parse('9999-12-31'))).toISOString().slice(0,10);
}
export function canteenDateAllowed(day:string,today:string){
  return day>=today&&day<=canteenLastDay(today);
}
export function sameCanteenCategory(a:CanteenCategory,b:CanteenCategory){
  return a.id===b.id&&a.revision===b.revision&&a.enabled===b.enabled&&a.label===b.label&&a.code===b.code;
}
export function sameCanteenContext(a:CanteenCategoryContext,b:CanteenCategoryContext){
  return a.id===b.id&&a.enabled===b.enabled&&a.label===b.label;
}
export function sameCanteenContents(a:CanteenDraft,b:CanteenDraft){
  return a.servingOn===b.servingOn&&a.startsAt===b.startsAt&&a.endsAt===b.endsAt&&
    a.foods.length===b.foods.length&&a.foods.every((item,index)=>item===b.foods[index]);
}
export function sameCanteenReview(a:CanteenMenu,b:CanteenMenu){
  return a.id===b.id&&a.revision===b.revision&&a.state===b.state&&a.timezone===b.timezone&&a.categoryLabel===b.categoryLabel&&sameCanteenContents(a,b);
}
export function menuTargetAllowed(grants:CanteenGrants,state:CanteenStage,target:CanteenMenuTarget){
  if(target==='PUBLISHED')return state==='DRAFT'&&grants.canPublish;
  return (state==='DRAFT'&&grants.canDraft)||(state==='PUBLISHED'&&grants.canPublish);
}
