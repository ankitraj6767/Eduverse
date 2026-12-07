'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError } from '../../../../lib/api';
import { appOrigin } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { addStaffLibraryCopy, createStaffLibraryBook, inspectStaffLibraryCopy, retireStaffLibraryCopy, staffLibraryBookById, staffLibraryCopyPage, updateStaffLibraryBook } from '../../../../lib/staff-library-api';
import { LIBRARY_BATCH, changeStaffBook, newStaffBook, newStaffCopy, retireStaffCopy, staffBookTransitions, type LibraryAccessionRecord } from '../../../../lib/staff-library-contracts';
import { libraryAccess } from './access';

export type LibraryChange = {kind: 'idle' | 'error' | 'conflict' | 'success'; message?: string; created?: string};
const denied: LibraryChange = {kind:'error', message:'This change is not allowed in the selected school library.'};
const stale: LibraryChange = {kind:'conflict', message:'This record changed or is no longer available. Reload before making another change.'};
function failed(error: unknown, conflict: LibraryChange = stale): LibraryChange {
  if (error instanceof ApiError) {
    if (error.status === 401) return {kind:'error', message:'Sign in again before making a change.'};
    if (error.status === 403 || error.status === 404) return denied;
    if (error.status === 409) return conflict;
    if (error.status === 400) return {kind:'error', message:'Check the supplied library metadata and try again.'};
  }
  return {kind:'conflict', message:'The server did not confirm the change. Check the catalogue before trying again.'};
}
const originAuthorized = async () => (await headers()).get('origin') === appOrigin();

export async function newLibraryBook(rawSchool: string, form: FormData): Promise<LibraryChange> {
  if (!await originAuthorized()) return denied;
  const input = newStaffBook.safeParse({
    title: form.get('title'), author: typeof form.get('author') === 'string' ? String(form.get('author')).trim() : undefined,
    isbn: form.get('isbn'),
  });
  if (!input.success) return {kind:'error', message: input.error.issues.some((issue) => issue.path[0] === 'isbn') ?
    'Enter a valid ISBN-10 or ISBN-13, or leave ISBN blank.' : 'Enter a title and optional author as plain text.'};
  const access = await libraryAccess(rawSchool, true);
  try {
    const saved = await createStaffLibraryBook(access.token, access.school.id, input.data);
    revalidatePath(access.base);
    return {kind:'success', message:'Private book draft created. It is not published.', created:saved.id};
  } catch (error) { return failed(error, {kind:'error', message:'An entry already uses this ISBN. Search the current catalogue before making another draft.'}); }
}
export async function changeLibraryBook(rawSchool: string, rawBook: string, form: FormData): Promise<LibraryChange> {
  if (!await originAuthorized()) return denied;
  const id = schoolIdSchema.safeParse(rawBook);
  const input = changeStaffBook.safeParse({state:form.get('state'), expectedRevision:form.get('expectedRevision')});
  if (!id.success || !input.success || form.get('confirmed') !== 'yes') return {kind:'error', message:'Choose and confirm the exact book action.'};
  const access = await libraryAccess(rawSchool, true);
  try {
    const book = await staffLibraryBookById(access.token, access.school.id, id.data);
    if (book.revision !== input.data.expectedRevision || !staffBookTransitions(book.state).includes(input.data.state)) return stale;
    await updateStaffLibraryBook(access.token, access.school.id, id.data, input.data);
    revalidatePath(access.base);
    revalidatePath(access.base + '/' + id.data);
    return {kind:'success', message: input.data.state === 'PUBLISHED' ? 'Book published to the school catalogue.' :
      input.data.state === 'DRAFT' ? 'Publication withdrawn. This book is a private draft.' : 'Book archived permanently.'};
  } catch (error) { return failed(error); }
}
export async function addLibraryCopy(rawSchool: string, rawBook: string, form: FormData): Promise<LibraryChange> {
  if (!await originAuthorized()) return denied;
  const id = schoolIdSchema.safeParse(rawBook);
  const code = newStaffCopy.safeParse(form.get('accessionCode'));
  if (!id.success || !code.success) return {kind:'error', message:'Enter a staff-only accession code (up to 40 letters, numbers, dots, or hyphens).'};
  const access = await libraryAccess(rawSchool, true);
  try {
    const book = await staffLibraryBookById(access.token, access.school.id, id.data);
    if (book.state === 'ARCHIVED') return stale;
    const saved = await addStaffLibraryCopy(access.token, access.school.id, id.data, code.data);
    revalidatePath(access.base);
    revalidatePath(access.base + '/' + id.data);
    return {kind:'success', message:'Physical copy ' + saved.accessionCode + ' added to the staff inventory.'};
  } catch (error) { return failed(error, {kind:'error', message:'This accession code may already exist, or the book changed. Reload before trying again.'}); }
}
export async function retireLibraryCopy(rawSchool: string, rawBook: string, rawCopy: string, after: string | undefined,
    form: FormData): Promise<LibraryChange> {
  if (!await originAuthorized()) return denied;
  const book = schoolIdSchema.safeParse(rawBook);
  const copy = schoolIdSchema.safeParse(rawCopy);
  const cursor = schoolIdSchema.optional().safeParse(after);
  const input = retireStaffCopy.safeParse({expectedRevision:form.get('expectedRevision')});
  if (!book.success || !copy.success || !cursor.success || !input.success || form.get('confirmed') !== 'yes')
    return {kind:'error', message:'Confirm permanent retirement of this exact copy.'};
  const access = await libraryAccess(rawSchool, true);
  try {
    const page = await staffLibraryCopyPage(access.token, access.school.id, book.data, cursor.data);
    if (!page.verified) return {kind:'conflict', message:'This exact copy page could not be verified. Reload before trying again. Nothing was submitted.'};
    const selected = page.rows.slice(0, LIBRARY_BATCH).find((row) => row.id === copy.data);
    if (!selected || selected.status !== 'ACTIVE' || selected.revision !== input.data.expectedRevision) return stale;
    await retireStaffLibraryCopy(access.token, access.school.id, book.data, copy.data, input.data.expectedRevision);
    revalidatePath(access.base);
    revalidatePath(access.base + '/' + book.data);
    return {kind:'success', message:'Physical copy retired permanently. Its accession record remains in the staff inventory.'};
  } catch (error) { return failed(error); }
}

export type LibraryAccessionLookup =
  | {kind:'found';copy:Omit<LibraryAccessionRecord,'bookId'>}
  | {kind:'invalid'|'unavailable'};

export async function inspectLibraryCopy(rawSchool:string,rawBook:string,form:FormData):Promise<LibraryAccessionLookup> {
  if(!await originAuthorized())return {kind:'unavailable'};
  const id=schoolIdSchema.safeParse(rawBook);
  const fields=form.getAll('accessionCode');
  const code=newStaffCopy.safeParse(fields.length===1?fields[0]:undefined);
  if(!id.success||!code.success)return {kind:'invalid'};
  const access=await libraryAccess(rawSchool);
  try {
    const checked=await inspectStaffLibraryCopy(access.token,access.school.id,id.data,code.data);
    return {kind:'found',copy:{accessionCode:checked.accessionCode,status:checked.status,revision:checked.revision}};
  } catch (error) {
    if(error instanceof ApiError||(error instanceof DOMException&&['TimeoutError','AbortError'].includes(error.name)))
      return {kind:'unavailable'};
    throw error;
  }
}
