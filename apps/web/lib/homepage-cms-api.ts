import 'server-only';
import {response} from './api';
import {homepageCmsDiscovery,homepageCmsReceipt,homepageCmsWorkspace,homepageDraftUpdate,homepageId,homepagePublicationUpdate,
  type HomepageCmsChange,type HomepageDraftUpdate,type HomepagePublicationUpdate} from './homepage-cms-contracts';

const path=(school:string)=>'/api/v1/schools/'+homepageId.parse(school)+'/website/homepage';
export async function getHomepageCmsDiscovery(token:string,school:string){
  return homepageCmsDiscovery.parse(await(await response(path(school)+'/capabilities',token)).json());
}
export async function getHomepageCmsWorkspace(token:string,school:string){
  return homepageCmsWorkspace.parse(await(await response(path(school),token)).json());
}
export async function saveHomepageCmsDraft(token:string,school:string,raw:HomepageDraftUpdate){
  const input=homepageDraftUpdate.parse(raw);
  const res=await response(path(school)+'/draft',token,input,'PUT');
  const receipt=homepageCmsReceipt.parse(await res.json());
  if(res.status!==200||receipt.revision!==input.expectedRevision+1||!receipt.snapshotId)throw Error('Homepage draft was not confirmed');
  return receipt;
}
export async function changeHomepageCmsPublication(token:string,school:string,change:HomepageCmsChange,raw:HomepagePublicationUpdate){
  const input=homepagePublicationUpdate.parse(raw);
  const res=await response(path(school)+'/'+change,token,input,'PUT');
  const receipt=homepageCmsReceipt.parse(await res.json());
  if(res.status!==200||receipt.revision!==input.expectedRevision+1||
    receipt.snapshotId!==(change==='publish'?input.snapshotId:null))throw Error('Homepage publication was not confirmed');
  return receipt;
}
