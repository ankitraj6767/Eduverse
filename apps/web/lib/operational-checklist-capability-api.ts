import 'server-only';
import {response} from './api';
import {operationalChecklistCapabilities,operationalChecklistSchool} from './operational-checklist-capability-contracts';

export const operationalChecklistApiBase=(school:string)=>'/api/v1/schools/'+operationalChecklistSchool.parse(school)+'/operational-checklists';
export async function getOperationalChecklistCapabilities(token:string,school:string){
  return operationalChecklistCapabilities.parse(await(await response(operationalChecklistApiBase(school)+'/capabilities',token)).json());
}
