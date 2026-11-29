// Branch-only synthetic signed proof. Run after exact V101 owner audit once,
// never after V102. No promotion, payment, custody, or provider operation.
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
const term='ae0b0000-0000-4000-8001-000000000001', subject='ae0b0000-0000-4000-8002-000000000001';
const termLabel='Synthetic active source term', subjectLabel='Synthetic active-source subject';
const studentNumber='QA-V101-NEW-LEARNER', learnerName='Synthetic V101 New Applicant';
const classLabel='QA V101 Receiving Class', section='A';
const title='Synthetic active-class assessment', templateLabel='Synthetic active-class report';
const seedZone='Asia/Kolkata';
const publicReceipt='/public/schools/cedar-school/admission-forms/qa-admission-invoice/my-application';
const actorSlots=Object.freeze({reviewer:'registrar',teacher:'reviewer',publisher:'publisher',guardian:'guardian',wrong:'student'});
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const fontNames=['NotoSans-Regular.ttf','NotoSans-Bold.ttf','NotoSansDevanagari-Regular.ttf','NotoSansDevanagari-Bold.ttf'];
const fontHelperPin='6de2b7ad1f92a279387da330bec326e6333bda261869828151679ce5a1d01b07';
const noStore = value => typeof value==='string' && value.split(',').some(s=>s.trim().toLowerCase()==='no-store');
const startsPdf = data => data.subarray(0,5).toString('ascii')==='%PDF-';
const same = (a,b,why)=>assert.ok(isDeepStrictEqual(a,b),why);
const exactId = (value,why)=>{assert.ok(typeof value==='string'&&uuid.test(value),why); return value;};
const sectionList=[{kind:'EXAM_RESULTS',heading:'Exam results'}];

class LoopbackOnly extends Agent {
  createConnection(){ return connect({host,port,family:4,autoSelectFamily:false}); }
}

