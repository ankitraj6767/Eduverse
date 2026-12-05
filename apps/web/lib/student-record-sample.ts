export const STUDENT_RECORD_SAMPLE='studentNumber,displayName\r\nEXAMPLE-001,Sample learner (fictional)\r\n';
export const STUDENT_RECORD_SAMPLE_NAME='eduverse-student-record-sample-v1.csv';

const protection={
  'Cache-Control':'private, no-store','X-Content-Type-Options':'nosniff','X-Robots-Tag':'noindex, nofollow',
  'Referrer-Policy':'no-referrer','Cross-Origin-Resource-Policy':'same-origin',
};
type Access='granted'|'signed-out'|'missing';

function sameOriginDownload(request:Request,origin:string){
  const headers=request.headers;
  if(request.method!=='GET'||new URL(request.url).search||
    headers.has('next-router-prefetch')||['purpose','sec-purpose'].some(name=>/prefetch|prerender/i.test(headers.get(name)??'')))return false;
  const site=headers.get('sec-fetch-site'),source=headers.get('origin'),referrer=headers.get('referer');
  if((site!==null&&site!=='same-origin')||(source!==null&&source!==origin))return false;
  if(referrer!==null){
    try{if(new URL(referrer).origin!==origin)return false;}catch{return false;}
  }
  return site==='same-origin'||source===origin||referrer!==null;
}

export async function downloadStudentRecordSample(request:Request,origin:()=>string,access:()=>Promise<Access>){
  const error=(status:number,message:string)=>Response.json({message},{status,headers:protection});
  try{
    if(!sameOriginDownload(request,origin()))return error(403,'Open Add student to download the sample CSV.');
    const permission=await access();
    if(permission==='signed-out')return error(401,'Sign in again before downloading the sample CSV.');
    if(permission!=='granted')return error(404,'This sample CSV is unavailable.');
    const bytes=new TextEncoder().encode(STUDENT_RECORD_SAMPLE);
    return new Response(bytes,{headers:{...protection,'Content-Type':'text/csv; charset=utf-8',
      'Content-Disposition':'attachment; filename="'+STUDENT_RECORD_SAMPLE_NAME+'"','Content-Length':String(bytes.byteLength)}});
  }catch{
    return error(503,'The sample CSV is unavailable right now.');
  }
}
