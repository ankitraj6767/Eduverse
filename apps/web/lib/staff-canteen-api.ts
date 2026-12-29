import 'server-only';
import {z} from 'zod';
import {response} from './api';
import {CANTEEN_PAGE,canteenCategory,canteenCategoryContext,canteenCategoryReceipt,canteenCategoryUpdate,canteenId,canteenMenu,
  canteenMenuActions,canteenMenuDraft,canteenMenuEdit,canteenMenuReceipt,canteenMenuTransition,canteenNewCategory,canteenScope,
  canteenArchivedDisposition,canteenServingDay,canteenServingDate,canteenStaffCapability,parseCanteenMenuPage,type CanteenCategoryUpdate,type CanteenDraft,type CanteenEdit,type CanteenNewCategory,type CanteenScope,type CanteenTransition}
  from './staff-canteen-contracts';

const base=(school:string)=>'/api/v1/schools/'+canteenId.parse(school)+'/canteen';
const category=(raw:CanteenScope)=>{
  const {schoolId,categoryId}=canteenScope.parse(raw);
  return base(schoolId)+'/categories/'+categoryId;
};
const menu=(raw:CanteenScope,id?:string)=>category(raw)+'/menus'+(id?'/'+canteenId.parse(id):'');
const query=(after?:string)=>'?'+new URLSearchParams({limit:String(CANTEEN_PAGE+1),...(after?{after:canteenId.parse(after)}:{})});
function checkOrder(rows:{id:string}[],after?:string){
  if(rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??'')))throw Error('Unexpected canteen list order');
}
async function completeCanteenJson(result:Response,status:number){
  if(result.status!==status||result.headers.has('content-range')){
    void result.body?.cancel().catch(()=>{});
    throw Error('Incomplete canteen response');
  }
  return result.json();
}
export async function getStaffCanteenCapability(token:string,school:string){
  return canteenStaffCapability.parse(await(await response(base(school)+'/capabilities',token)).json());
}
export async function listCanteenCategories(token:string,school:string,after?:string){
  const rows=z.array(canteenCategory).max(CANTEEN_PAGE+1).parse(await(await response(base(school)+'/categories'+query(after),token)).json());
  checkOrder(rows,after);return rows;
}
export async function readCanteenCategoryContext(token:string,scope:CanteenScope){
  const res=await response(category(scope)+'/context',token);
  const row=canteenCategoryContext.parse(await completeCanteenJson(res,200));
  if(row.id!==scope.categoryId)throw Error('Unexpected exact canteen category context');
  return row;
}
export async function createCanteenCategory(token:string,school:string,raw:CanteenNewCategory){
  const res=await response(base(school)+'/categories',token,canteenNewCategory.parse(raw),'POST');
  const receipt=canteenCategoryReceipt.parse(await res.json());
  if(res.status!==201||receipt.revision!==0)throw Error('Canteen category was not confirmed');
  return receipt;
}
export async function updateCanteenCategory(token:string,scope:CanteenScope,raw:CanteenCategoryUpdate){
  const input=canteenCategoryUpdate.parse(raw);
  const res=await response(category(scope),token,input,'PUT');
  const receipt=canteenCategoryReceipt.parse(await res.json());
  if(res.status!==200||receipt.id!==scope.categoryId||![input.expectedRevision,input.expectedRevision+1].includes(receipt.revision))
    throw Error('Exact canteen category update was not confirmed');
  return receipt;
}
export class UnverifiedStaffCanteenMenuPage extends Error {
  constructor(){super('The exact staff canteen menu page could not be verified');}
}
export async function listCanteenMenus(token:string,scope:CanteenScope,after?:string){
  const result=await response(menu(scope)+query(after),token);
  if(result.status!==200||result.headers.has('content-range')){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedStaffCanteenMenuPage();
  }
  let raw:unknown;
  try{raw=await result.json();}
  catch{throw new UnverifiedStaffCanteenMenuPage();}
  const rows=parseCanteenMenuPage(raw,after);
  if(rows===null)throw new UnverifiedStaffCanteenMenuPage();
  return rows;
}
export async function readCanteenMenu(token:string,scope:CanteenScope,id:string){
  const res=await response(menu(scope,id),token);
  const row=canteenMenu.parse(await completeCanteenJson(res,200));
  if(row.id!==id)throw Error('Unexpected exact canteen menu');
  return row;
}
export async function readCanteenMenuActions(token:string,scope:CanteenScope,id:string){
  const result=await response(menu(scope,id)+'/actions',token);
  return canteenMenuActions.parse(await completeCanteenJson(result,200));
}
export async function createCanteenMenu(token:string,scope:CanteenScope,raw:CanteenDraft){
  const res=await response(menu(scope),token,canteenMenuDraft.parse(raw),'POST');
  const receipt=canteenMenuReceipt.parse(await completeCanteenJson(res,201));
  if(receipt.revision!==0||receipt.state!=='DRAFT')throw Error('Canteen menu draft was not confirmed');
  return receipt;
}
export async function editCanteenMenu(token:string,scope:CanteenScope,id:string,raw:CanteenEdit){
  const input=canteenMenuEdit.parse(raw);
  const res=await response(menu(scope,id),token,input,'PUT');
  const receipt=canteenMenuReceipt.parse(await completeCanteenJson(res,200));
  if(receipt.id!==id||receipt.state!=='DRAFT'||receipt.revision!==input.expectedRevision+1)
    throw Error('Exact canteen menu edit was not confirmed');
  return receipt;
}
export async function moveCanteenMenu(token:string,scope:CanteenScope,id:string,raw:CanteenTransition){
  const input=canteenMenuTransition.parse(raw);
  const res=await response(menu(scope,id)+'/state',token,input,'PUT');
  const media=res.headers.get('content-type');
  if(!media||media.includes(',')||media.split(';',1)[0]?.trim().toLowerCase()!=='application/json'){
    void res.body?.cancel().catch(()=>{});
    throw Error('Incomplete canteen transition response');
  }
  const receipt=canteenMenuReceipt.parse(await completeCanteenJson(res,200));
  if(receipt.id!==id||receipt.state!==input.state||receipt.revision!==input.expectedRevision+1)
    throw Error('Exact canteen menu transition was not confirmed');
  return receipt;
}

