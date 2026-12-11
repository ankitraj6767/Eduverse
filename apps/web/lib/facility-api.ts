import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { hasBareNoStore } from './private-response-cache';
import { readOwnCancellationPrivateJson } from './facility-own-cancellation';
import { FACILITY_PAGE, facilityCaps, facilityCategory, facilityId, facilityItem, facilityReceipt,
  facilityReservation, facilityReservationPredecessor, orderedFacilities, type FacilityChoice, type FacilityReview, type KnownFacility } from './facility-contracts';

const base = (school: string) => '/api/v1/schools/' + facilityId.parse(school) + '/facilities';
const categories = (school: string) => base(school) + '/categories';
const category = (school: string, id: string) => categories(school) + '/' + facilityId.parse(id);
const items = (school: string, id: string) => category(school, id) + '/items';
const facility = (school: string, target: KnownFacility) => items(school, target.category) + '/' + facilityId.parse(target.facility);
const reservations = (school: string, target: KnownFacility) => facility(school, target) + '/reservations';
const paged = (path: string, after?: string, filter: Record<string, string> = {}) =>
  path + '?' + new URLSearchParams({ ...filter, limit: String(FACILITY_PAGE + 1), ...(after ? { after } : {}) });
export async function getFacilityCapabilities(token: string, school: string) {
  return facilityCaps.parse(await (await response(base(school) + '/capabilities', token)).json());
}
export async function getFacilityCategories(token: string, school: string, after?: string) {
  const rows = z.array(facilityCategory).max(FACILITY_PAGE + 1).parse(await (await response(paged(categories(school), after), token)).json());
  if (!orderedFacilities(rows, after)) throw new Error('Unexpected facility category page');
  return rows;
}
export async function getFacilityItems(token: string, school: string, id: string, after?: string) {
  const rows = z.array(facilityItem).max(FACILITY_PAGE + 1).parse(await (await response(paged(items(school, id), after), token)).json());
  if (!orderedFacilities(rows, after) || rows.some(({ categoryId }) => categoryId !== id)) throw new Error('Unexpected exact facility page');
  return rows;
}
export class FacilityItemReadUnavailable extends Error {}
export async function getFacilityItem(token: string, school: string, target: KnownFacility) {
  const responseBody = await response(facility(school, target), token);
  if (responseBody.status !== 200 || responseBody.headers.has('content-range')) {
    void responseBody.body?.cancel().catch(() => {});
    throw new FacilityItemReadUnavailable();
  }
  const raw: unknown = await responseBody.json().catch(() => { throw new FacilityItemReadUnavailable(); });
  const result = facilityItem.safeParse(raw);
  if (!result.success) throw new FacilityItemReadUnavailable();
  if (result.data.id !== target.facility || result.data.categoryId !== target.category) throw new Error('Unexpected exact facility');
  return result.data;
}
export async function getFacilityReservations(token: string, school: string, target: KnownFacility, from: string, to: string, after?: string) {
  const result = await response(paged(reservations(school, target), after, { from, to }), token);
  requireCompleteFacilitySchedule(result);
  const rows = z.array(facilityReservation).max(FACILITY_PAGE + 1).parse(await result.json());
  if (!orderedFacilities(rows, after)) throw new Error('Unexpected exact facility schedule');
  return rows;
}
export class FacilityReservationReadUnavailable extends Error {}

function requireCompleteFacilitySchedule(result:Response){
  const type=result.headers.get('Content-Type')?.split(';')[0]?.trim().toLowerCase();
  if(result.status!==200||result.headers.has('Content-Range')||type!=='application/json'||
    !result.headers.get('Cache-Control')?.split(',').some(flag=>flag.trim().toLowerCase()==='no-store')){
    void result.body?.cancel().catch(()=>{});
    throw new FacilityReservationReadUnavailable();
  }
}

/** Native timetable keeps cancelled records. No scans or inference from another booking. */
export async function readExactFacilityReservation(token:string, school:string,
    choice:Extract<FacilityChoice,{kind:'booked-reservation'|'schedule-reservation'}>){
  const day=choice.startsAt.slice(0,10), after=facilityReservationPredecessor(choice.reservation);
  const {from,to}=choice.kind==='schedule-reservation'?choice:{from:day,to:day};
  const params=new URLSearchParams({from,to,limit:'1',...(after?{after}:{})});
  const result=await response(reservations(school,choice)+'?'+params,token);
  requireCompleteFacilitySchedule(result);
  const reader=result.body?.getReader();
  if(!reader)throw new FacilityReservationReadUnavailable();
  let raw:unknown;
  try{
    const decoder=new TextDecoder('utf-8',{fatal:true});
    let length=0,text='';
    for(;;){
      const {done,value}=await reader.read();
      if(done)break;
      length+=value.byteLength;
      if(length>4096)throw new FacilityReservationReadUnavailable();
      text+=decoder.decode(value,{stream:true});
    }
    raw=JSON.parse(text+decoder.decode());
  }catch{
    throw new FacilityReservationReadUnavailable();
  }finally{
    await reader.cancel().catch(()=>{});
    reader.releaseLock();
  }
  const rows=z.array(facilityReservation).max(1).safeParse(raw);
  if(!rows.success||!orderedFacilities(rows.data,after??undefined))throw new FacilityReservationReadUnavailable();
  const row=rows.data[0];
  if(!row||row.id!==choice.reservation)return null;
  const offset=(time:string)=>time.endsWith('Z')?'+00:00':time.slice(-6);
  const matches=(original:string,current:string)=>Date.parse(original)===Date.parse(current)&&offset(original)===offset(current);
  if(row.timezone!==choice.recordedZone||!matches(choice.startsAt,row.startsAt)||!matches(choice.endsAt,row.endsAt))
    throw new FacilityReservationReadUnavailable();
  return row;
}
export type FacilityOverlapPreview = 'overlap' | 'none-returned' | 'unverified';

