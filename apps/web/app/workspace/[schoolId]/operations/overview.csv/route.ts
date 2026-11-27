import type {NextRequest} from 'next/server';
import {ApiError,memberships} from '../../../../../lib/api';
import {appOrigin,sessionToken} from '../../../../../lib/auth';
import {schoolIdSchema} from '../../../../../lib/contracts';
import {isOperationsCsvIntent,OPERATIONS_CSV_NAME,OPERATIONS_CSV_TYPE,operationsCsvDay,readOperationsCsv}
  from '../../../../../lib/operations-csv-contracts';
import {schoolOperationsCapability} from '../../../../../lib/school-operations-api';
import {OPERATIONS_READ} from '../../../../../lib/school-operations-contracts';

export const dynamic='force-dynamic';
const protection={
  'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow',
  'Referrer-Policy':'no-referrer','Cross-Origin-Resource-Policy':'same-origin',
};
const problem=(status:number,message:string)=>Response.json({message},{status,headers:protection});
const missing=()=>problem(404,'This operations export is unavailable.');
const invalidDay=()=>problem(400,'Choose an available school-local attendance date.');
const signedOut=()=>problem(401,'Sign in again before exporting the operations summary.');

export async function GET(request:NextRequest,{params}:{params:Promise<{schoolId:string}>}){
  try{
    if(request.method!=='GET'||!isOperationsCsvIntent(request.headers,appOrigin()))
      return problem(403,'Open the Eduverse operations overview and choose Download summary CSV.');
    const parsedSchool=schoolIdSchema.safeParse((await params).schoolId);
    if(!parsedSchool.success)return missing();
    const day=operationsCsvDay(request.nextUrl.searchParams);
    if(day===null)return invalidDay();
    const token=await sessionToken();
    if(!token)return signedOut();
    const school=(await memberships(token)).find(item=>item.id===parsedSchool.data);
    if(!school?.permissions.includes(OPERATIONS_READ))return missing();
    const window=await schoolOperationsCapability(token,school.id);
    if(day<window.earliestAttendanceDay||day>window.schoolToday)return invalidDay();
    const api=new URL(process.env.EDUVERSE_API_ORIGIN??'http://localhost:8080');
    if(!['https:','http:'].includes(api.protocol)||api.username||api.password||api.search||api.hash)
      throw new Error('Invalid API origin');
    const uri=new URL('/api/v1/schools/'+school.id+'/operations/overview.csv?'+new URLSearchParams({day}),api.origin);
    const upstream=await fetch(uri,{
      method:'GET',redirect:'error',cache:'no-store',signal:AbortSignal.any([request.signal,AbortSignal.timeout(8_000)]),
      headers:{Accept:OPERATIONS_CSV_TYPE,Authorization:'Bearer '+token},
    });
    if(!upstream.ok){await upstream.body?.cancel().catch(()=>{});throw new ApiError(upstream.status);}
    const file=await readOperationsCsv(upstream,window.schoolToday,day);
    return new Response(file,{headers:{...protection,'Content-Type':OPERATIONS_CSV_TYPE+'; charset=utf-8',
      'Content-Disposition':'attachment; filename="'+OPERATIONS_CSV_NAME+'"','Content-Length':String(file.byteLength)}});
  }catch(error){
    if(error instanceof ApiError){
      if(error.status===401)return signedOut();
      if(error.status===403||error.status===404)return missing();
      if(error.status===400)return invalidDay();
    }
    return problem(503,'The operations CSV is unavailable right now.');
  }
}
