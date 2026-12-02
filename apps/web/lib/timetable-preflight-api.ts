import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {academicClassSchema,schoolIdSchema} from './contracts';
import {periodSchema,termSchema} from './curriculum-contracts';
import {MAX_PREFLIGHT_TERMS,PERIOD_LIST_LIMIT,TERM_LIST_LIMIT,windowsShareWeekday,
  type TimetableProposal,type TimetableTermScope} from './timetable-preflight-contracts';

export class IncompleteTimetablePreflight extends Error {}
const classPath=(school:string,scope:TimetableTermScope)=>'/api/v1/schools/'+schoolIdSchema.parse(school)+
  '/academic-years/'+schoolIdSchema.parse(scope.year)+'/classes/'+schoolIdSchema.parse(scope.class);
async function get(token:string,path:string){
  const result=await response(path,token);
  if(result.status!==200||result.headers.has('Content-Range')){
    await result.body?.cancel().catch(()=>{});
    throw new IncompleteTimetablePreflight();
  }
  return result.json().catch(()=>{throw new IncompleteTimetablePreflight();}) as Promise<unknown>;
}
function unique<T extends {id:string}>(rows:T[]){
  if(new Set(rows.map(row=>row.id.toLowerCase())).size!==rows.length)throw new IncompleteTimetablePreflight();
  return rows;
}
export function isPreflightUnavailable(error:unknown){
  return error instanceof IncompleteTimetablePreflight||error instanceof z.ZodError||
    error instanceof ApiError&&(error.status===429||error.status>=500)||
    error instanceof DOMException&&error.name==='TimeoutError';
}

export async function preflightClass(token:string,school:string,scope:TimetableTermScope){
  const path='/api/v1/schools/'+schoolIdSchema.parse(school)+'/academic-years/'+schoolIdSchema.parse(scope.year)+'/classes';
  const rows=unique(z.array(academicClassSchema).max(400).parse(await get(token,path)));
  if(rows.some(row=>row.yearId!==scope.year))throw new IncompleteTimetablePreflight();
  return rows.find(row=>row.id===scope.class)??null;
}

type Term=z.output<typeof termSchema>;
export async function preflightTerms(token:string,school:string,scope:TimetableTermScope){
  return unique(z.array(termSchema).max(TERM_LIST_LIMIT).parse(await get(token,classPath(school,scope)+'/timetable-terms')));
}
export async function observedClassConflicts(token:string,school:string,scope:TimetableTermScope,selected:Term,terms:Term[],proposal:TimetableProposal){
  const relevant=[selected,...terms.filter(term=>term.id!==selected.id&&windowsShareWeekday(term,selected,proposal.weekday))];
  const reviewed=await Promise.all(relevant.slice(0,MAX_PREFLIGHT_TERMS).map(async term=>{
    const url=classPath(school,scope)+'/terms/'+schoolIdSchema.parse(term.id)+'/timetable';
    const rows=await get(token,url).then(body=>unique(z.array(periodSchema).max(PERIOD_LIST_LIMIT).parse(body)))
      .catch((error:unknown)=>{if(isPreflightUnavailable(error))return null;throw error;});
    return {term,complete:rows!==null&&rows.length<PERIOD_LIST_LIMIT,
      collisions:(rows??[]).filter(row=>row.weekday===Number(proposal.weekday)&&row.startsAt<proposal.endsAt&&row.endsAt>proposal.startsAt)};
  }));
  return {reviewed,complete:terms.length<TERM_LIST_LIMIT&&relevant.length<=MAX_PREFLIGHT_TERMS&&reviewed.every(row=>row.complete)};
}
