import 'server-only';
import {z} from 'zod';
import {ApiError,response} from './api';
import {subjects} from './curriculum-api';
import {SUBJECT_GROUP_PAGE,subjectGroupCatalog,subjectGroupCode,subjectGroupDetail,subjectGroupEdit,subjectGroupExactScope,
  subjectGroupHeader,subjectGroupRetire,subjectGroupYearScope,type SubjectGroupEdit,type SubjectGroupExactScope,type SubjectGroupRetire,type SubjectGroupYearScope}
  from './subject-group-contracts';

const base=(raw:SubjectGroupYearScope)=>{
  const {schoolId,yearId}=subjectGroupYearScope.parse(raw);
  return '/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/subject-groups';
};
function exact(raw:SubjectGroupExactScope){
  const {schoolId,yearId,groupCode}=subjectGroupExactScope.parse(raw);
  return base({schoolId,yearId})+'/'+groupCode;
}
export async function getSubjectGroups(token:string,scope:SubjectGroupYearScope,after?:string){
  const query=new URLSearchParams({limit:String(SUBJECT_GROUP_PAGE+1),...(after?{after:subjectGroupCode.parse(after)}:{})});
  const rows=z.array(subjectGroupHeader).max(SUBJECT_GROUP_PAGE+1).parse(await(await response(base(scope)+'?'+query,token)).json());
  if(rows.some((row,i)=>row.code<=(i?rows[i-1].code:after??'')))throw Error('Unexpected subject group page ordering');
  return rows;
}
export async function getSubjectGroup(token:string,scope:SubjectGroupExactScope){
  const row=subjectGroupDetail.parse(await(await response(exact(scope),token)).json());
  if(row.code!==scope.groupCode)throw Error('Unexpected exact subject group');
  return row;
}
export async function optionalSubjectGroup(token:string,scope:SubjectGroupExactScope){
  try{return await getSubjectGroup(token,scope);}
  catch(cause){if(cause instanceof ApiError&&cause.status===404)return null;throw cause;}
}
export async function getSubjectGroupCatalog(token:string,raw:SubjectGroupYearScope){
  const {schoolId,yearId}=subjectGroupYearScope.parse(raw);
  return subjectGroupCatalog.parse(await subjects(token,schoolId,yearId));
}
export async function saveSubjectGroup(token:string,scope:SubjectGroupExactScope,raw:SubjectGroupEdit){
  const input=subjectGroupEdit.parse(raw);
  const res=await response(exact(scope),token,input,'PUT');
  const receipt=subjectGroupHeader.parse(await res.json());
  const expectedStatus=input.expectedRevision===0?201:200;
  if(res.status!==expectedStatus||receipt.code!==scope.groupCode||receipt.state!=='ACTIVE'||receipt.label!==input.label||
     (receipt.revision!==input.expectedRevision+1&&!(input.expectedRevision>0&&receipt.revision===input.expectedRevision)))
    throw Error('Exact group save was not confirmed');
  return receipt;
}
export async function retireSubjectGroup(token:string,scope:SubjectGroupExactScope,raw:SubjectGroupRetire){
  const input=subjectGroupRetire.parse(raw);
  const res=await response(exact(scope)+'/retire',token,input,'POST');
  const receipt=subjectGroupHeader.parse(await res.json());
  if(res.status!==200||receipt.code!==scope.groupCode||receipt.state!=='RETIRED'||receipt.revision!==input.expectedRevision+1)
    throw Error('Exact group retirement was not confirmed');
  return receipt;
}
