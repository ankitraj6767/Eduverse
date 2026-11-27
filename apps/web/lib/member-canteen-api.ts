import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { MEMBER_CANTEEN_PAGE,memberCanteenCaps,memberCanteenMenu,orderedCanteenPage,type CanteenRange } from './member-canteen-contracts';

const base=(school:string)=>'/api/v1/schools/'+z.uuid().parse(school)+'/my-canteen';
export async function getMemberCanteenCaps(token:string,school:string){
  return memberCanteenCaps.parse(await(await response(base(school)+'/capabilities',token)).json());
}
export async function getPublishedCanteenMenus(token:string,school:string,range:CanteenRange,after?:string){
  const query=new URLSearchParams({from:range.from,to:range.to,limit:String(MEMBER_CANTEEN_PAGE+1),...(after?{after:z.uuid().parse(after)}:{})});
  const rows=z.array(memberCanteenMenu).max(MEMBER_CANTEEN_PAGE+1)
    .parse(await(await response(base(school)+'/menus?'+query,token)).json());
  if(!orderedCanteenPage(rows,range,after))throw new Error('Unexpected published canteen page');
  return rows;
}
export async function getPublishedCanteenMenu(token:string,school:string,menu:string,expectedDay:string){
  const row=memberCanteenMenu.parse(await(await response(base(school)+'/menus/'+z.uuid().parse(menu),token)).json());
  if(row.id!==menu||row.servingOn!==expectedDay)throw new Error('Unexpected exact canteen snapshot');
  return row;
}
