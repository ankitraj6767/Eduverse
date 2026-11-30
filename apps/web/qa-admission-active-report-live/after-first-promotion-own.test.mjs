// Branch-only synthetic exactly-one promotion. Run after the active-class
// proof and its independent owner audit, within the exact same signer window.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {lstat,open,readFile,realpath} from 'node:fs/promises';
import {Agent,request} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {isDeepStrictEqual} from 'node:util';

const host='127.0.0.1', port=8080;
const jsonLimit=64*1024, pdfLimit=512*1024;
const school='ab100000-0000-4000-8000-000000000001';
const cedar='/schools/'+school, willow='/schools/ab100000-0000-4000-8000-000000000002';
const year='ae010000-0000-4000-8001-000000000001', cls='ae010000-0000-4000-8002-000000000001';
const sibling='ae010000-0000-4000-8003-000000000001';
const term='ae0b0000-0000-4000-8001-000000000001';
const ownReportRoute=cedar+'/academic-years/'+year+'/terms/'+term+'/my-report-card';
const termLabel='Synthetic active source term', subjectLabel='Synthetic active-source subject';
const learnerName='Synthetic V101 New Applicant';
const targetYear='ae0c0000-0000-4000-8001-000000000001',targetClass='ae0c0000-0000-4000-8002-000000000001';
const targetYearLabel='Synthetic active report successor year',targetClassLabel='Synthetic active report successor class';
const classLabel='QA V101 Receiving Class', section='A';
const title='Synthetic active-class assessment', templateLabel='Synthetic active-class report';
const seedZone='Asia/Kolkata';
const actorSlots=Object.freeze({registrar:'registrar',guardian:'guardian',wrong:'student'});
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const fontNames=['NotoSans-Regular.ttf','NotoSans-Bold.ttf','NotoSansDevanagari-Regular.ttf','NotoSansDevanagari-Bold.ttf'];
const fontHelperPin='6de2b7ad1f92a279387da330bec326e6333bda261869828151679ce5a1d01b07';
const noStore = value => typeof value==='string' && value.split(',').some(s=>s.trim().toLowerCase()==='no-store');
const startsPdf = data => data.subarray(0,5).toString('ascii')==='%PDF-';
const same = (a,b,why)=>assert.ok(isDeepStrictEqual(a,b),why);
const isId = value=>typeof value==='string'&&uuid.test(value);
const sha = data=>createHash('sha256').update(data).digest('hex');
const sectionList=[{kind:'EXAM_RESULTS',heading:'Exam results'}];

class LoopbackOnly extends Agent {
  createConnection(){ return connect({host,port,family:4,autoSelectFamily:false}); }
}

async function direct(actorToken, method, path, body, binary=false, selection) {
  if(selection!==undefined&&(!actorToken||method!=='GET'||path!==ownReportRoute+'/exact'||binary||body!==undefined||
    !keys(selection,['cursor','version'])||!isId(selection.cursor)||selection.version!==1))
    throw new Error('Invalid synthetic exact own report selector.');
  const cap=binary?pdfLimit:jsonLimit;
  const headers={Accept:binary?'application/pdf, application/problem+json;q=0.9, application/json;q=0.8':'application/json'};
  if(actorToken) headers.Authorization='Bearer '+actorToken;
  if(selection!==undefined) {
    headers['X-Eduverse-Report-Cursor']=selection.cursor;
    headers['X-Eduverse-Report-Version']=String(selection.version);
  }
  let payload;
  if(body!==undefined) {
    payload=Buffer.from(JSON.stringify(body),'utf8');
    assert.ok(payload.length>0&&payload.length<=8192,'Bounded synthetic request required.');
    headers['Content-Type']='application/json';
    headers['Content-Length']=payload.length;
  }
  if(!['GET','PUT'].includes(method)||!path.startsWith('/')||path.startsWith('//')||path.length>1024)
    throw new Error('Invalid local acceptance route.');
  const agent=new LoopbackOnly({keepAlive:false});
  try {
    return await new Promise((ok,reject)=>{
      const fail=()=>reject(new Error('Local signed request failed.'));
      const req=request({protocol:'http:',hostname:host,port,path:'/api/v1'+path,method,agent,headers,
        signal:AbortSignal.timeout(6_000),maxHeaderSize:8192},res=>{
        let length=0;
        const chunks=[];
        res.on('error',fail);
        res.on('aborted',fail);
        res.on('data',chunk=>{
          length+=chunk.length;
          if(length>cap){fail();res.destroy();return;}
          chunks.push(chunk);
        });
        res.on('end',()=>{
          if(!res.complete){fail();return;}
          ok({status:res.statusCode, bytes:Buffer.concat(chunks,length),cache:res.headers['cache-control'],
            type:res.headers['content-type'],disposition:res.headers['content-disposition'],
            nosniff:res.headers['x-content-type-options']});
        });
      });
      req.on('error',fail);
      req.end(payload); // Never follows redirects.
    });
  } finally {agent.destroy();}
}

