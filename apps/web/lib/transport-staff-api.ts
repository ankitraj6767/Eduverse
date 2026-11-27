import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {TRANSPORT_PAGE,transportCapability,transportDetail,transportId,transportReadSearch,
  transportRoute,transportRoutesMatchScope,transportStop,transportCapabilityMatchesScope,type TransportReadScope,
  type createTransportRouteInput,type renameTransportInput,type saveTransportInput,type transportPublicationInput} from './transport-staff-contracts';

const base=(school:string)=>'/api/v1/schools/'+transportId.parse(school)+'/transport';
const routes=(school:string)=>base(school)+'/routes';
const item=(school:string,route:string)=>routes(school)+'/'+transportId.parse(route);
export async function staffTransportCapability(token:string,school:string,scope:TransportReadScope) {
  const value=transportCapability.parse(await (await response(base(school)+'/route-capabilities'+transportReadSearch(scope),token)).json());
  if(scope==='assigned'&&!transportCapabilityMatchesScope(value,scope))throw new ApiError(404);
  return value;
}
export async function staffTransportRoutes(token:string,school:string,scope:TransportReadScope,after?:string) {
  const query=transportReadSearch(scope,{limit:String(TRANSPORT_PAGE+1),...(after?{after:transportId.parse(after)}:{})});
  const rows=z.array(transportRoute).max(TRANSPORT_PAGE+1).parse(await (await response(routes(school)+query,token)).json());
  if(!transportRoutesMatchScope(rows,scope))throw new ApiError(404);
  if(rows.some((row,i)=>row.id<=(i?rows[i-1].id:after??'')))throw new Error('Unexpected route order');
  return rows;
}
export async function staffTransportDetail(token:string,school:string,route:string,scope:TransportReadScope) {
  const value=transportDetail.parse(await (await response(item(school,route)+transportReadSearch(scope),token)).json());
  if(!transportRoutesMatchScope([value.route],scope))throw new ApiError(404);
  if(value.route.id!==route)throw new Error('Unexpected transport route');
  return value;
}
export async function createTransportDraft(token:string,school:string,input:z.output<typeof createTransportRouteInput>) {
  const result=await response(routes(school),token,input,'POST');
  const value=transportRoute.parse(await result.json());
  if(result.status!==201||value.state!=='DRAFT'||value.revision!==0||value.label!==input.label||value.code!==input.code)
    throw new Error('Route draft not confirmed');
  return value;
}
export async function renameTransportDraft(token:string,school:string,route:string,code:string,input:z.output<typeof renameTransportInput>){
  const result=await response(item(school,route)+'/draft',token,input,'PUT');
  const value=transportRoute.parse(await result.json());
  if(result.status!==200||value.id!==route||value.code!==code||value.state!=='DRAFT'||value.revision!==input.expectedRevision+1||value.label!==input.label)
    throw new Error('Route rename not confirmed');
  return value;
}
export async function saveTransportStop(token:string,school:string,route:string,stop:string|undefined,
    expectedPosition:number,input:z.output<typeof saveTransportInput>){
  const result=await response(item(school,route)+'/stops'+(stop?'/'+transportId.parse(stop):''),token,input,stop?'PUT':'POST');
  const value=transportStop.parse(await result.json());
  if(result.status!==(stop?200:201)||(stop&&value.id!==stop)||value.position!==expectedPosition||
      value.label!==input.label||value.pickup!==input.pickup||value.dropOff!==input.dropOff)
    throw new Error('Exact stop save not confirmed');
  return value;
}
export async function changeTransportPublication(token:string,school:string,route:string,input:z.output<typeof transportPublicationInput>){
  const result=await response(item(school,route)+'/publication',token,input,'PUT');
  const value=transportRoute.parse(await result.json());
  if(result.status!==200||value.id!==route||value.state!==input.state||value.revision!==input.expectedRevision+1)
    throw new Error('Route publication not confirmed');
  return value;
}
