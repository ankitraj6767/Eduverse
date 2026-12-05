import {z} from 'zod';
import {ApiError,response} from '../../../../lib/api';
import {appOrigin,sessionToken} from '../../../../lib/auth';
import {membershipSchema,schoolIdSchema} from '../../../../lib/contracts';
import {downloadStudentRecordSample} from '../../../../lib/student-record-sample';

export const dynamic='force-dynamic';

export function GET(request:Request,{params}:{params:Promise<{schoolId:string}>}){
  return downloadStudentRecordSample(request,appOrigin,async()=>{
    const schoolId=schoolIdSchema.safeParse((await params).schoolId);
    if(!schoolId.success)return 'missing';
    const token=await sessionToken();
    if(!token)return 'signed-out';
    try{
      const res=await response('/api/v1/me/schools',token);
      if(res.status!==200||res.headers.has('content-range')){
        await res.body?.cancel().catch(()=>{});
        throw new Error('Incomplete school memberships');
      }
      const schools=z.array(membershipSchema).parse(await res.json()).filter(school=>school.id===schoolId.data);
      return schools.length===1&&schools[0].permissions.includes('students.create')?'granted':'missing';
    }catch(cause){
      if(cause instanceof ApiError){
        if(cause.status===401)return 'signed-out';
        if(cause.status===403||cause.status===404)return 'missing';
      }
      throw cause;
    }
  });
}
