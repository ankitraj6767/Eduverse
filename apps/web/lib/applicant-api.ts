import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { brandSchema } from './contracts';
import { applicantFormKey, applicantSchool, applicationSchema, publicFormSchema, publicFormSummary, receiptSchema, verifiedApplicantStatusSchema } from './applicant-contracts';

const root = (school: string) => '/api/v1/public/schools/' + applicantSchool.parse(school) + '/admission-forms';
const formPath = (school: string, form: string) => root(school) + '/' + applicantFormKey.parse(form);

export async function publishedForms(school: string) {
  try {
    const result = await response(root(school));
    // This synchronous catalogue has no accepted/partial result. Reuse the
    // existing unavailable-list path rather than promise intake or known absence.
    if (result.status !== 200 || result.headers.has('Content-Range')) {
      await result.body?.cancel().catch(() => {});
      throw new ApiError(502);
    }
    return z.array(publicFormSummary).max(100).parse(await result.json());
  } catch (error) { if (error instanceof ApiError && error.status === 404) return []; throw error; }
}

const publicFormPage = z.strictObject({
  items: z.array(publicFormSummary).max(100),
  nextAfter: applicantFormKey.nullable(),
});

export async function publishedFormPage(school: string, after?: string) {
  const query = new URLSearchParams({ pagination: 'keyset' });
  if (after !== undefined) query.set('after', applicantFormKey.parse(after));
  const result = await response(root(school) + '?' + query);
  const media = result.headers.get('content-type');
  if (result.status !== 200 || result.headers.has('content-range') || media?.includes(',') ||
      media?.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new ApiError(502);
  }
  const page = publicFormPage.parse(await result.json());
  if (page.items.some(({ formKey }, index) =>
      (index ? page.items[index - 1].formKey : after ?? '') >= formKey) ||
      (page.nextAfter !== null && (page.items.length !== 100 || page.items.at(-1)?.formKey !== page.nextAfter))) {
    throw new ApiError(502);
  }
  return page;
}

// A missing public detail is deliberately ambiguous. A complete positive
// response from the school's public catalogue is enough for navigation only.
export async function hasOtherPublishedForms(school: string, form: string): Promise<boolean> {
  const path = root(school);
  const current = applicantFormKey.parse(form);
  try {
    const result = await response(path);
    const media = result.headers.get('Content-Type')?.split(';', 1)[0].trim().toLowerCase();
    if (result.status !== 200 || result.headers.has('Content-Range') || media !== 'application/json') {
      void result.body?.cancel().catch(() => {});
      return false;
    }
    const list = z.array(publicFormSummary).max(100).safeParse(await result.json());
    return list.success && list.data.some(({formKey}) => formKey !== current);
  } catch (error) {
    if (error instanceof ApiError || error instanceof SyntaxError || error instanceof TypeError ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return false;
    throw error;
  }
}

export class IncompletePublishedApplicationForm extends Error {
  constructor() { super('Incomplete published application form'); }
}

export async function publishedForm(school: string, form: string) {
  try {
    const result = await response(formPath(school,form));
    // The public definition is synchronous. An incomplete envelope cannot
    // establish the full set of questions the applicant must review.
    if (result.status !== 200 || result.headers.has('Content-Range')) {
      await result.body?.cancel().catch(() => {});
      throw new IncompletePublishedApplicationForm();
    }
    const value = publicFormSchema.parse(await result.json());
    if (value.formKey !== form) throw new Error('Unexpected public form');
    return value;
  } catch (error) { if (error instanceof ApiError && error.status === 404) return null; throw error; }
}

// The anonymous retry is a navigation aid, not evidence that a form exists.
export async function publishedSchoolForApplicationRetry(school: string) {
  const expected = applicantSchool.parse(school);
  try {
    const result = await response('/api/v1/public/schools/' + expected);
    const media = result.headers.get('Content-Type')?.split(';', 1)[0].trim().toLowerCase();
    if (result.status !== 200 || result.headers.has('Content-Range') || media !== 'application/json') {
      void result.body?.cancel().catch(() => {});
      return false;
    }
    const brand = brandSchema.safeParse(await result.json());
    return brand.success && brand.data.slug === expected;
  } catch (error) {
    if (error instanceof ApiError || error instanceof SyntaxError || error instanceof TypeError ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return false;
    throw error;
  }
}

export async function privateReceipt(token: string, school: string, form: string) {
  try {
    const result = await response(formPath(school,form) + '/my-application',token);
    const media = result.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase();
    // Only a full synchronous JSON reply can establish the private receipt.
    if (result.status !== 200 || result.headers.has('Content-Range') || media !== 'application/json') {
      await result.body?.cancel().catch(() => {});
      return { kind: 'unavailable' as const };
    }
    let body: unknown;
    try {
      body = await result.json();
    } catch (error) {
      // A truncated body cannot prove either an existing submission or absence.
      if (error instanceof SyntaxError) return { kind: 'unavailable' as const };
      throw error;
    }
    return { kind: 'found' as const, receipt: receiptSchema.parse(body) };
  } catch (error) {
    if (error instanceof ApiError && error.status === 404) return { kind: 'missing' as const };
    if (error instanceof ApiError && error.status === 401) return { kind: 'sign-in' as const };
    throw error;
  }
}

export async function submitApplication(token: string, school: string, form: string, input: z.output<typeof applicationSchema>) {
  const result = await response(formPath(school,form) + '/applications',token,input,'POST');
  // Creation and an idempotent replay both return a synchronous 200 receipt.
  // Neither a different 2xx nor a partial envelope proves submission finished.
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    void result.body?.cancel().catch(() => {});
    throw new ApiError(result.status);
  }
  return receiptSchema.parse(await result.json());
}

export async function verifiedApplicantStatus(token: string, school: string, form: string) {
  if (!token) return {kind: 'sign-in' as const};
  const path = formPath(school,form) + '/my-application/verified-status';
  try {
    const responseBody = await response(path,token);
    const contentType = responseBody.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase();
    const cacheControl = responseBody.headers.get('Cache-Control');
    // The native status response uses a bare directive. Do not interpret
    // commas inside quoted directive values as separators.
    const noStore = cacheControl !== null && !cacheControl.includes('"') &&
      cacheControl.split(',').some((directive) => directive.trim().toLowerCase() === 'no-store');
    if (responseBody.status !== 200 || responseBody.headers.has('Content-Range') || !noStore || contentType !== 'application/json') {
      await responseBody.body?.cancel().catch(() => {});
      return {kind: 'unavailable' as const};
    }
    const status = verifiedApplicantStatusSchema.safeParse(await responseBody.json());
    return status.success ? {kind: 'found' as const, status: status.data} : {kind: 'unavailable' as const};
  } catch (error) {
    if (error instanceof ApiError && [401,403].includes(error.status)) return {kind: 'sign-in' as const};
    if (error instanceof ApiError && error.status === 404) return {kind: 'missing' as const};
    return {kind: 'unavailable' as const};
  }
}
