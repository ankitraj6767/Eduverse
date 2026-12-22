import 'server-only';
import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { response } from './api';
import { boundedDocumentBody, DOCUMENT_PAGE_SIZE, documentStatus } from './admission-document-content-contracts';
import { schoolIdSchema } from './contracts';

export const DOCUMENT_STATUS_PAGE = DOCUMENT_PAGE_SIZE;
export const ADMISSION_DOCUMENTS_MANAGE = 'admissions.documents.manage';
const canonicalUuid = schoolIdSchema.transform(value => value.toLowerCase());
const statusTicket = z.string().min(32).max(1400).regex(/^[A-Za-z0-9_.-]+$/);
const statusAudience = 'eduverse-admission-document-status-v1';
const statusTtl = 300;
const statusClaims = z.object({ school:canonicalUuid, caseId:canonicalUuid, slot:canonicalUuid, viewer:z.string().regex(/^[0-9a-f]{64}$/) });
const tokenBinding = (token: string) => createHash('sha256').update(token).digest('hex');
const afterRevision = z.string().regex(/^(0|[1-9]\d{0,15})$/).refine(value => Number.isSafeInteger(Number(value)));
const custodyUuid = canonicalUuid.refine(value=>value!=='00000000-0000-0000-0000-000000000000');
const custodyAudience='eduverse-admission-document-custody-evidence-v1';
const custodyClaims=z.strictObject({school:custodyUuid,caseId:custodyUuid,slot:custodyUuid,viewer:z.string().regex(/^[0-9a-f]{64}$/)});
export const documentCustodyQuery=z.strictObject({
  selection:statusTicket,after:canonicalUuid.optional(),caseListAfter:canonicalUuid.optional(),revisionAfter:afterRevision.optional(),
});
export const documentRegisterQuery = z.strictObject({
  after: canonicalUuid.optional(), slot: statusTicket.optional(), caseListAfter: canonicalUuid.optional(), revisionAfter: afterRevision.optional(),
});

export type DocumentRegisterQuery = z.output<typeof documentRegisterQuery>;
export function documentRegisterPaths(school: string, caseId: string, query: DocumentRegisterQuery) {
  const casePath = '/workspace/' + schoolIdSchema.parse(school) + '/admissions/' + schoolIdSchema.parse(caseId);
  const caseContext = new URLSearchParams();
  if (query.caseListAfter) caseContext.set('caseListAfter', query.caseListAfter);
  if (query.revisionAfter !== undefined) caseContext.set('revisionAfter', query.revisionAfter);
  const documentPage = (after?: string, slot?: string) => {
    const page = new URLSearchParams(caseContext);
    if (after) page.set('after', canonicalUuid.parse(after));
    if (slot) page.set('slot', statusTicket.parse(slot));
    return casePath + '/documents' + (page.size ? '?' + page : '');
  };
  const caseReturnPath = (documentAfter?: string) => {
    const returned = new URLSearchParams(caseContext);
    if (documentAfter) returned.set('documentAfter', canonicalUuid.parse(documentAfter));
    return casePath + (returned.size ? '?' + returned : '');
  };
  const custodyPage = (after: string|undefined, selection: string) => {
    const page=new URLSearchParams(caseContext);
    if(after) page.set('after',canonicalUuid.parse(after));
    page.set('selection',statusTicket.parse(selection));
    return casePath+'/documents/custody?'+page;
  };
  return { caseReturnPath, documentPage, custodyPage };
}

export class UnverifiedAdmissionDocumentRegister extends Error {
  constructor() { super('Unverified admission document status page'); }
}

export function sealDocumentStatusSelection(key: Uint8Array, token: string, school: string, caseId: string, slot: string) {
  return new EncryptJWT(statusClaims.parse({school,caseId,slot,viewer:tokenBinding(token)}))
    .setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience(statusAudience).setIssuedAt()
    .setExpirationTime(Math.floor(Date.now()/1000)+statusTtl).encrypt(key);
}

export async function openDocumentStatusSelection(key: Uint8Array, token: string, school: string, caseId: string, ticket: string) {
  if (!statusTicket.safeParse(ticket).success) return null;
  try {
    const {payload} = await jwtDecrypt(ticket,key,{
      issuer:'eduverse-web',audience:statusAudience, keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],
      requiredClaims:['iat','exp'],maxTokenAge:statusTtl,
    });
    const parsed = statusClaims.safeParse(payload);
    if (!parsed.success) return null;
    const claims = parsed.data;
    return claims.viewer===tokenBinding(token) && claims.school===canonicalUuid.parse(school) &&
      claims.caseId===canonicalUuid.parse(caseId) ? claims.slot : null;
  } catch { return null; }
}

// A checked upload/scan status is not an authority or token for custody
// evidence; a separate opaque audience binds one deliberate next selection.
export async function sealDocumentCustodySelection(key:Uint8Array,token:string,school:string,caseId:string,slot:string){
  const claims=custodyClaims.safeParse({school,caseId,slot,viewer:tokenBinding(token)});
  if(!claims.success)return null;
  return new EncryptJWT(claims.data).setProtectedHeader({alg:'dir',enc:'A256GCM'})
    .setIssuer('eduverse-web').setAudience(custodyAudience).setIssuedAt()
    .setExpirationTime(Math.floor(Date.now()/1000)+statusTtl).encrypt(key);
}

