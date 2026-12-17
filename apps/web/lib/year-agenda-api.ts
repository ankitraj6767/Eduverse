import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { response } from './api.ts';
import { CALENDAR_EVENT_PAGE, calendarEventSchema } from './calendar-event-contracts.ts';
import { academicYearSchema, schoolIdSchema } from './contracts.ts';
import { hasBareNoStore } from './private-response-cache.ts';
import { selectYearAgendaPage, YearAgendaUnavailable, yearAgendaScope, type YearAgendaScope } from './year-agenda-contracts.ts';

const TTL='10m';
const issuer='eduverse-web';
const audience='eduverse-academic-year-agenda-v1';
const claims=z.strictObject({ actor:z.string().regex(/^[0-9a-f]{64}$/), scope:yearAgendaScope, after:schoolIdSchema });
const verifiedClaims=claims.extend({iss:z.literal(issuer),aud:z.literal(audience),iat:z.number().int(),exp:z.number().int()});
const fingerprint=(token:string)=>createHash('sha256').update(token).digest('hex');
const schoolPath=(school:string)=>'/api/v1/schools/'+schoolIdSchema.parse(school);

export async function signYearAgendaNext(key:Uint8Array,token:string,scope:YearAgendaScope,after:string){
  return new EncryptJWT(claims.parse({ actor:fingerprint(token),scope,after }))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime(TTL).encrypt(key);
}
export async function openYearAgendaNext(key:Uint8Array,token:string,scope:YearAgendaScope,ticket:string){
  if(ticket.length>1900)return null;
  try{
    const {payload}=await jwtDecrypt(ticket,key,{issuer,audience,
      keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:TTL});
    const {actor,scope:actual,after}=verifiedClaims.parse(payload);
    return actor===fingerprint(token)&&scope.school===actual.school&&scope.year===actual.year&&
      scope.yearStart===actual.yearStart&&scope.yearEnd===actual.yearEnd&&scope.from===actual.from&&scope.to===actual.to?after:null;
  }catch{return null;}
}

async function readYearAgendaJson(reply:Response,limit:number,privatePage:boolean){
  const type=reply.headers.get('content-type')?.trim()??'';
  if(reply.status!==200||reply.headers.has('content-range')||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(type)||
    (privatePage&&!hasBareNoStore(reply.headers.get('cache-control')))||!reply.body){
    void reply.body?.cancel().catch(()=>{});
    throw new YearAgendaUnavailable();
  }
  const reader=reply.body.getReader(),decode=new TextDecoder('utf-8',{fatal:true});
  let bytes=0,text='';
  try{
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      bytes+=value.byteLength;
      if(bytes>limit)throw new YearAgendaUnavailable();
      text+=decode.decode(value,{stream:true});
    }
    return JSON.parse(text+decode.decode()) as unknown;
  }catch{throw new YearAgendaUnavailable();}
  finally{void reader.cancel().catch(()=>{});reader.releaseLock();}
}

export async function readYearAgendaBasis(token:string,school:string,yearId:string){
  const selected=schoolIdSchema.parse(yearId);
  const reply=await response(schoolPath(school)+'/academic-years',token);
  // This existing year catalogue is a bounded array; it is not an exact-ID endpoint.
  const years=z.array(academicYearSchema).max(200).refine(rows=>
    rows.every(row=>row.startsOn<=row.endsOn)&&new Set(rows.map(row=>row.id.toLowerCase())).size===rows.length)
    .safeParse(await readYearAgendaJson(reply,256*1024,false));
  if(!years.success)throw new YearAgendaUnavailable();
  return years.data.find(row=>row.id===selected)??null;
}
export async function readYearAgendaPage(token:string,scope:YearAgendaScope,after?:string){
  const exact=yearAgendaScope.parse(scope);
  const query=new URLSearchParams({from:exact.from,to:exact.to,limit:String(CALENDAR_EVENT_PAGE+1),
    ...(after?{after:schoolIdSchema.parse(after)}:{})});
  const reply=await response(schoolPath(exact.school)+'/calendar-events?'+query,token);
  const rows=z.array(calendarEventSchema).max(CALENDAR_EVENT_PAGE+1).safeParse(await readYearAgendaJson(reply,96*1024,true));
  if(!rows.success)throw new YearAgendaUnavailable();
  return selectYearAgendaPage(rows.data,exact,after);
}