async function direct(actorToken, method, path, body, binary=false) {
  const cap=binary?pdfLimit:jsonLimit;
  const headers={Accept:binary?'application/pdf, application/problem+json;q=0.9, application/json;q=0.8':'application/json'};
  if(actorToken) headers.Authorization='Bearer '+actorToken;
  let payload;
  if(body!==undefined) {
    payload=Buffer.from(JSON.stringify(body),'utf8');
    assert.ok(payload.length>0&&payload.length<=8192,'Bounded synthetic request required.');
    headers['Content-Type']='application/json';
    headers['Content-Length']=payload.length;
  }
  if(!['GET','PUT','POST'].includes(method)||!path.startsWith('/')||path.startsWith('//')||path.length>1024)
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
  } catch {throw new Error('Five distinct verified disposable signers are required.');}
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
  const parsed=spawnSync('/usr/bin/pdftotext',['-layout','-','-'],{input:data,timeout:4_000,maxBuffer:jsonLimit,
    env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'}});
  assert.ok(parsed.status===0&&Buffer.isBuffer(parsed.stdout)&&parsed.stdout.length>0,'Local protected PDF extraction required.');
  const text=parsed.stdout.toString('utf8').normalize('NFKC').replace(/\s+/g,' ');
  const marks=[templateLabel,learnerName,termLabel,classLabel+' / '+section,subjectLabel,title];
  assert.ok(marks.every(mark=>text.includes(mark))&&/77\.5\s*\/\s*100/.test(text)&&
    [...text.matchAll(/\bRevision (\d+)\b/g)].map(m=>m[1]).join(',')==='1'&&
    !/[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}|APP-[A-F0-9]{32}/i.test(text),
    'First active-class report PDF content must match exactly.');
  if(withAttendance) assert.ok(/\bAttendance\b/.test(text)&&
    [...text.matchAll(/\bPresent\s+(\d+)\b/g)].map(m=>m[1]).join(',')==='1'&&
    !/\b(?:Absent|Late|Excused)\s+\d+\b/.test(text),'Captured PDF attendance must show only the separately approved day.');
}

test('signed active-class report and guardian PDF precede any learner promotion', {timeout:75_000}, async()=>{
  if(process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_OPT_IN!=='1'||
    ['NODE_OPTIONS','NODE_DEBUG','NODE_DEBUG_NATIVE','NODE_V8_COVERAGE','NODE_USE_ENV_PROXY'].some(k=>process.env[k]!==undefined))
    throw new Error('Explicit private active-report opt-in with clean Node environment required.');
  const attendanceMode=process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_ATTENDANCE_OPT_IN;
  if(attendanceMode!==undefined&&attendanceMode!=='1')
    throw new Error('Invalid optional active-report attendance selection.');
  const withAttendance=attendanceMode==='1';
  const homeworkMode=process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_HOMEWORK_OPT_IN;
  if(homeworkMode!==undefined&&(homeworkMode!=='1'||!withAttendance))
    throw new Error('Active homework requires explicit active attendance selection.');
  const withHomework=homeworkMode==='1';
  // This standalone extension is not qualified with the exam-only V24/PDF sidecar.
  if(withAttendance&&process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_PROMOTION_OPT_IN!==undefined)
    throw new Error('Attendance capture and historical promotion require separate qualification.');
  const reportSections=withAttendance?[...sectionList,{kind:'ATTENDANCE_SUMMARY',heading:'Attendance'}]:sectionList;
  const reportAttendance=withAttendance?[{status:'PRESENT',recordedDays:1}]:[];
  const workspace=await requirePrivateWorkspace(process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_WORKSPACE);
  const day=process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_LOCAL_DAY;
  assert.ok(typeof day==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(day)&&day===schoolDay(),
    'Independently verified current school-local day required.');
  const actors=await signerMap(workspace);
  if(withHomework) {
    const {learner}=await signerMap(workspace,{learner:'learner'},'lifecycle-learner.json');
    assert.ok(/^synthetic-v103-learner-[a-f0-9]{12}@example\.test$/.test(learner.email)&&
      Object.values(actors).every(actor=>actor.subject!==learner.subject&&actor.email!==learner.email),
      'A distinct new verified disposable learner signer is required.');
    actors.learner=learner;
  }
  await verifyFonts(workspace);
  // Scope is synthetic and disposable; a started/ambiguous attempt never retries.
  await privateWrite(workspace,'active-report-started.json',{format:'eduverse.active-report-attempt/v1'});

  async function json(actor,method,path,expected,step,body,privateReceipt=false) {
    let response;
    try { response=await direct(actor?actors[actor].token:null,method,path,body); }
    catch { throw new Error(step+': local signed request failed.'); }
    assert.ok(response.status===expected,step+': unexpected HTTP status.');
    if(privateReceipt) assert.ok(noStore(response.cache),step+': private response must be no-store.');
    if(expected>=400||expected===204) return null;
    try {return JSON.parse(response.bytes);}
    catch {throw new Error(step+': invalid captured JSON.');}
  }
  const get=(actor,path,status,step,privateReceipt=false)=>json(actor,'GET',path,status,step,undefined,privateReceipt);
  const post=(actor,path,status,step,body,privateReceipt=false)=>json(actor,'POST',path,status,step,body,privateReceipt);
  const put=(actor,path,status,step,body,privateReceipt=false)=>json(actor,'PUT',path,status,step,body,privateReceipt);
  async function pdf(actor,route,version,expected) {
    let reply;
    try {reply=await direct(actor?actors[actor].token:null,'GET',route+'/pdf?version='+version,undefined,true);}
    catch {throw new Error('Exact guardian PDF operation failed.');}
    if(expected!==200) {
      assert.ok(reply.status===expected&&reply.type!=='application/pdf'&&!startsPdf(reply.bytes),
        'Denied scope must not return PDF content.');
      return;
    }
    assert.ok(reply.status===200&&reply.type==='application/pdf'&&noStore(reply.cache)&&reply.nosniff==='nosniff'&&
      reply.disposition==='attachment; filename="Eduverse-Report-Card.pdf"',
      'Exact private PDF envelope required.');
    checkPdf(reply.bytes,withAttendance);
  }
  const receipt=await get('guardian',publicReceipt,200,'Original verified application');
  assert.ok(receipt?.outcome==='ADMITTED'&&typeof receipt.reference==='string'&&/^APP-[A-F0-9]{32}$/.test(receipt.reference),
    'Actual previously admitted V101 case required.');
  const cases=await get('reviewer',cedar+'/admission-cases?limit=5',200,'Exact earlier registrar intake');
  assert.ok(Array.isArray(cases)&&cases.length===1&&cases[0].reference===receipt.reference&&
    cases[0].outcome==='ADMITTED'&&cases[0].revision===2&&cases[0].applicantName===learnerName,
    'One exact previously admitted V101 case required.');
  const caseId=exactId(cases[0].id,'Exact admission case pin required.');
  const enrollment=await get('reviewer',cedar+'/admission-cases/'+caseId+'/enrollment',200,'Exact earlier enrollment');
  assert.ok(enrollment.caseId===caseId&&enrollment.studentNumber===studentNumber,'Same V101 enroll receipt required.');
  const learner=exactId(enrollment.studentId,'Exact enrolled learner required.');
  assert.ok(learner!==sibling,'Existing peer cannot stand in for admitted learner.');
  async function onlyOriginalPlacement(){
    const placements=await get('reviewer',cedar+'/students/'+learner+'/placements',200,'Only original placement');
    assert.ok(Array.isArray(placements)&&placements.length===1&&placements[0].yearId===year&&
      placements[0].classId===cls&&placements[0].classLabel===classLabel&&placements[0].section===section&&
      /^\d{4}-\d{2}-\d{2}$/.test(placements[0].startsOn)&&/^\d{4}-\d{2}-\d{2}$/.test(placements[0].endsOn)&&
      placements[0].startsOn<=day&&day<=placements[0].endsOn,
      'Exact learner must remain in original active class only.');
  }
  await onlyOriginalPlacement();
  if(withAttendance) {
    // Record and formally correct the single reviewed day before any score or
    // report writes. Do not manufacture attendance report counts.
    const dayRoute=cedar+'/academic-years/'+year+'/classes/'+cls+'/attendance/'+day;
    const correction=dayRoute+'/corrections';
    const familyDay=cedar+'/my-attendance/children/'+learner+'?from='+day+'&to='+day;
    const requestReason='Synthetic same-day attendance correction';
    const decisionReason='Reviewed original active-class attendance';
    const exactFamily=(status)=>[{cursor:day+'~'+year,date:day,status,classLabel,section,yearLabel:'QA V101 Billing Year'}];
    const teacherCap=await get('teacher',correction+'/capabilities',200,'Exact same-day teacher correction capability',true);
    const reviewerCap=await get('reviewer',correction+'/capabilities',200,'Exact same-day review capability',true);
    assert.ok(teacherCap.canRequest===true&&teacherCap.canDecide===false&&
      reviewerCap.canRequest===false&&reviewerCap.canDecide===true&&
      teacherCap.classLabel===classLabel&&reviewerCap.classLabel===classLabel&&
      teacherCap.section===section&&reviewerCap.section===section,'Separate exact class record and review authority required.');
    const readFamily=()=>get('guardian',familyDay,200,'Exact linked current attendance',true);
    same(await readFamily(),[],'First exact original-class attendance must not be preseeded.');
    const attempt={status:'ABSENT',expectedRevision:0};
    await put('guardian',dayRoute+'/'+learner,403,'Guardian may not record attendance',attempt);
    const first=await put('teacher',dayRoute+'/'+learner,200,'Assigned teacher records original ABSENT',attempt);
    same(first,{studentId:learner,status:'ABSENT',revision:1},'Exact initial teacher mark and revision one required.');
    const pending=await post('teacher',correction,201,'Exact same-day correction request',{
      studentId:learner,expectedMarkRevision:1,requestedStatus:'PRESENT',reason:requestReason,
    },true);
    const correctionId=exactId(pending.id,'Exact original pending correction required.');
    assert.ok(pending.studentId===learner&&pending.originalStatus==='ABSENT'&&pending.originalRevision===1&&
      pending.requestedStatus==='PRESENT'&&pending.state==='PENDING'&&pending.revision===0&&
      pending.reason===requestReason&&pending.decisionReason===null&&pending.canDecide===false,
      'Pending correction must bind the exact original revision without applying.');
    same(await readFamily(),exactFamily('ABSENT'),'Proposed state must not replace the existing family mark.');
    const approve={expectedRevision:0,decision:'APPROVE',reason:decisionReason};
    const decisionPath=correction+'/'+correctionId+'/decision';
    await put('teacher',decisionPath,403,'Original requester cannot approve own correction',approve);
    const reviewed=await put('reviewer',decisionPath,200,'Separate scoped reviewer approves exact correction',approve,true);
    assert.ok(reviewed.id===correctionId&&reviewed.studentId===learner&&reviewed.originalStatus==='ABSENT'&&
      reviewed.originalRevision===1&&reviewed.requestedStatus==='PRESENT'&&reviewed.state==='APPROVED'&&
      reviewed.revision===1&&reviewed.reason===requestReason&&reviewed.decisionReason===decisionReason&&
      reviewed.canDecide===false,'Exact single approved correction and revision required.');
    same(await get('teacher',dayRoute,200,'Exact applied original-class mark'),
      [{studentId:learner,status:'PRESENT',revision:2}],'Approved correction must be the only applied attendance change.');
    same(await readFamily(),exactFamily('PRESENT'),'Same guardian must see only the final approved current day.');
    await get('wrong',familyDay,404,'Other linked guardian must not see original learner attendance');
  }
  if(withHomework) {
    // No draft/answer is preseeded. Opt-in is after active attendance, before
    // any exam or report write and while the original class is the sole placement.
    const own=cedar+'/my-student-homework';
    const invitePath=cedar+'/students/'+learner+'/account-invites';
    const redeemPath=cedar+'/member-invites/redeem';
    const myStudent=cedar+'/my-student';
    const title='Synthetic active-class homework';
    const instructions='Synthetic original active-class exercise.';
    const answer='Synthetic active-class learner answer.';
    const exactHomework=cedar+'/academic-years/'+year+'/classes/'+cls+'/homework';
    await get('learner',myStudent,404,'Fresh verified signer is not yet linked');
    await get('learner',own,403,'Unlinked signer cannot see homework');
    await post('guardian',invitePath,403,'Guardian cannot create a learner account invite',{email:actors.learner.email});
    const invite=await post('reviewer',invitePath,201,'Exact original learner account invite',
      {email:actors.learner.email},true);
    assert.ok(invite&&Object.keys(invite).sort().join(',')==='expiresAt,id,token'&&
      uuid.test(invite.id)&&typeof invite.token==='string'&&/^[-\w]{43}$/.test(invite.token)&&
      Number.isFinite(Date.parse(invite.expiresAt)),'Only exact private one-time invitation receipt required.');
    await post('wrong',redeemPath,404,'Different verified signer cannot redeem original learner invite',{token:invite.token});
    await post('learner',redeemPath,204,'Independent verified signer bound to exact original learner',{token:invite.token});
    same(await get('learner',myStudent,200,'Original genuine learner account'),{displayName:learnerName},
      'Exact enrolled learner own view required.');
    same(await get('learner',own,200,'No existing own homework'),[],'Original learner has no preseeded homework.');
    const assignment=await post('teacher',exactHomework,201,'Assigned teacher creates exact current-class homework',
      {termId:term,subjectId:subject,title,instructions,dueOn:day});
    const homeworkId=exactId(assignment.id,'Exact new homework required.');
    assert.ok(assignment.revision===0&&assignment.published===false&&assignment.dueOn===day&&
      assignment.subjectId===subject&&assignment.termId===term&&assignment.title===title&&assignment.instructions===instructions,
      'Exact first unpublished assignment in original active subject required.');
    const staffPath=exactHomework+'/'+homeworkId;
    const minePath=own+'/'+homeworkId+'/submission';
    same(await get('learner',own,200,'Draft does not reach learner'),[],'Draft must remain invisible.');
    await put('learner',minePath,404,'Draft must not accept answers',{answer,expectedRevision:0});
    const published=await put('teacher',staffPath+'/publication',200,'Teacher publishes exact current assignment',
      {published:true,expectedRevision:0});
    assert.ok(published.id===homeworkId&&published.published===true&&published.revision===1,
      'First publication requires exact original assignment.');
    const firstFamily={id:homeworkId,title,instructions,subjectLabel,classLabel,section,dueOn:day};
    same(await get('learner',own,200,'Only exact own published homework'),
      [{...firstFamily,submissionRevision:null}],'Own class homework and unsubmitted state required.');
    same(await get('guardian',cedar+'/my-homework',200,'Original linked guardian sees exact published homework'),
      [firstFamily],'Guardian assignment projection must not include answer or receipt.');
    await put('guardian',minePath,403,'Guardian cannot substitute for signed learner',{answer,expectedRevision:0});
    await get('wrong',minePath,403,'Other verified account lacks own learner scope');
    const submitted=await put('learner',minePath,200,'Exact active learner submits first answer',{answer,expectedRevision:0});
    assert.ok(Object.keys(submitted).sort().join(',')==='answer,revision,submittedAt'&&submitted.answer===answer&&
      submitted.revision===1&&Number.isFinite(Date.parse(submitted.submittedAt)),
      'Exact initial independently signed submission receipt required.');
    same(await get('learner',minePath,200,'Exact own stored answer'),submitted,
      'Original verified learner sees only that submission.');
    const reviewed=await get('teacher',staffPath+'/submissions',200,'Assigned staff reads exact submission');
    assert.ok(Array.isArray(reviewed)&&reviewed.length===1&&reviewed[0].studentId===learner&&
      reviewed[0].studentName===learnerName&&reviewed[0].answer===answer&&reviewed[0].revision===1&&
      reviewed[0].submittedAt===submitted.submittedAt,'Only exact same-learner answer in teacher scope required.');
    await get('guardian',staffPath+'/submissions',403,'Guardian cannot access the staff submission view');
    await get('learner',minePath.replace(cedar,willow),403,'Own submission cannot cross schools');
    await onlyOriginalPlacement();
  }
  const classTerm=cedar+'/academic-years/'+year+'/terms/'+term;
  const staffCard=classTerm+'/students/'+learner+'/report-card';
  const reviewRoute=staffCard+'/review';
  const guardianRoute=classTerm+'/my-report-card/children/'+learner;
  const cardList=cedar+'/my-report-cards/children/'+learner;
  await get('teacher',staffCard,404,'First report draft initially absent');
  same(await get('guardian',cardList,200,'No earlier report publication',true),[],'No report may already be published.');

  const exams=cedar+'/exam-sessions';
  const sessionInput={yearId:year,termId:term,classId:cls,subjectId:subject,title,examOn:day,startsAt:'09:00',endsAt:'10:00'};
  await post('teacher',exams,403,'Mark author cannot schedule',sessionInput);
  const session=await post('reviewer',exams,201,'Exact active original-class exam schedule',sessionInput);
  const exam=exactId(session.id,'Exact created exam required.');
  assert.ok(session.revision===0&&session.state==='DRAFT'&&session.yearId===year&&session.classId===cls&&
    session.termId===term&&session.subjectId===subject&&session.examOn===day,'Exact current term exam schedule required.');
  const examRoute=exams+'/'+exam;
  const published=await put('reviewer',examRoute+'/state',200,'Scheduled exam publication',{state:'PUBLISHED',expectedRevision:0});
  assert.ok(published.state==='PUBLISHED'&&published.revision===1,'Exact exam scheduled for scoring.');
  const policy=await post('reviewer',examRoute+'/mark-policy',201,'Exact score policy',{maximumPoints:100});
  assert.ok(policy.maximumPoints===100,'Exact maximum points required.');

  const markRoute=examRoute+'/students/'+learner+'/mark';
  const resultRoute=cedar+'/my-exams/'+exam+'/children/'+learner+'/result';
  const input={status:'SCORED',points:77.5,expectedRevision:0};
  const markChange=(actor,action,revision,status,step)=>put(actor,markRoute+'/state',status,step,{action,expectedRevision:revision,version:1});
  await get('guardian',resultRoute,404,'Scheduled exam cannot disclose unreleased mark');
  await put('guardian',markRoute,403,'Guardian cannot enter marks',input);
  await put('teacher',examRoute+'/students/'+sibling+'/mark',404,'Teacher denies unrelated class',input);
  const draft=await put('teacher',markRoute,200,'Exact assigned teacher enters first mark',input);
  assert.ok(draft.version===1&&draft.revision===1&&draft.points===77.5&&draft.approvedVersion===null,'Exact first draft mark required.');
  await markChange('teacher','APPROVE',1,403,'Mark author cannot approve');
  const approved=await markChange('reviewer','APPROVE',1,200,'Distinct reviewer approves exact captured score');
  assert.ok(approved.approvedVersion===1&&approved.releasedVersion===null&&approved.revision===2,
    'Approval cannot stand in for result delivery.');
  await get('guardian',resultRoute,404,'Approved mark remains private');
  await markChange('reviewer','RELEASE',2,403,'Review authority cannot release mark');
  const publishedMark=await markChange('publisher','RELEASE',2,200,'Independent publisher releases exact mark');
  assert.ok(publishedMark.releasedVersion===1&&publishedMark.revision===3,'Only exact first mark may be released.');
  const result={version:1,status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:null};
  same(await get('guardian',resultRoute,200,'Original guardian sees exact mark',true),result,'Exact minimal guardian result required.');

  const template=await post('reviewer',cedar+'/report-card-templates',201,'Exam-only versioned report template',
    {key:'qa-active-original-class',label:templateLabel,expectedVersion:0,sections:reportSections});
  const templateId=exactId(template.id,'Exact created report template required.');
  assert.ok(template.version===1&&template.label===templateLabel,'Exact first report template required.');
  const cardDraft=await put('teacher',staffCard,200,'Original assigned teacher captures first report',
    {templateId,expectedRevision:0},true);
  const card=exactId(cardDraft.id,'Exact captured report identity required.');
  assert.ok(cardDraft.version===1&&cardDraft.cardRevision===1&&cardDraft.templateId===templateId,
    'Exact first captured report required.');
  const examLine={examTitle:title,subjectLabel,status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:null};
  same(cardDraft.content.exams,[{...examLine,examId:exam,markVersion:1}],'Draft must pin exact released mark version.');
  same(cardDraft.content.sections,reportSections,'Draft must use the exact authorized template sections.');
  same(cardDraft.content.attendance,reportAttendance,withAttendance?
    'Draft must capture one exact reviewed PRESENT school-day.':'Attendance evidence must not be implied by this slice.');
  const change=(actor,action,revision,status,step)=>put(actor,reviewRoute,status,step,
    {action,expectedReviewRevision:revision,version:1},status===200);
  await change('teacher','APPROVE',0,403,'Report author cannot approve');
  const cardApproved=await change('reviewer','APPROVE',0,200,'Distinct reviewer approves exact report');
  same(cardApproved.review,{reviewRevision:1,approvedVersion:1,releasedVersion:null},'Approval not publication.');
  await get('guardian',guardianRoute,404,'Approved report remains unreadable');
  await pdf('guardian',guardianRoute,1,404);
  await change('reviewer','RELEASE',1,403,'Reviewer cannot release');
  const publishedCard=await change('publisher','RELEASE',1,200,'Manual direct report release');
  same(publishedCard.review,{reviewRevision:2,approvedVersion:1,releasedVersion:1},'Exact first report release required.');
  const report={version:1,studentName:learnerName,classLabel,section,termLabel,templateLabel,sections:reportSections,
    exams:[examLine],attendance:reportAttendance,teacherRemarks:null,principalRemarks:null};
  same(await get('guardian',guardianRoute,200,'Verified exact original guardian JSON',true),report,
    'Guardian report must identify same original lesson and score without staff/source IDs.');
  same(await get('guardian',cardList,200,'Exact linked released report listing',true),
    [{cursor:card,yearId:year,termId:term,termLabel,templateLabel,version:1}],'Only exact new release may be listed.');
  await pdf('guardian',guardianRoute,1,200);
  await pdf('guardian',guardianRoute,2,404);
  await pdf('wrong',guardianRoute,1,404);
  await pdf('guardian',guardianRoute.replace(cedar,willow),1,404);
  await get('guardian',guardianRoute.replace(learner,sibling),404,'Different learner denied');
  await get(null,guardianRoute,401,'Unsigned family read denied');
  await onlyOriginalPlacement();
  assert.ok(day===schoolDay(),'School-local date changed within the exact proof.');
  await privateWrite(workspace,'active-report-boundary.json',{
    format:'eduverse.active-report-boundary/v1',school,caseId,learner,sourceYear:year,sourceClass:cls,
    sourceTerm:term,card,reportVersion:1,exam,markVersion:1,guardianSubject:actors.guardian.subject,
    publisherSubject:actors.publisher.subject,schoolToday:day,timeZone:seedZone,
  });
});
