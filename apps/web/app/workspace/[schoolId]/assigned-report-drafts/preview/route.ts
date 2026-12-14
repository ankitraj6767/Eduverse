import { ApiError, memberships } from '../../../../../lib/api';
import {
  APPROVE_ASSIGNED_REPORT, assignedDraftPreview, openAssignedDraft, temporaryAssignedDraftRead,
} from '../../../../../lib/assigned-report-draft-api';
import { key, sessionToken } from '../../../../../lib/auth';

export const dynamic = 'force-dynamic';
const privacy = {'Cache-Control':'private, no-store', 'Referrer-Policy':'no-referrer', 'X-Content-Type-Options':'nosniff'};
const deny = (status: number) => new Response(null, {status, headers:privacy});
const permitted = async (token: string, school: string) =>
  (await memberships(token)).some((row) => row.id === school && row.permissions.includes(APPROVE_ASSIGNED_REPORT));

export async function GET(request: Request, {params}:{params:Promise<{schoolId:string}>}) {
  const {schoolId} = await params;
  if (new URL(request.url).search) return deny(404);
  const token = await sessionToken();
  if (!token) return deny(401);
  const selected = await openAssignedDraft(key(),token,schoolId,request.headers.get('X-Eduverse-Assigned-Draft'));
  if (selected?.step !== 'preview') return deny(404);
  try {
    if (!await permitted(token,schoolId)) return deny(404);
    const content = await assignedDraftPreview(token,selected.exact);
    if (await sessionToken() !== token || !await permitted(token,schoolId)) return deny(404);
    return Response.json(content,{headers:privacy});
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return deny(401);
      if ([403,404,409].includes(error.status)) return deny(error.status);
    }
    if (temporaryAssignedDraftRead(error)) return deny(503);
    throw error;
  }
}
