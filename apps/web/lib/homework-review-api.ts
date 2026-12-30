import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { readExactHomeworkWire } from './homework-item-wire';
import { normalizedFeedbackComment } from './homework-draft-digest';
import {
  homeworkFeedbackSchema, homeworkReviewScope, REVIEW_PAGE, reviewedSubmissionSchema,
  type GradeInput, type HomeworkFeedback, type ReleaseInput, type ReviewScope,
} from './homework-review-contracts';

function submissionsPath(scope: ReviewScope) {
  const { schoolId, yearId, classId, homeworkId } = homeworkReviewScope.parse(scope);
  return '/api/v1/schools/' + schoolId + '/academic-years/' + yearId + '/classes/' + classId +
    '/homework/' + homeworkId + '/submissions';
}
const feedbackPath = (scope: ReviewScope, student: string) => submissionsPath(scope) + '/' + z.uuid().parse(student) + '/feedback';

export class NonAdvancingSubmissionPage extends Error {
  constructor() { super('Homework submission page is not strictly advancing'); }
}

export class IncompleteSubmissionPage extends Error {
  constructor() { super('Incomplete homework submission page'); }
}

export async function reviewSubmissions(token: string, scope: ReviewScope, after?: string) {
  const query = new URLSearchParams({ limit: String(REVIEW_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const reply = await response(submissionsPath(scope) + '?' + query, token);
  const media = reply.headers.get('content-type');
  if (reply.status !== 200 || reply.headers.has('content-range') || !media || media.includes(',') ||
      media.split(';', 1)[0].trim().toLowerCase() !== 'application/json') {
    void reply.body?.cancel().catch(() => {});
    throw new IncompleteSubmissionPage();
  }
  const rows = z.array(reviewedSubmissionSchema).max(REVIEW_PAGE + 1).parse(await reply.json());
  // Native pagination orders unique UUIDs by bytes; include the lookahead.
  let previous = after?.toLowerCase() ?? '';
  for (const { studentId } of rows) {
    const current = studentId.toLowerCase();
    if (current <= previous) throw new NonAdvancingSubmissionPage();
    previous = current;
  }
  return rows;
}
export async function reviewFeedback(token: string, scope: ReviewScope, student: string) {
  try { return homeworkFeedbackSchema.parse(await (await response(feedbackPath(scope, student), token)).json()); }
  catch (cause) { if (cause instanceof ApiError && cause.status === 404) return null; throw cause; }
}
async function exactFeedbackWire(reply:Response):Promise<HomeworkFeedback>{
  const wire=await readExactHomeworkWire(reply);
  const row=homeworkFeedbackSchema.parse(wire);
  if(!wire||typeof wire!=='object'||Array.isArray(wire)||Object.keys(wire).length!==7)throw Error('Unexpected exact feedback response');
  return row;
}
export async function reviewExactFeedback(token:string,scope:ReviewScope,student:string){
  try{return await exactFeedbackWire(await response(feedbackPath(scope,student),token));}
  catch(cause){if(cause instanceof ApiError&&cause.status===404)return null;throw cause;}
}
export async function putFeedback(token: string, scope: ReviewScope, student: string, body: GradeInput) {
  const receipt = await response(feedbackPath(scope, student), token, body, 'PUT');
  if (receipt.status !== 200) throw new ApiError(receipt.status);
  const current = homeworkFeedbackSchema.parse(await receipt.json());
  if (current.published || current.submissionRevision !== body.submissionRevision || current.revision !== body.expectedRevision + 1 ||
      current.score !== body.score || current.maxScore !== body.maxScore || current.comment !== normalizedFeedbackComment(body.comment))
    throw new Error('Unexpected draft feedback receipt');
  return current;
}
export async function putFeedbackPublication(
  token: string, scope: ReviewScope, student: string, body: ReleaseInput, prior: HomeworkFeedback,
) {
  const receipt = await response(feedbackPath(scope, student) + '/publication', token, body, 'PUT');
  if (receipt.status !== 200) throw new ApiError(receipt.status);
  const current = await exactFeedbackWire(receipt);
  // Publication changes only visibility and the feedback revision, including
  // when withdrawing feedback captured against an older submission.
  if (current.published !== body.published || current.revision !== body.expectedRevision + 1 ||
      current.submissionRevision !== prior.submissionRevision || current.score !== prior.score ||
      current.maxScore !== prior.maxScore || current.comment !== prior.comment || current.gradedAt !== prior.gradedAt)
    throw new Error('Unexpected feedback visibility receipt');
  return current;
}
