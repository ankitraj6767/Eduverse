import 'server-only';

import {response} from './api';
import {classAgenda,classAgendaRange,classAgendaScope,exactClassAgenda,type ClassAgendaRange,type ClassAgendaScope} from './class-agenda-contracts';

export async function fetchClassAgenda(token:string,rawScope:ClassAgendaScope,rawRange:ClassAgendaRange) {
  const {school,year,cls}=classAgendaScope.parse(rawScope);
  const range=classAgendaRange.parse(rawRange);
  const path='/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/agenda?'+new URLSearchParams(range);
  const result=classAgenda.parse(await(await response(path,token)).json());
  if(!exactClassAgenda(result,range))throw Error('Unexpected exact class agenda.');
  return result;
}
