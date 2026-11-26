import 'server-only';
import { response } from './api';
import { studentRecordSchema, type StudentRevision } from './student-record-contracts';

const path = (schoolId: string, studentId: string) => '/api/v1/schools/' + schoolId + '/students/' + studentId;

export async function studentRecord(token: string, schoolId: string, studentId: string) {
  const result = studentRecordSchema.parse(await (await response(path(schoolId, studentId), token)).json());
  if (result.id !== studentId) throw new Error('Unexpected student record response');
  return result;
}
export async function updateStudentRecord(token: string, schoolId: string, studentId: string, revision: StudentRevision) {
  const result = studentRecordSchema.parse(await (await response(path(schoolId, studentId), token, revision, 'PUT')).json());
  if (result.id !== studentId || result.displayName !== revision.displayName || result.revision !== revision.expectedRevision + 1)
    throw new Error('Unexpected student revision response');
  return result;
}
