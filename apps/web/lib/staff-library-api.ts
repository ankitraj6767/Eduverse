import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import {
  LIBRARY_BATCH, libraryAccessionRecord, librarySearchParams, librarySearchTerm, staffLibraryBook, staffLibraryCopy,
  type newStaffBook, type StaffLibraryQuery, type changeStaffBook,
} from './staff-library-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/library/books';
const item = (school: string, book: string) => root(school) + '/' + z.uuid().parse(book);
const copyPath = (school: string, book: string) => item(school, book) + '/copies';
const query = (after?: string) => new URLSearchParams({limit: String(LIBRARY_BATCH + 1), ...(after ? {after: z.uuid().parse(after)} : {})});

export class UnverifiedStaffLibraryFilter extends Error {
  constructor() { super('The selected book lifecycle page could not be verified'); }
}

export async function staffLibraryBooks(token: string, school: string, view: StaffLibraryQuery) {
  const params = librarySearchParams({...view, search: view.search ? librarySearchTerm(view.search) : undefined});
  params.set('limit', String(LIBRARY_BATCH + 1));
  const reply = await response(root(school) + '?' + params, token);
  const schema = z.array(staffLibraryBook).max(LIBRARY_BATCH + 1);
  if (!view.state) return schema.parse(await reply.json());
  const media = reply.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase();
  if (reply.status !== 200 || reply.headers.has('Content-Range') || media !== 'application/json' ||
      !reply.headers.get('Cache-Control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store')) {
    void reply.body?.cancel().catch(() => {});
    throw new UnverifiedStaffLibraryFilter();
  }
  let raw: unknown;
  try { raw = await reply.json(); }
  catch { throw new UnverifiedStaffLibraryFilter(); }
  const rows = schema.safeParse(raw);
  if (!rows.success || rows.data.some(row => row.state !== view.state)) throw new UnverifiedStaffLibraryFilter();
  return rows.data;
}
export async function staffLibraryBookById(token: string, school: string, book: string) {
  const value = staffLibraryBook.parse(await (await response(item(school, book), token)).json());
  if (value.id !== book) throw new Error('Unexpected library book');
  return value;
}
export async function createStaffLibraryBook(token: string, school: string, input: z.output<typeof newStaffBook>) {
  const result = await response(root(school), token, input, 'POST');
  const value = staffLibraryBook.parse(await result.json());
  if (result.status !== 201 || value.state !== 'DRAFT' || value.revision !== 0 || value.title !== input.title || value.author !== input.author || value.isbn !== input.isbn)
    throw new Error('Draft creation not confirmed');
  return value;
}
export async function updateStaffLibraryBook(token: string, school: string, book: string, input: z.output<typeof changeStaffBook>) {
  const value = staffLibraryBook.parse(await (await response(item(school, book) + '/state', token, input, 'PUT')).json());
  if (value.id !== book || value.state !== input.state || value.revision !== input.expectedRevision + 1)
    throw new Error('Book state not confirmed');
  return value;
}
export async function staffLibraryCopies(token: string, school: string, book: string, after?: string) {
  return (await staffLibraryCopyPage(token,school,book,after)).rows;
}
export async function staffLibraryCopyPage(token:string,school:string,book:string,after?:string) {
  const reply=await response(copyPath(school,book)+'?'+query(after),token);
  const rows=z.array(staffLibraryCopy).max(LIBRARY_BATCH+1).parse(await reply.json());
  const mime=reply.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
  const cache=reply.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase());
  // Existing inventory reads keep their behavior; only a complete ordered page may mint a loan handoff.
  const verified=reply.status===200&&!reply.headers.has('content-range')&&mime==='application/json'&&cache?.includes('no-store')===true&&
    (!after||after===after.toLowerCase())&&rows.every((row,i)=>row.id===row.id.toLowerCase()&&
      row.id!=='00000000-0000-0000-0000-000000000000'&&row.id>(i===0?(after??''):rows[i-1]!.id));
  return {rows,verified};
}
export async function addStaffLibraryCopy(token: string, school: string, book: string, accessionCode: string) {
  const result = await response(copyPath(school, book), token, {accessionCode}, 'POST');
  const value = staffLibraryCopy.parse(await result.json());
  if (result.status !== 201 || value.status !== 'ACTIVE' || value.revision !== 0 || value.accessionCode !== accessionCode)
    throw new Error('Copy creation not confirmed');
  return value;
}
export async function retireStaffLibraryCopy(token: string, school: string, book: string,
    reviewed: Pick<z.output<typeof staffLibraryCopy>, 'id' | 'accessionCode' | 'revision'>) {
  const result = await response(copyPath(school, book) + '/' + z.uuid().parse(reviewed.id) + '/retire',
    token, {expectedRevision:reviewed.revision}, 'PUT');
  const mime = result.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase();
  const cache = result.headers.get('cache-control')?.trim().toLowerCase();
  // The native retirement endpoint returns a complete 200 with a plain no-store policy.
  if (result.status !== 200 || result.headers.has('content-range') || mime !== 'application/json' || cache !== 'no-store') {
    void result.body?.cancel().catch(() => {});
    throw new Error('Copy retirement not confirmed');
  }
  const value = staffLibraryCopy.parse(await result.json());
  if (value.id !== reviewed.id || value.accessionCode !== reviewed.accessionCode ||
      value.status !== 'RETIRED' || value.revision !== reviewed.revision + 1)
    throw new Error('Copy retirement not confirmed');
  return value;
}

export async function inspectStaffLibraryCopy(token:string,school:string,book:string,accessionCode:string) {
  // A deliberately read-only lookup; the private code is sent only in the body.
  const result=await response(copyPath(school,book)+'/lookup',token,{accessionCode},'POST');
  const mime=result.headers.get('content-type')?.split(';')[0]?.trim().toLowerCase();
  const cache=result.headers.get('cache-control')?.split(',').map(part=>part.trim().toLowerCase());
  if(result.status!==200||result.headers.has('content-range')||mime!=='application/json'||!cache?.includes('no-store')){
    void result.body?.cancel().catch(()=>{});
    throw new ApiError(502);
  }
  const body:unknown=await result.json().catch((error:unknown)=>{
    if(error instanceof SyntaxError)throw new ApiError(502);
    throw error;
  });
  const matched=libraryAccessionRecord.safeParse(body);
  if(!matched.success||matched.data.bookId!==book||matched.data.accessionCode!==accessionCode)throw new ApiError(502);
  return matched.data;
}
