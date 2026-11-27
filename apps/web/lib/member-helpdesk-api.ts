import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import {
  MEMBER_HELPDESK_PAGE, helpdeskCapability, helpdeskCategoryPage, helpdeskTicket, helpdeskTicketPage,
  matchesHelpdeskCancellation, matchesHelpdeskOpening, orderedHelpdeskPage, type HelpdeskReview,
} from './member-helpdesk-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-helpdesk';
const exact = (school: string, ticket: string) => root(school) + '/tickets/' + z.uuid().parse(ticket);

export async function memberHelpdeskAvailable(token: string, school: string) {
  return helpdeskCapability.parse(await (await response(root(school) + '/capabilities', token)).json()).enabled;
}
function paged(path: string, after?: string) {
  return path + '?' + new URLSearchParams({
    limit: String(MEMBER_HELPDESK_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}),
  });
}
export async function memberHelpdeskCategories(token: string, school: string, after?: string) {
  const rows = helpdeskCategoryPage.parse(await (await response(paged(root(school) + '/categories', after), token)).json());
  if (!orderedHelpdeskPage(rows, after)) throw new Error('Unexpected helpdesk categories');
  return rows;
}
export async function memberHelpdeskTickets(token: string, school: string, after?: string) {
  const rows = helpdeskTicketPage.parse(await (await response(paged(root(school) + '/tickets', after), token)).json());
  if (!orderedHelpdeskPage(rows, after)) throw new Error('Unexpected private helpdesk page');
  return rows;
}
export async function memberHelpdeskTicket(token: string, school: string, ticket: string) {
  const item = helpdeskTicket.parse(await (await response(exact(school, ticket), token)).json());
  if (item.id !== ticket) throw new Error('Unexpected private helpdesk ticket');
  return item;
}
export async function submitHelpdeskReview(token: string, school: string, review: HelpdeskReview) {
  if (review.kind === 'open-review') {
    const receipt = await response(root(school) + '/tickets', token,
      { categoryId: review.category, title: review.title, body: review.body, operationId: review.operation }, 'POST');
    if (![200, 201].includes(receipt.status)) throw new Error('Unexpected helpdesk acknowledgment');
    const item = helpdeskTicket.parse(await receipt.json());
    if (!matchesHelpdeskOpening(review, item)) throw new Error('Unexpected helpdesk acknowledgment');
    return item;
  }
  try {
    const result = await response(exact(school, review.ticket) + '/cancellation', token, { expectedRevision: review.revision }, 'PUT');
    const item = helpdeskTicket.parse(await result.json());
    if (result.status !== 200 || !matchesHelpdeskCancellation(review, item)) throw new Error('Unexpected cancellation acknowledgment');
    return item;
  } catch (cause) {
    if (cause instanceof ApiError && [400, 401, 403, 404].includes(cause.status)) throw cause;
    // A commit may have succeeded before its response was lost. Reconcile only the same owned ticket.
    const current = await memberHelpdeskTicket(token, school, review.ticket);
    if (matchesHelpdeskCancellation(review, current)) return current;
    throw cause;
  }
}
