// TEST ONLY: dedicated, explicitly activated reviewed closed admission form lane.
// No prior fixture schools, endpoints, membership lists or operations change when inactive.
import {isDeepStrictEqual} from 'node:util';

const school='ad220002-0000-4000-8000-000000000001',reader='ad220002-0000-4000-8000-000000000002';
const pipelineId='ad220002-0000-4000-8000-000000000003',formId='ad220002-0000-4000-8000-000000000004';
const healthPath='/health/reviewed-admission-form-draft';
const root='/api/v1/schools/'+school,formPath=root+'/admission-forms/reviewed-drafts';
const privateHeaders={'Cache-Control':'no-store'};
const definition={id:pipelineId,label:'Synthetic reviewed pipeline',createdAt:'2026-12-01T08:00:00Z',
  stages:[{key:'entry',label:'Entry',entryPoint:true,outcome:'OPEN'},
    {key:'admitted',label:'Admitted',entryPoint:false,outcome:'ADMITTED'}],
  transitions:[{fromStage:'entry',toStage:'admitted'}]};
const summary={id:definition.id,label:definition.label,createdAt:definition.createdAt};
const configure={id:school,slug:'synthetic-reviewed-admission',displayName:'Synthetic Reviewed Admissions School',permissions:['admissions.configure']};
const readOnly={id:reader,slug:'synthetic-reviewed-reader',displayName:'Synthetic Reviewed Reader School',permissions:['admissions.read']};
function expected(mode){return {pipelineId,formKey:'synthetic-'+mode,title:'Synthetic reviewed closed form',guidance:'Select one intake cycle',
  questions:[{key:'cycle',label:'Choose a cycle',required:true,options:['Autumn','Spring']}]};}
function exactPath(path,pathname){return path.pathname===pathname&&!path.search;}

export function createReviewedAdmissionFormDraftFixture(){
  let mode='off',saved=null,posts=0,points=0,memberReads=0,pipelineReads=0,held=null,release=null,unexpected=0;
  let holdStarted=0,releasedMs=null,holdTimedOut=false;
  const counts=()=>({mode,posts,points,memberReads,pipelineReads,held,unexpected,releasedMs,holdTimedOut,stored:saved!==null});
  function unblock(){
    if(release){releasedMs=Date.now()-holdStarted;release();}
    release=null;held=null;
  }
  async function wait(kind){
    held=kind;holdStarted=Date.now();releasedMs=null;holdTimedOut=false;
    await new Promise(resolve=>{
      const timeout=setTimeout(()=>{holdTimedOut=true;resolve();},30_000);
      release=()=>{clearTimeout(timeout);resolve();};
    });
    held=null;release=null;
  }
  function reset(next){
    unblock();mode=next;saved=null;posts=points=memberReads=pipelineReads=unexpected=0;
    releasedMs=null;holdTimedOut=false;
  }
  return {async route({path,request,read,json,accessToken}){
    const method=request.method,authorized=request.headers.authorization==='Bearer '+accessToken;
    if(path.pathname===healthPath){
      if(method==='GET')return json(200,counts(),privateHeaders),true;
      if(method!=='POST')return json(405,{},privateHeaders),true;
      let input;try{input=JSON.parse(await read(request));}catch{return json(400,{},privateHeaders),true;}
      if(input?.release===true&&Object.keys(input).length===1){unblock();return json(200,counts(),privateHeaders),true;}
      if(!['off','positive','hold-review','hold-confirm'].includes(input?.mode)||Object.keys(input).length!==1)
        return json(400,{},privateHeaders),true;
      reset(input.mode);return json(200,counts(),privateHeaders),true;
    }
    if(mode==='off')return false;
    if(exactPath(path,'/api/v1/me/schools')&&authorized&&method==='GET'){
      memberReads++;return json(200,[configure,readOnly],privateHeaders),true;
    }
    if(!path.pathname.startsWith(root+'/')&&!path.pathname.startsWith('/api/v1/schools/'+reader+'/'))return false;
    if(!authorized)return json(401,{},privateHeaders),true;
    if(path.pathname.startsWith('/api/v1/schools/'+reader+'/'))return json(403,{},privateHeaders),true;
    if(exactPath(path,root+'/admission-pipelines')&&method==='GET'){
      return json(200,[summary],privateHeaders),true;
    }
    if(exactPath(path,root+'/admission-pipelines/'+pipelineId)&&method==='GET'){
      pipelineReads++;
      if(mode==='hold-review'&&pipelineReads===1)await wait('review');
      return json(200,definition,privateHeaders),true;
    }
    if(exactPath(path,root+'/admission-forms')&&method==='GET')return json(200,saved?[saved]:[],privateHeaders),true;
    if(exactPath(path,formPath)&&method==='POST'){
      posts++;let body;try{body=JSON.parse(await read(request));}catch{unexpected++;return json(400,{},privateHeaders),true;}
      if(!isDeepStrictEqual(body,expected(mode))){unexpected++;return json(400,{},privateHeaders),true;}
      if(saved)return json(409,{},privateHeaders),true;
      saved={...body,id:formId,enabled:false,revision:0};
      const receipt=saved;
      if(mode==='hold-confirm')await wait('confirmation');
      return json(201,receipt,privateHeaders),true;
    }
    if(exactPath(path,formPath+'/'+formId)&&method==='GET'){
      points++;return json(saved?200:404,saved??{},privateHeaders),true;
    }
    // Never simulate guessed IDs, publication, applicants, uploads, or other routes.
    unexpected++;return json(404,{},privateHeaders),true;
  }};
}