export async function openDocumentCustodySelection(key:Uint8Array,token:string,school:string,caseId:string,ticket:string){
  if(!statusTicket.safeParse(ticket).success)return null;
  try{
    const {payload}=await jwtDecrypt(ticket,key,{issuer:'eduverse-web',audience:custodyAudience,
      keyManagementAlgorithms:['dir'],contentEncryptionAlgorithms:['A256GCM'],requiredClaims:['iat','exp'],maxTokenAge:statusTtl});
    // JOSE has already verified these registered claims; allow exactly
    // those and the four application claims, not arbitrary extra claims.
    const parsed=custodyClaims.extend({iss:z.literal('eduverse-web'),aud:z.literal(custodyAudience),
      iat:z.number().int(),exp:z.number().int()}).safeParse(payload);
    if(!parsed.success)return null;
    const claims=parsed.data;
    return claims.viewer===tokenBinding(token)&&claims.school===custodyUuid.parse(school)&&
      claims.caseId===custodyUuid.parse(caseId)?claims.slot:null;
  }catch{return null;}
}

const recordedCustodyEvidence=z.strictObject({
  recordedState:z.enum(['PENDING','SCANNING','CLEAN','QUARANTINED']),
  bindingEvidence:z.enum(['UNBOUND','RECORDED']),
  matchingVerdictEvidence:z.enum(['NOT_BOUND','NO_MATCHING_VERDICT','CLEAN_ONLY','NON_CLEAN_PRESENT']),
  syntheticMetadataEvidence:z.enum(['NOT_INSPECTED','MATCHING_VERSION','OTHER_VERSION','NO_LOCAL_RECORD']),
}).refine(value=>{
  const unbound=value.bindingEvidence==='UNBOUND';
  return unbound===(value.recordedState==='PENDING')&&unbound===(value.matchingVerdictEvidence==='NOT_BOUND')&&
    (!unbound||value.syntheticMetadataEvidence!=='MATCHING_VERSION');
});
export type RecordedCustodyEvidence=z.output<typeof recordedCustodyEvidence>;

export async function exactAdmissionDocumentCustodyEvidence(token:string,school:string,caseId:string,slot:string){
  const path='/api/v1/schools/'+custodyUuid.parse(school)+'/admission-cases/'+custodyUuid.parse(caseId)+
    '/documents/'+custodyUuid.parse(slot)+'/custody-evidence';
  const result=await response(path,token);
  const media=result.headers.get('content-type')?.trim();
  if(result.status!==200||result.headers.has('content-range')||
    result.headers.get('cache-control')?.trim().toLowerCase()!=='no-store'||
    !media||!/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(media)){
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedAdmissionDocumentRegister();
  }
  try{
    const text=new TextDecoder('utf-8',{fatal:true}).decode(await boundedDocumentBody(result,1024));
    // Native enum fields are fixed ASCII scalars. Reject duplicate properties,
    // escapes, nested values and unknown keys before projecting any evidence.
    const pair='"[A-Za-z]+"\\s*:\\s*"[A-Z_]+"';
    const flat=new RegExp('^\\s*\\{\\s*'+pair+'(?:\\s*,\\s*'+pair+'){3}\\s*\\}\\s*$');
    const fields=[...text.matchAll(/"([A-Za-z]+)"\s*:/g)].map(field=>field[1]);
    if(!flat.test(text)||new Set(fields).size!==4)throw new UnverifiedAdmissionDocumentRegister();
    return recordedCustodyEvidence.parse(JSON.parse(text));
  }catch{
    void result.body?.cancel().catch(()=>{});
    throw new UnverifiedAdmissionDocumentRegister();
  }
}

function documentStatusPath(school: string, caseId: string) {
  return '/api/v1/schools/' + schoolIdSchema.parse(school) + '/admission-cases/' + schoolIdSchema.parse(caseId) + '/documents?';
}

function precedingDocumentCursor(slot: string) {
  const value = BigInt('0x' + slot.replaceAll('-', ''));
  if (value === 0n) return undefined;
  const hex = (value - 1n).toString(16).padStart(32, '0');
  // PostgreSQL's UUID keyset order is bytewise. This internal cursor can have
  // non-RFC version/variant bits across a boundary; native accepts UUID keys.
  return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
}

function requireCompleteDocumentStatusJson(result: Response) {
  const type = result.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase();
  if (result.status !== 200 || type !== 'application/json' || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new UnverifiedAdmissionDocumentRegister();
  }
}

export async function exactAdmissionDocumentStatus(token: string, school: string, caseId: string, rawSlot: string) {
  const slot = canonicalUuid.parse(rawSlot);
  const after = precedingDocumentCursor(slot);
  const search = new URLSearchParams({limit:'1', ...(after ? {after} : {})});
  const result = await response(documentStatusPath(school,caseId) + search, token);
  requireCompleteDocumentStatusJson(result);
  const rows = z.array(documentStatus).length(1).safeParse(await result.json());
  const row = rows.success ? rows.data[0] : undefined;
  if (!row || row.id.toLowerCase() !== slot) throw new UnverifiedAdmissionDocumentRegister();
  return row;
}

export async function admissionDocumentRegister(token: string, school: string, caseId: string, after?: string) {
  const search = new URLSearchParams({limit: String(DOCUMENT_STATUS_PAGE + 1)});
  const cursor = after ? canonicalUuid.parse(after) : undefined;
  if (cursor) search.set('after', cursor);
  const result = await response(documentStatusPath(school,caseId) + search, token);
  requireCompleteDocumentStatusJson(result);
  const rows = z.array(documentStatus).max(DOCUMENT_STATUS_PAGE + 1).safeParse(await result.json());
  if (!rows.success) throw new UnverifiedAdmissionDocumentRegister();
  // One complete bounded page, including lookahead. PostgreSQL's ascending
  // UUID order is equivalent to comparing lowercase canonical hex strings.
  let previous = cursor ?? '';
  for (const row of rows.data) {
    const current = row.id.toLowerCase();
    if (current <= previous) throw new UnverifiedAdmissionDocumentRegister();
    previous = current;
  }
  return rows.data;
}