const exactStoredMinute = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::00(?:\.0+)?)?(?:Z|[+-]\d{2}:\d{2})$/;

/** A bounded ordinary schedule observation, never approval, a hold, or proof the facility is open. */
export async function readFacilityOverlap(token: string, school: string, draft:
    Pick<Extract<FacilityReview, { kind: 'book' }>, 'category' | 'facility' | 'startsAt' | 'endsAt'>): Promise<FacilityOverlapPreview> {
  // Exact booking proposals end on their start day, or at next midnight (exclusive).
  const day = draft.startsAt.slice(0, 10);
  const res = await response(paged(reservations(school, draft), undefined, { from: day, to: day }), token);
  const reader = res.body?.getReader();
  if (!reader) return 'unverified';
  try {
    const contentType = res.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
    if (res.status !== 200 || res.headers.has('content-range') || contentType !== 'application/json' ||
      !res.headers.get('cache-control')?.split(',').some((flag) => flag.trim().toLowerCase() === 'no-store')) return 'unverified';
    const decoder = new TextDecoder('utf-8', { fatal: true });
    let bytes = 0, body = '';
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      bytes += value.byteLength;
      if (bytes > 16_384) return 'unverified';
      body += decoder.decode(value, { stream: true });
    }
    const rows = z.array(facilityReservation).max(FACILITY_PAGE + 1).parse(JSON.parse(body + decoder.decode()));
    if (!orderedFacilities(rows) || rows.some(({ startsAt, endsAt }) =>
      !exactStoredMinute.test(startsAt) || !exactStoredMinute.test(endsAt))) return 'unverified';
    const start = Date.parse(draft.startsAt), end = Date.parse(draft.endsAt);
    if (rows.some((row) => row.state === 'BOOKED' && Date.parse(row.startsAt) < end && Date.parse(row.endsAt) > start))
      return 'overlap';
    return rows.length > FACILITY_PAGE ? 'unverified' : 'none-returned';
  } catch {
    return 'unverified';
  } finally {
    await reader.cancel().catch(() => {});
    reader.releaseLock();
  }
}
export async function submitFacilityChange(token: string, school: string, change: FacilityReview) {
  const res = change.kind === 'category-new'
    ? await response(categories(school), token, { code: change.code, label: change.label }, 'POST')
    : change.kind === 'category-edit'
      ? await response(category(school, change.category), token, { label: change.label, enabled: change.enabled, expectedRevision: change.expectedRevision }, 'PUT')
      : change.kind === 'facility-new'
        ? await response(items(school, change.category), token, { code: change.code, label: change.label, capacity: change.capacity }, 'POST')
        : change.kind === 'facility-details'
          ? await response(facility(school, change) + '/details', token, { label: change.label, capacity: change.capacity, expectedRevision: change.expectedRevision }, 'PUT')
          : change.kind === 'facility-state'
            ? await response(facility(school, change) + '/state', token, { state: change.state, expectedRevision: change.expectedRevision }, 'PUT')
            : change.kind === 'book'
              ? await response(reservations(school, change), token, { startsAt: change.startsAt, endsAt: change.endsAt, operationId: change.operation }, 'POST')
              : await response(reservations(school, change) + '/' + change.reservation + '/cancellation', token, { expectedRevision: 0 }, 'PUT');
  if (change.kind === 'book') {
    const type = res.headers.get('Content-Type')?.split(';')[0]?.trim().toLowerCase();
    if (![200, 201].includes(res.status) || res.headers.has('Content-Range') || type !== 'application/json' ||
        !hasBareNoStore(res.headers.get('Cache-Control'))) {
      void res.body?.cancel().catch(() => {});
      throw new Error('Incomplete private facility reservation receipt');
    }
  }
  // Stock cancellation and its own-status read use the same bounded private JSON envelope.
  const receipt = change.kind === 'cancel'
    ? facilityReceipt.strict().parse(await readOwnCancellationPrivateJson(res))
    : facilityReceipt.parse(await res.json());
  if (change.kind === 'book') {
    if (receipt.revision !== 0) throw new Error('Unexpected facility reservation receipt');
  } else if (change.kind === 'category-new' || change.kind === 'facility-new') {
    if (res.status !== 201 || receipt.revision !== 0) throw new Error('Unexpected facility creation receipt');
  } else if (change.kind === 'cancel') {
    if (res.status !== 200 || receipt.id !== change.reservation || receipt.revision !== 1) throw new Error('Unexpected cancellation receipt');
  } else {
    const exact = change.kind === 'category-edit' ? change.category : change.facility;
    if (res.status !== 200 || receipt.id !== exact || ![change.expectedRevision, change.expectedRevision + 1].includes(receipt.revision))
      throw new Error('Unexpected revision receipt');
  }
  return { ...receipt, replay: change.kind === 'book' && res.status === 200,
    unchanged: 'expectedRevision' in change && receipt.revision === change.expectedRevision };
}