export class UnverifiedCanteenServingDay extends Error {}
export async function readCanteenServingDay(token:string,rawScope:CanteenScope,rawDay:string){
  const scope=canteenScope.parse(rawScope),day=canteenServingDate.parse(rawDay);
  const result=await response(category(scope)+'/current-on-date?'+new URLSearchParams({day}),token);
  const mime=result.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
  const cache=result.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase());
  if(result.status!==200||result.headers.has('content-range')||mime!=='application/json'||!cache?.includes('no-store')){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedCanteenServingDay();
  }
  const content:unknown=await result.json().catch((error:unknown)=>{
    if(error instanceof SyntaxError)throw new UnverifiedCanteenServingDay();
    throw error;
  });
  const parsed=canteenServingDay.safeParse(content);
  if(!parsed.success||parsed.data.schoolId!==scope.schoolId||parsed.data.categoryId!==scope.categoryId||parsed.data.servingOn!==day)
    throw new UnverifiedCanteenServingDay();
  return parsed.data;
}

export class UnverifiedCanteenArchivedDisposition extends Error {}
async function archivedPrivateJson(result:Response):Promise<unknown>{
  const mime=result.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
  const cache=result.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase());
  if(result.status!==200||result.headers.has('content-range')||mime!=='application/json'||!cache?.includes('no-store')){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedCanteenArchivedDisposition();
  }
  try{return await result.json();}
  catch{throw new UnverifiedCanteenArchivedDisposition();}
}
export async function readCanteenArchivedReadCapability(token:string,school:string){
  const parsed=canteenStaffCapability.strict().safeParse(await archivedPrivateJson(await response(base(school)+'/capabilities',token)));
  if(!parsed.success)throw new UnverifiedCanteenArchivedDisposition();
  return parsed.data.canRead;
}
export async function readCanteenArchivedDisposition(token:string,rawScope:CanteenScope,rawMenuId:string,rawDay:string){
  const scope=canteenScope.parse(rawScope),menuId=canteenId.parse(rawMenuId),day=canteenServingDate.parse(rawDay);
  const result=await response(menu(scope,menuId)+'/archived-disposition?'+new URLSearchParams({day}),token);
  const parsed=canteenArchivedDisposition.safeParse(await archivedPrivateJson(result));
  if(!parsed.success||parsed.data.schoolId!==scope.schoolId||parsed.data.categoryId!==scope.categoryId||
    parsed.data.menuId!==menuId||parsed.data.servingOn!==day)throw new UnverifiedCanteenArchivedDisposition();
  return parsed.data;
}