async function verifyRetainedOwnReport(get,readPdf,expectedList,originalReport,originalPdf) {
  const ownList=await get('learner',cedar+'/my-report-cards',200,'Learner original released report list',true);
  same(ownList,expectedList,'Learner report discovery must retain the original card cursor, year, term and revision.');
  const {cursor,version}=ownList[0];
  const exact=await get('learner',ownReportRoute+'/exact',200,'Learner exact retained report',true,{cursor,version});
  same(exact,originalReport,'Original linked guardian and learner must see the same retained report JSON.');
  same(await readPdf('learner',ownReportRoute,version,200),originalPdf,
    'Original learner PDF must retain the guardian-reviewed text and rendered page after promotion.');
}

async function requirePrivateWorkspace(path) {
  try {
    if(process.getuid()===0||typeof path!=='string'||!/^\/tmp\/edu-auth-check\.[A-Za-z0-9]{6}$/.test(path)
      ||await realpath(path)!==path) throw new Error();
    const info=await lstat(path);
    if(!info.isDirectory()||info.uid!==process.getuid()||(info.mode&0o777)!==0o700) throw new Error();
    return path;
  } catch {throw new Error('An owned private disposable workspace is required.');}
}

async function verifyFonts(workspace) {
  try {
    const dir=workspace+'/report-fonts';
    const info=await lstat(dir);
    if(!info.isDirectory()||info.uid!==process.getuid()||(info.mode&0o777)!==0o700||await realpath(dir)!==dir) throw new Error();
    for(const name of fontNames) {
      const face=await lstat(dir+'/'+name);
      if(!face.isFile()||face.uid!==process.getuid()||(face.mode&0o777)!==0o400||face.nlink!==1) throw new Error();
    }
    const helper=fileURLToPath(new URL('../../../scripts/lib/synthetic-report-fonts.py',import.meta.url));
    const check=await lstat(helper);
    if(!check.isFile()||check.size<1||check.size>=16384||
       createHash('sha256').update(await readFile(helper)).digest('hex')!==fontHelperPin) throw new Error();
    const result=spawnSync('/usr/bin/python3',['-I',helper,dir],
      {timeout:5_000,maxBuffer:4096,env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'}});
    if(result.status!==0) throw new Error();
  } catch {throw new Error('Exact protected synthetic report fonts are required.');}
}

async function signerMap(workspace,slots=actorSlots,filename='lifecycle-signers.json') {
  try {
    const handle=await open(workspace+'/'+filename,constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
    try {
      const info=await handle.stat();
      if(!info.isFile()||info.uid!==process.getuid()||(info.mode&0o777)!==0o600||info.nlink!==1||
        info.size<1||info.size>=65_536) throw new Error();
      const bytes=Buffer.alloc(info.size+1);
      const {bytesRead}=await handle.read(bytes,0,bytes.length,0);
      if(bytesRead!==info.size||(await handle.stat()).size!==info.size) throw new Error();
      const tokens=JSON.parse(bytes.subarray(0,bytesRead)).tokens;
      if(!tokens||typeof tokens!=='object'||Array.isArray(tokens)) throw new Error();
      const actors={};
      const now=Math.floor(Date.now()/1000);
      for(const [actor,slot] of Object.entries(slots)){
        const token=tokens[slot];
        if(typeof token!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(token)) throw new Error();
        const claims=JSON.parse(Buffer.from(token.split('.')[1],'base64url'));
        const aud=Array.isArray(claims.aud)?claims.aud:[claims.aud];
        if(typeof claims.sub!=='string'||!uuid.test(claims.sub)||
           claims.iss!=='http://localhost:8081/realms/eduverse'||!aud.includes('eduverse-api')||
           !Number.isSafeInteger(claims.iat)||!Number.isSafeInteger(claims.exp)||
           claims.iat>now+5||claims.exp<=now+5||claims.exp<=claims.iat||claims.exp-claims.iat>300||
           claims.email_verified!==true||typeof claims.email!=='string'||!claims.email.endsWith('@example.test')) throw new Error();
        actors[actor]={token,subject:claims.sub,email:claims.email};
      }
      if(new Set(Object.values(actors).map(a=>a.subject)).size!==Object.keys(slots).length) throw new Error();
      return actors;
    } finally {await handle.close();}
  } catch {throw new Error('Three distinct verified disposable signers are required.');}
}

function schoolDay() {
  const local=new Intl.DateTimeFormat('en-US',{year:'numeric',month:'2-digit',day:'2-digit',timeZone:seedZone});
  const at=Object.fromEntries(local.formatToParts(new Date()).map(p=>[p.type,p.value]));
  return at.year+'-'+at.month+'-'+at.day;
}

async function privateWrite(workspace,name,record) {
  try {
    const content=JSON.stringify(record)+'\n';
    if(content.length>2048) throw new Error();
    const handle=await open(workspace+'/'+name,
      constants.O_WRONLY|constants.O_CREAT|constants.O_EXCL|constants.O_NOFOLLOW,0o600);
    try {
      const info=await handle.stat();
      if(!info.isFile()||info.uid!==process.getuid()||(info.mode&0o777)!==0o600||info.nlink!==1)
        throw new Error();
      await handle.writeFile(content,'utf8');
    } finally {await handle.close();}
  } catch {throw new Error('Private one-shot boundary could not be recorded.');}
}

function checkPdf(data,withAttendance=false) {
  assert.ok(startsPdf(data)&&data.length>500&&data.length<=pdfLimit,'Bounded private report PDF required.');
  const poppler=(tool,args,cap)=>{
    const result=spawnSync('/usr/bin/'+tool,args,{input:data,timeout:4_000,maxBuffer:cap,
      env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'}});
    assert.ok(result.status===0&&Buffer.isBuffer(result.stdout)&&result.stdout.length>0,'Local protected PDF extraction required.');
    return result.stdout;
  };
  const text=poppler('pdftotext',['-layout','-','-'],jsonLimit).toString('utf8').normalize('NFKC').replace(/\s+/g,' ');
  const marks=[templateLabel,learnerName,termLabel,classLabel+' / '+section,subjectLabel,title];
  assert.ok(marks.every(mark=>text.includes(mark))&&/77\.5\s*\/\s*100/.test(text)&&
    [...text.matchAll(/\bRevision (\d+)\b/g)].map(m=>m[1]).join(',')==='1'&&
    !/[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}|APP-[A-F0-9]{32}/i.test(text),
    'Retained first report PDF content required.');
  if(withAttendance) assert.ok(/\bAttendance\b/.test(text)&&
    [...text.matchAll(/\bPresent\s+(\d+)\b/g)].map(m=>m[1]).join(',')==='1'&&
    !/\b(?:Absent|Late|Excused)\s+\d+\b/.test(text),'Historical PDF must retain only the one approved school-day.');
  // Raw PDF metadata can vary on every independent FOP render. Compare full
  // extracted text and complete rendered page bytes, not CreationDate bytes.
  const pixels=poppler('pdftoppm',['-scale-to','384','-'],2*1024*1024);
  assert.ok(pixels.subarray(0,3).toString('ascii')==='P6\n','Full retained report raster required.');
  return {text:sha(text),pixels:sha(pixels)};
}


const keys=(obj,expected)=>obj!==null&&typeof obj==='object'&&!Array.isArray(obj)&&
  isDeepStrictEqual(Object.keys(obj).sort(),[...expected].sort());
async function privateRead(workspace,name,mode) {
  try {
    const file=await open(workspace+'/'+name,constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
    try {
      const info=await file.stat();
      if(!info.isFile()||info.uid!==process.getuid()||(info.mode&0o777)!==mode||info.nlink!==1||
        info.size<1||info.size>2048) throw new Error();
      const bytes=Buffer.alloc(info.size+1);
      const {bytesRead}=await file.read(bytes,0,bytes.length,0);
      if(bytesRead!==info.size||(await file.stat()).size!==info.size) throw new Error();
      const raw=bytes.subarray(0,bytesRead).toString('utf8');
      const data=JSON.parse(raw);
      if(JSON.stringify(data)+'\n'!==raw) throw new Error(); // closed compact receipt; rejects duplicate names
      return {data,digest:sha(bytes.subarray(0,bytesRead))};
    } finally {await file.close();}
  } catch {throw new Error('Exact distinct owner-gated promotion handoff required.');}
}

async function authorizedBoundary(workspace) {
  const pin=await privateRead(workspace,'active-report-boundary.json',0o600);
  const {data:ready}=await privateRead(workspace,'active-report-promotion-ready.json',0o400);
  const b=pin.data;
  assert.ok(keys(ready,['format','activeBoundarySha256','targetYear','targetClass'])&&
    ready.format==='eduverse.active-report-promotion-ready/v1'&&ready.activeBoundarySha256===pin.digest&&
    ready.targetYear===targetYear&&ready.targetClass===targetClass,'Exact frozen successor admission gate required.');
  assert.ok(keys(b,['format','school','caseId','learner','sourceYear','sourceClass','sourceTerm','card','reportVersion','exam',
      'markVersion','guardianSubject','publisherSubject','schoolToday','timeZone'])&&
    b.format==='eduverse.active-report-boundary/v1'&&b.school===school&&b.sourceYear===year&&b.sourceClass===cls&&
    b.sourceTerm===term&&b.reportVersion===1&&b.markVersion===1&&b.timeZone===seedZone&&b.schoolToday===schoolDay()&&
    [b.caseId,b.learner,b.card,b.exam,b.guardianSubject,b.publisherSubject].every(isId)&&b.learner!==sibling,
    'Exact earlier active-class owner selectors required.');
  return pin;
}

function validPromotionInstant(value) {
  return typeof value==='string'&&/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})$/.test(value)&&
    !value.endsWith('-00:00')&&Number.isFinite(Date.parse(value));
}

test('one original registrar promotes the exact learner; linked historical report JSON and PDF remain intact', {timeout:55_000}, async()=>{
  if(process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_PROMOTION_OPT_IN!=='1'||
    ['NODE_OPTIONS','NODE_DEBUG','NODE_DEBUG_NATIVE','NODE_V8_COVERAGE','NODE_USE_ENV_PROXY'].some(k=>process.env[k]!==undefined))
    throw new Error('Explicit private active-report promotion opt-in with clean Node environment required.');
  const retainAttendance=process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_RETENTION_EXPECT_ATTENDANCE;
  if(retainAttendance!==undefined&&retainAttendance!=='1')
    throw new Error('Invalid optional retained attendance expectation.');
  // No attendance write selection is accepted in this independent process.
  if(process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_ATTENDANCE_OPT_IN!==undefined)
    throw new Error('Use only the distinct attendance retention expectation.');
  const withAttendance=retainAttendance==='1';
  const retainHomework=process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_RETENTION_EXPECT_HOMEWORK;
  if(retainHomework!==undefined&&(retainHomework!=='1'||!withAttendance))
    throw new Error('Retained homework requires explicit retained attendance expectation.');
  if(process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_HOMEWORK_OPT_IN!==undefined)
    throw new Error('Use only the distinct homework retention expectation.');
  const withHomework=retainHomework==='1';
  const reportSections=withAttendance?[...sectionList,{kind:'ATTENDANCE_SUMMARY',heading:'Attendance'}]:sectionList;
  const reportAttendance=withAttendance?[{status:'PRESENT',recordedDays:1}]:[];
  const workspace=await requirePrivateWorkspace(process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_WORKSPACE);
  const {data:b,digest}=await authorizedBoundary(workspace);
  const actors=await signerMap(workspace);
  if(withHomework) {
    const {learner}=await signerMap(workspace,{learner:'learner'},'lifecycle-learner.json');
    assert.ok(/^synthetic-v103-learner-[a-f0-9]{12}@example\.test$/.test(learner.email)&&
      Object.values(actors).every(actor=>actor.subject!==learner.subject&&actor.email!==learner.email)&&
      learner.subject!==b.publisherSubject,'A distinct original verified synthetic learner signer is required.');
    actors.learner=learner;
  }
  assert.ok(actors.guardian.subject===b.guardianSubject&&actors.registrar.subject!==b.publisherSubject&&
    actors.wrong.subject!==b.guardianSubject,'Exact original recipient and independent registrar signers required.');
  await verifyFonts(workspace);
  await privateWrite(workspace,'active-report-promotion-started.json',{format:'eduverse.active-report-promotion-attempt/v1'});

  async function json(actor,method,path,status,label,body,privateReceipt=false,selection) {
    let reply;
    try {reply=await direct(actor?actors[actor].token:null,method,path,body,false,selection);}
    catch {throw new Error(label+': local request did not complete; never retry the fixture.');}
    assert.ok(reply.status===status,label+': unexpected HTTP status.');
    if(privateReceipt) assert.ok(noStore(reply.cache),label+': missing no-store.');
    if(status>=400) return null;
    try{return JSON.parse(reply.bytes);}catch{throw new Error(label+': invalid JSON receipt.');}
  }
  const get=(actor,path,status,label,priv=false,selection)=>json(actor,'GET',path,status,label,undefined,priv,selection);
  const reportRoute=cedar+'/academic-years/'+year+'/terms/'+term+'/my-report-card/children/'+b.learner;
  const wrongRoute=reportRoute.replace(b.learner,sibling);
  const willowRoute=reportRoute.replace(cedar,willow);
  const listRoute=cedar+'/my-report-cards/children/'+b.learner;
  const placementRoute=cedar+'/students/'+b.learner+'/placements';
  const expected={version:1,studentName:learnerName,classLabel,section,termLabel,templateLabel,
    sections:reportSections,exams:[{examTitle:title,subjectLabel,status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:null}],
    attendance:reportAttendance,teacherRemarks:null,principalRemarks:null};
  const expectedList=[{cursor:b.card,yearId:year,termId:term,termLabel,templateLabel,version:1}];
  async function readPdf(actor,path,version,status){
    let reply;
    try {reply=await direct(actor?actors[actor].token:null,'GET',path+'/pdf?version='+version,undefined,true);}
    catch {throw new Error('Exact guardian PDF operation failed.');}
    if(status!==200) {
      assert.ok(reply.status===status&&reply.type!=='application/pdf'&&!startsPdf(reply.bytes),
        'Denied historical scope must not return a PDF.');
      return null;
    }
    assert.ok(reply.status===200&&reply.type==='application/pdf'&&noStore(reply.cache)&&reply.nosniff==='nosniff'&&
      reply.disposition==='attachment; filename="Eduverse-Report-Card.pdf"',
      'Exact historical no-store report attachment required.');
    return checkPdf(reply.bytes,withAttendance);
  }
  const beforePlacements=await get('registrar',placementRoute,200,'Original placement only');
  assert.ok(Array.isArray(beforePlacements)&&beforePlacements.length===1&&beforePlacements[0].yearId===year&&
    beforePlacements[0].classId===cls&&beforePlacements[0].classLabel===classLabel&&beforePlacements[0].section===section,
    'Only the exact original placement may predate the promotion.');
  const before=await get('guardian',reportRoute,200,'Earlier exact guardian report',true);
  same(before,expected,'Only the exact original version one report can be carried forward.');
  same(await get('guardian',listRoute,200,'Earlier exact linked report list',true),expectedList,'Exact prior released card cursor required.');
  const beforePdf=await readPdf('guardian',reportRoute,1,200);
  // The report snapshot alone cannot prove the separate historical exam read still works.
  const resultRoute=cedar+'/my-exams/'+b.exam+'/children/'+b.learner+'/result';
  const expectedMark={version:b.markVersion,status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:null};
  const priorMark=await get('guardian',resultRoute,200,'Original linked released exam result',true);
  same(priorMark,expectedMark,'Guardian exam response must contain only the exact first released result.');
  async function originalWork() {
    same(await get('learner',cedar+'/my-student',200,'Exact original enrolled learner'),{displayName:learnerName},
      'The same verified learner must read the original homework.');
    const own=cedar+'/my-student-homework';
    const list=await get('learner',own,200,'Exact own assignment');
    assert.ok(Array.isArray(list)&&list.length===1&&isId(list[0].id),'Only one original assignment is required.');
    const expected=[{id:list[0].id,title:'Synthetic active-class homework',instructions:'Synthetic original active-class exercise.',
      subjectLabel,classLabel,section,dueOn:b.schoolToday,submissionRevision:1}];
    same(list,expected,'Exact original class, subject, due date and first submission required.');
    const submitted=await get('learner',own+'/'+list[0].id+'/submission',200,'Exact own original submission');
    assert.ok(keys(submitted,['answer','revision','submittedAt'])&&submitted.answer==='Synthetic active-class learner answer.'&&
      submitted.revision===1&&validPromotionInstant(submitted.submittedAt),'Exact same signed learner first answer required.');
    return {list,submitted};
  }
  const beforeHomework=withHomework?await originalWork():null;

  // This is the only mutation. An ambiguous response is terminal, never retried.
  const changed=await json('registrar','PUT',cedar+'/academic-years/'+year+'/students/'+b.learner+'/promotion',
    200,'Single exact registrar promotion',{targetYearId:targetYear,targetClassId:targetClass});
  assert.ok(keys(changed,['studentId','sourceYearId','targetYearId','targetClassId','promotedAt'])&&
    changed.studentId===b.learner&&changed.sourceYearId===year&&changed.targetYearId===targetYear&&
    changed.targetClassId===targetClass&&validPromotionInstant(changed.promotedAt),'Exact first promotion receipt required.');
  const afterPlacements=await get('registrar',placementRoute,200,'Source and exact successor placements');
  assert.ok(Array.isArray(afterPlacements)&&afterPlacements.length===2&&afterPlacements[0].yearId===targetYear&&
    afterPlacements[0].classId===targetClass&&afterPlacements[0].yearLabel===targetYearLabel&&
    afterPlacements[0].classLabel===targetClassLabel&&afterPlacements[0].section==='B'&&
    afterPlacements[0].startsOn==='2028-01-01'&&afterPlacements[0].endsOn==='2028-12-31',
    'Exactly one reviewed successor placement required.');
  same(afterPlacements[1],beforePlacements[0],'Every original placement field must remain intact.');
  same(await get('guardian',reportRoute,200,'Original linked report remains readable',true),before,
    'Promotion must not rewrite or switch the exact historical guardian JSON.');
  same(await get('guardian',listRoute,200,'Original report remains exactly selectable',true),expectedList,
    'Original report selection must not follow the successor.');
  same(await readPdf('guardian',reportRoute,1,200),beforePdf,
    'Exact original rendered text and page bytes must survive promotion.');
  const retainedMark=await get('guardian',resultRoute,200,'Original linked historical exam result',true);
  same(retainedMark,priorMark,'Promotion must preserve the separately visible exact released exam result.');
  await get('wrong',resultRoute,404,'Different signed guardian denied historical exam result');
  await get('wrong',reportRoute,404,'Different signed guardian denied');
  await get('guardian',wrongRoute,404,'Different child denied');
  await get(null,reportRoute,401,'Anonymous report denied');
  await readPdf('wrong',reportRoute,1,404);
  await readPdf('guardian',willowRoute,1,404);
  await readPdf('guardian',reportRoute,2,404);
  if(withHomework) {
    same(await originalWork(),beforeHomework,
      'Promotion must preserve the same historical homework and exact original signed answer.');
    // Only this existing profile has the verified learner from the earlier same-case enrollment.
    await verifyRetainedOwnReport(get,readPdf,expectedList,before,beforePdf);
  }
  assert.ok(b.schoolToday===schoolDay(),'Reviewed school-local day changed.');
  await privateWrite(workspace,'active-report-promotion-result.json',{
    format:'eduverse.active-report-promotion-result/v1',activeBoundarySha256:digest,
    studentId:changed.studentId,sourceYearId:changed.sourceYearId,targetYearId:changed.targetYearId,
    targetClassId:changed.targetClassId,promotedAt:changed.promotedAt,registrarSubject:actors.registrar.subject,
  });
});
