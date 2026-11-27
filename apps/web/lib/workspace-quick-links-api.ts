import 'server-only';

import {response} from './api';
import {quickLinkConfiguration,quickLinkInput,quickLinkSchool,visibleQuickLinks,type QuickLinkInput} from './workspace-quick-links-contracts';

const root=(school:string)=>'/api/v1/schools/'+quickLinkSchool.parse(school)+'/workspace-quick-links';
export async function getEffectiveQuickLinks(token:string,school:string) {
  return visibleQuickLinks.parse(await(await response(root(school),token)).json());
}
export async function getQuickLinkConfiguration(token:string,school:string) {
  return quickLinkConfiguration.parse(await(await response(root(school)+'/configuration',token)).json());
}
export async function saveQuickLinkConfiguration(token:string,school:string,raw:QuickLinkInput) {
  const body=quickLinkInput.parse(raw);
  const res=await response(root(school)+'/configuration',token,body,'PUT');
  if(res.status!==200)throw Error('Unconfirmed workspace quick link result.');
  return quickLinkConfiguration.parse(await res.json());
}
