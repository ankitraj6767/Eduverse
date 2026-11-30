// Optional terminal reports-only continuation after independent active-v1 owner audit.
// No V24 promotion or original retention mode may run in the same stack.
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
const year='ae010000-0000-4000-8001-000000000001', cls='ae010000-0000-4000-8002-000000000001';
const term='ae0b0000-0000-4000-8001-000000000001';
const cedar='/schools/'+school;
const learnerName='Synthetic V101 New Applicant';
const termLabel='Synthetic active source term', subjectLabel='Synthetic active-source subject';
const classLabel='QA V101 Receiving Class', section='A';
const title='Synthetic active-class assessment', templateLabel='Synthetic active-class report';
const replacementLabel='Synthetic reviewed replacement report';
const hex=/^[a-f0-9]{64}$/;
const seedZone='Asia/Kolkata';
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

async function privateRead(workspace,name,mode) {
  try {
    const file=await open(workspace+'/'+name,constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
    try {
      const info=await file.stat();
      if(!info.isFile()||info.uid!==process.getuid()||info.nlink!==1||(info.mode&0o777)!==mode||
        info.size<2||info.size>2048) throw new Error();
      const buffer=Buffer.alloc(info.size+1);
      const {bytesRead}=await file.read(buffer,0,buffer.length,0);
      if(bytesRead!==info.size||(await file.stat()).size!==info.size) throw new Error();
      const raw=buffer.subarray(0,bytesRead);
      const record=JSON.parse(raw.toString('utf8'));
      if(!record||typeof record!=='object'||Array.isArray(record)||
         JSON.stringify(record)+'\n'!==raw.toString('utf8')) throw new Error();
      return {record,sha:createHash('sha256').update(raw).digest('hex')};
    } finally {await file.close();}
  } catch {throw new Error('Exact private continuation receipt is required.');}
}

function pdfProof(data,version,label) {
  assert.ok(startsPdf(data)&&data.length>500&&data.length<=pdfLimit,'Bounded complete private PDF required.');
  function run(exe,args,maxBuffer) {
    const r=spawnSync('/usr/bin/'+exe,args,{input:data,timeout:4_000,maxBuffer,env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'}});
    assert.ok(r.status===0&&Buffer.isBuffer(r.stdout)&&r.stdout.length>0,'Local protected PDF witness required.');
    return r.stdout;
  }
  const text=run('pdftotext',['-layout','-','-'],jsonLimit).toString('utf8').normalize('NFKC').replace(/\s+/g,' ').trim();
  const markers=[label,learnerName,termLabel,classLabel+' / '+section,subjectLabel,title];
  const other=version===1?replacementLabel:templateLabel;
  assert.ok(markers.every(mark=>text.includes(mark))&&!text.includes(other)&&
    /77\.5\s*\/\s*100/.test(text)&&[...text.matchAll(/\bRevision (\d+)\b/g)].map(x=>x[1]).join(',')===String(version)&&
    !/[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}|APP-[A-F0-9]{32}/i.test(text),
    'Expected exact synthetic learner, term, visible revision and presentation required.');
  const raster=run('pdftoppm',['-scale-to','384','-'],2*1024*1024);
  assert.ok(raster.subarray(0,3).toString('ascii')==='P6\n','Local bounded raster required.');
  return [text,raster].map(v=>createHash('sha256').update(v).digest('hex'));
}

test('same admitted learner sees original guardian PDF until the signed reviewed replacement is released',
  {timeout:85_000},async()=>{
  assert.ok(process.env.EDUVERSE_SMOKE_REPORT_REPLACEMENT_OPT_IN==='1'&&process.getuid()!==0,
    'Explicit disposable report replacement acceptance opt-in required.');
  assert.ok(![process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_ATTENDANCE_OPT_IN,
    process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_HOMEWORK_OPT_IN,process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_PROMOTION_OPT_IN,
    process.env.NODE_DEBUG,process.env.NODE_DEBUG_NATIVE,process.env.NODE_OPTIONS].some(v=>v!==undefined),
    'Reports-only terminal phase and unmodified Node environment required.');
  const work=await requirePrivateWorkspace(process.env.EDUVERSE_SMOKE_ACTIVE_REPORT_WORKSPACE);
  const {record:b,sha:boundarySha256}=await privateRead(work,'active-report-boundary.json',0o600);
  const {record:owner}=await privateRead(work,'report-replacement-owner-ready.json',0o400);
  const keys=['format','school','caseId','learner','sourceYear','sourceClass','sourceTerm','card','reportVersion',
    'exam','markVersion','guardianSubject','publisherSubject','schoolToday','timeZone'];
  assert.ok(isDeepStrictEqual(Object.keys(b).sort(),keys.sort())&&b.format==='eduverse.active-report-boundary/v1'&&
    b.school===school&&b.sourceYear===year&&b.sourceClass===cls&&b.sourceTerm===term&&b.reportVersion===1&&
    b.markVersion===1&&b.timeZone===seedZone&&b.schoolToday===schoolDay()&&
    [b.caseId,b.learner,b.card,b.exam,b.guardianSubject,b.publisherSubject].every(value=>typeof value==='string'&&uuid.test(value)),
    'Exact first-release private selectors required.');
  assert.ok(isDeepStrictEqual(Object.keys(owner).sort(),['anchor','boundarySha256','format'])&&
    owner.format==='eduverse.report-replacement-owner-ready/v1'&&owner.boundarySha256===boundarySha256&&
    typeof owner.anchor==='string'&&hex.test(owner.anchor),'Exact independent first-release owner fence required.');
  const actors=await signerMap(work);
  assert.ok(actors.guardian.subject===b.guardianSubject&&actors.publisher.subject===b.publisherSubject&&
    actors.guardian.email==='new-member@example.test','Original distinct synthetic actors required.');
  await verifyFonts(work);
  await privateWrite(work,'report-replacement-started.json',{format:'eduverse.report-replacement-started/v1',boundarySha256});

  const termBase=cedar+'/academic-years/'+year+'/terms/'+term;
  const cardPath=termBase+'/students/'+b.learner+'/report-card';
  const reviewPath=cardPath+'/review';
  const familyPath=termBase+'/my-report-card/children/'+b.learner;
  const invoke=(actor,method,path,body,binary=false)=>direct(actors[actor].token,method,path,body,binary);
  async function json(actor,method,path,status,step,body) {
    let r;
    try {r=await invoke(actor,method,path,body);}
    catch {throw new Error(step+': signed loopback request failed.');}
    assert.ok(r.status===status&&(method==='POST'||noStore(r.cache)),step+': exact private status and cache policy required.');
    try {return JSON.parse(r.bytes);}
    catch {throw new Error(step+': private JSON unavailable.');}
    finally {r.bytes.fill(0);}
  }
  const get=(actor,path,step)=>json(actor,'GET',path,200,step);
  const put=(actor,path,step,body)=>json(actor,'PUT',path,200,step,body);
  async function guardianPdf(version,status,label) {
    let r;
    try {r=await invoke('guardian','GET',familyPath+'/pdf?version='+version,undefined,true);}
    catch {throw new Error('Exact guardian PDF request failed.');}
    try {
      assert.ok(r.status===status,'Guardian PDF returned unexpected status.');
      if(status!==200) {
        assert.ok(r.type!=='application/pdf'&&!startsPdf(r.bytes),'An unavailable revision must not return PDF bytes.');
        return null;
      }
      assert.ok(r.type==='application/pdf'&&noStore(r.cache)&&r.nosniff==='nosniff'&&
        r.disposition==='attachment; filename="Eduverse-Report-Card.pdf"','Exact private PDF envelope required.');
      return pdfProof(r.bytes,version,label);
    } finally {r.bytes.fill(0);}
  }
  const cardV1=await get('teacher',cardPath+'?version=1','Original scoped report source');
  const firstTemplate=exactId(cardV1.templateId,'Original report template identity required.');
  const examLine={examTitle:title,subjectLabel,status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:null};
  const published={version:1,studentName:learnerName,classLabel,section,termLabel,templateLabel,
    sections:sectionList,exams:[examLine],attendance:[],teacherRemarks:null,principalRemarks:null};
  const staffContent={...published,exams:[{...examLine,examId:b.exam,markVersion:1}]};
  delete staffContent.version;
  same(cardV1,{id:b.card,templateId:firstTemplate,cardRevision:1,version:1,content:staffContent},
    'Exact owner-attested first report data required.');
  const firstPdf=await guardianPdf(1,200,templateLabel);
  async function stillFirst() {
    same(await get('guardian',familyPath,'Guardian first exact released report'),published,
      'The original released JSON must stay current.');
    same(await guardianPdf(1,200,templateLabel),firstPdf,'Original release render changed prematurely.');
    await guardianPdf(2,404);
  }
  await stillFirst();
  const revised=await json('reviewer','POST',cedar+'/report-card-templates',201,'Reviewer versions the existing template',
    {key:'qa-active-original-class',label:replacementLabel,expectedVersion:1,sections:sectionList});
  const template2=exactId(revised.id,'Exact second template identity required.');
  assert.ok(template2!==firstTemplate,'The template revision must be distinct.');
  same(revised,{id:template2,key:'qa-active-original-class',label:replacementLabel,version:2,sections:sectionList},
    'Expected only the exact replacement template version.');
  const v2draft=await put('teacher',cardPath,'Assigned teacher drafts one original-class replacement',
    {templateId:template2,expectedRevision:1});
  const draft={id:b.card,templateId:template2,cardRevision:2,version:2,content:{...staffContent,templateLabel:replacementLabel}};
  same(v2draft,draft,'Draft must preserve original placement and captured academic evidence.');
  await stillFirst();
  const approval=await put('reviewer',reviewPath,'Distinct reviewer approves replacement',
    {action:'APPROVE',expectedReviewRevision:2,version:2});
  same(approval,{review:{reviewRevision:3,approvedVersion:2,releasedVersion:1},current:draft},
    'Approval must not switch the released version.');
  await stillFirst();
  const release=await put('publisher',reviewPath,'Separate publisher releases exactly the reviewed version',
    {action:'RELEASE',expectedReviewRevision:3,version:2});
  same(release,{review:{reviewRevision:4,approvedVersion:2,releasedVersion:2},current:draft},'Exact replacement receipt required.');
  same(await get('guardian',familyPath,'Linked guardian reads exact replacement'),
    {...published,version:2,templateLabel:replacementLabel},'Exact same learner and report with new released label required.');
  const newPdf=await guardianPdf(2,200,replacementLabel);
  assert.ok(newPdf.every((v,i)=>v!==firstPdf[i]),'Replacement must have independently changed rendered content.');
  await guardianPdf(1,404);
  same(await get('teacher',cardPath+'?version=1','Authorized private historical report source'),
    {...cardV1,cardRevision:2},'Immutable stored report v1 content must survive replacement.');
  assert.ok(b.schoolToday===schoolDay(),'The reviewed school-day changed; discard this synthetic stack.');
  await privateWrite(work,'report-replacement-finished.json',
    {format:'eduverse.report-replacement-finished/v1',boundarySha256,anchor:owner.anchor,replacementTemplate:template2});
});
