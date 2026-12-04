import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { releasedExamResultSchema } from './personal-exam-result-contracts';
import {readOwnExamPrintJson,UnverifiedOwnExamPrint} from './personal-exam-print-response';

export async function releasedExamResult(token: string, school: string, exam: string, child?: string) {
  const base = '/api/v1/schools/' + z.uuid().parse(school) + '/my-exams/' + z.uuid().parse(exam);
  const path = child ? base + '/children/' + z.uuid().parse(child) + '/result' : base + '/result';
  try {
    const result = await response(path, token);
    // A native released grade is one complete, synchronous result.
    if (result.status !== 200 || result.headers.has('Content-Range')) {
      await result.body?.cancel().catch(() => {});
      throw new ApiError(502);
    }
    return releasedExamResultSchema.parse(await result.json());
  } catch (cause) {
    if (cause instanceof ApiError && cause.status === 404) return null;
    throw cause;
  }
}

/** Separate own-only reader; no child selector, result replay, or historical endpoint. */
export async function readOwnReleasedExamForPrint(token:string,school:string,exam:string){
  const path='/api/v1/schools/'+z.uuid().parse(school)+'/my-exams/'+z.uuid().parse(exam)+'/result';
  try{
    const parsed=releasedExamResultSchema.safeParse(await readOwnExamPrintJson(await response(path,token)));
    if(!parsed.success)throw new UnverifiedOwnExamPrint();
    return parsed.data;
  }catch(cause){
    if(cause instanceof ApiError&&cause.status===404)return null;
    throw cause;
  }
}
