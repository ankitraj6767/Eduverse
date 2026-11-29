import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {lstat, open, readFile, realpath} from 'node:fs/promises';
import {resolve} from 'node:path';
import {Agent, request} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {isDeepStrictEqual} from 'node:util';

const host = '127.0.0.1';
const port = 8080;
const maxJson = 64 * 1024;
const maxPdf = 512 * 1024;
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const cedar = '/schools/ab100000-0000-4000-8000-000000000001';
const year = 'ae010000-0000-4000-8001-000000000001';
const term = 'ae040000-0000-4000-8001-000000000001';
const studentNumber = 'QA-V101-NEW-LEARNER';
const applicantName = 'Synthetic V101 New Applicant';
const formReceipt = '/public/schools/cedar-school/admission-forms/qa-admission-invoice/my-application';
const yearTerm = cedar + '/academic-years/' + year + '/terms/' + term;
const own = yearTerm + '/my-report-card';
const exactOwn = own + '/exact';
const unlinkedChild = 'ae010000-0000-4000-8003-000000000001';
const absentCard = '00000000-0000-4000-8000-000000000001';
const templateLabel = 'Synthetic V104 captured report';
const termLabel = 'Synthetic V104 historical source term';
const examTitle = 'Synthetic V104 retrospective assessment';
const subjectLabel = 'Synthetic retained-source subject';
const fontNames = ['NotoSans-Regular.ttf','NotoSans-Bold.ttf',
  'NotoSansDevanagari-Regular.ttf','NotoSansDevanagari-Bold.ttf'];
const fontHelperPin = '6de2b7ad1f92a279387da330bec326e6333bda261869828151679ce5a1d01b07';
const noStore = value => typeof value === 'string' &&
  value.split(',').some(part => part.trim().toLowerCase() === 'no-store');
const same = (a,b,why) => assert.ok(isDeepStrictEqual(a,b),why);
const exactId = (value,why) => { assert.ok(typeof value === 'string' && uuid.test(value),why); return value; };
const hash = bytes => createHash('sha256').update(bytes).digest('hex');

class LoopbackOnly extends Agent {
  createConnection() { return connect({host,port,family:4,autoSelectFamily:false}); }
}

async function directGet(actorToken, path, binary, selection) {
  if(selection && (path!==exactOwn||binary||!uuid.test(selection.cursor)||
    !Number.isSafeInteger(selection.version)||selection.version<1))throw new Error('Invalid exact report selector.');
  // Cursor is never in the path. Permit a safe JSON error envelope even when requesting a PDF.
  const headers={Authorization:'Bearer '+actorToken,Accept:binary?
    'application/pdf, application/problem+json;q=0.9, application/json;q=0.8':'application/json'};
  if(selection) {
    headers['X-Eduverse-Report-Cursor']=selection.cursor;
    headers['X-Eduverse-Report-Version']=String(selection.version);
  }
  const cap = binary ? maxPdf : maxJson;
  const agent = new LoopbackOnly({keepAlive:false});
  try {
    return await new Promise((ok,reject) => {
      const fail=()=>reject(new Error('Exact signed read failed.'));
      const req=request({protocol:'http:',hostname:host,port,method:'GET',path:'/api/v1'+path,agent,
        maxHeaderSize:8192,signal:AbortSignal.timeout(8_000),headers}, res=>{
        let length=0;
        const chunks=[];
        res.on('error',fail);
        res.on('aborted',fail);
        res.on('data',chunk=>{
          length+=chunk.length;
          if(length>cap) { fail(); res.destroy(); return; }
          chunks.push(chunk);
        });
        res.on('end',()=>{
          if(!res.complete) { fail(); return; }
          ok({status:res.statusCode,bytes:Buffer.concat(chunks,length),cache:res.headers['cache-control'],
            type:res.headers['content-type'],disposition:res.headers['content-disposition'],
            nosniff:res.headers['x-content-type-options']});
        });
      });
      req.on('error',fail);
      req.end(); // Cannot follow redirects or send a body/mutation.
    });
  } finally { agent.destroy(); }
}

async function requireFrozenFonts(workspace) {
  const fontDir=workspace+'/report-fonts';
  const stat=await lstat(fontDir);
  assert.ok(stat.isDirectory()&&stat.uid===process.getuid()&&(stat.mode&0o777)===0o700,
    'A private preverified font directory is required.');
  for(const name of fontNames) {
    const info=await lstat(fontDir+'/'+name);
    assert.ok(info.isFile()&&info.uid===process.getuid()&&(info.mode&0o777)===0o400,
      'Private frozen report fonts are required.');
  }
  const helper=fileURLToPath(new URL('../../../scripts/lib/synthetic-report-fonts.py',import.meta.url));
  const info=await lstat(helper);
  assert.ok(info.isFile()&&info.size>0&&info.size<16*1024&&hash(await readFile(helper))===fontHelperPin,
    'The exact reviewed report font helper is required.');
  const checked=spawnSync('/usr/bin/python3',['-I',helper,fontDir],
    {timeout:5_000,maxBuffer:4096,env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'}});
  assert.ok(checked.status===0,'Exact synthetic font verification failed.');
}

async function loadPrivateSigners(workspace, basename, slots) {
  try {
    const handle=await open(workspace+'/'+basename,constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
    try {
      const info=await handle.stat();
      if(!info.isFile()||info.uid!==process.getuid()||(info.mode&0o077)||info.nlink!==1||
        info.size<1||info.size>=65_536) throw new Error();
      const bytes=Buffer.alloc(info.size+1);
      const {bytesRead}=await handle.read(bytes,0,bytes.length,0);
      if(bytesRead!==info.size||(await handle.stat()).size!==info.size) throw new Error();
      const parsed=JSON.parse(bytes.subarray(0,bytesRead).toString('utf8'));
      if(!parsed?.tokens||typeof parsed.tokens!=='object'||Array.isArray(parsed.tokens)) throw new Error();
      return Object.fromEntries(slots.map(slot=>[slot,parsed.tokens[slot]]));
    } finally { await handle.close(); }
  } catch { throw new Error('A private disposable signed fixture is required.'); }
}

function claims(token, now) {
  try {
    if(typeof token!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(token)) throw new Error();
    const value=JSON.parse(Buffer.from(token.split('.')[1],'base64url'));
    const audience=Array.isArray(value?.aud)?value.aud:[value?.aud];
    if(typeof value.sub!=='string'||!uuid.test(value.sub)||!['http://localhost:8081/realms/eduverse','http://127.0.0.1:8081/realms/eduverse'].includes(value.iss)||
      !audience.includes('eduverse-api')||!Number.isSafeInteger(value.iat)||!Number.isSafeInteger(value.exp)||
      value.iat>now+5||value.exp<=now+5||value.exp<=value.iat||value.exp-value.iat>300||
      value.email_verified!==true||typeof value.email!=='string'||!value.email.endsWith('@example.test')) throw new Error();
    return value;
  } catch { throw new Error('Fresh disposable eduverse-api signer claims are required.'); }
}

const startsPdf = bytes => Buffer.isBuffer(bytes)&&bytes.subarray(0,5).toString('ascii')==='%PDF-';

// Adapt the independent bounded Poppler oracle. Full-page pixel hashing ignores
// dynamic PDF creation metadata; exact public synthetic report text adds content checks.
export function fingerprintPdf(bytes, learnerName) {
  assert.ok(startsPdf(bytes)&&bytes.length>500&&bytes.length<=maxPdf,'A bounded signed synthetic PDF is required.');
  const run=(binary,args,maxBuffer)=>{
    const result=spawnSync('/usr/bin/'+binary,args,{input:bytes,timeout:4_000,maxBuffer,
      env:{PATH:'/usr/bin:/bin',LANG:'C.UTF-8'}});
    assert.ok(result.status===0&&Buffer.isBuffer(result.stdout)&&result.stdout.length>0,'Local PDF extraction required.');
    return result.stdout;
  };
  const text=run('pdftotext',['-layout','-','-'],maxJson).toString('utf8').replace(/\s+/g,' ');
  assert.ok([templateLabel,learnerName,termLabel,'QA V101 Receiving Class / A','Revision 1',subjectLabel,examTitle]
    .every(value=>text.includes(value))&&/77\.5\s*\/\s*100/.test(text)&&/\bPresent\s+1\b/.test(text)&&
    [...text.matchAll(/\bRevision (\d+)\b/g)].map(match=>match[1]).join(',')==='1'&&
    !/[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}|APP-[A-F0-9]{32}/i.test(text),'Exact synthetic first-report PDF content required.');
  const raster=run('pdftoppm',['-scale-to','384','-'],2*1024*1024);
  assert.ok(raster.subarray(0,3).toString('ascii')==='P6\n','Local PDF page raster required.');
  return hash(raster);
}

export async function proveV104FirstPdf(get, fingerprint=fingerprintPdf) {
  async function json(actor,path,privateReceipt=false,selection) {
    const reply=await get(actor,path,false,selection);
    assert.ok(reply.status===200&&Buffer.isBuffer(reply.bytes)&&reply.bytes.length<=maxJson&&
      (!privateReceipt||noStore(reply.cache)),'Exact signed JSON receipt required.');
    try { return JSON.parse(reply.bytes); }
    catch { throw new Error('Invalid exact signed JSON receipt.'); }
  }
  const receipt=await json('guardian',formReceipt);
  assert.ok(receipt?.outcome==='ADMITTED'&&/^APP-[A-F0-9]{32}$/.test(receipt.reference),'The V101 admission receipt is required.');
  const cases=await json('registrar',cedar+'/admission-cases?limit=5');
  assert.ok(Array.isArray(cases)&&cases.length===1&&cases[0].reference===receipt.reference&&
    cases[0].outcome==='ADMITTED'&&cases[0].revision===2,'The V101 exact admitted case is required.');
  const caseId=exactId(cases[0].id,'The exact V101 admission case is required.');
  const enrollment=await json('registrar',cedar+'/admission-cases/'+caseId+'/enrollment');
  assert.ok(enrollment.caseId===caseId&&enrollment.studentNumber===studentNumber,'The exact V101 enrollment is required.');
  const learner=exactId(enrollment.studentId,'The exact admitted learner is required.');
  const guardian=own+'/children/'+learner;
  const profile=await json('learner',cedar+'/my-student');
  const name=profile?.displayName;
  assert.ok(name===applicantName&&name===cases[0].applicantName,
    'The V103 verified learner must match the V101 admission.');
  const expected={version:1,studentName:name,classLabel:'QA V101 Receiving Class',section:'A',termLabel,templateLabel,
    sections:[{kind:'EXAM_RESULTS',heading:'Exam results'},{kind:'ATTENDANCE_SUMMARY',heading:'Attendance'}],
    exams:[{examTitle,subjectLabel,status:'SCORED',points:77.5,maximumPoints:100,gradeLabel:null}],
    attendance:[{status:'PRESENT',recordedDays:1}],teacherRemarks:null,principalRemarks:null};
  same(await json('learner',own,true),expected,'Exact V104 own release must match.');
  same(await json('guardian',guardian,true),expected,'Exact V104 linked release must match.');
  const cards=await json('guardian',cedar+'/my-report-cards/children/'+learner,true);
  assert.ok(Array.isArray(cards)&&cards.length===1,'Only the exact V104 linked release may be discoverable.');
  const cursor=exactId(cards[0].cursor,'A first released card cursor is required.');
  same(cards,[{cursor,yearId:year,termId:term,termLabel,templateLabel,version:1}],'Exact V104 linked release list must match.');
  const ownCards=await json('learner',cedar+'/my-report-cards',true);
  same(ownCards,cards,'Own current list must bind the same exact report as the verified guardian.');
  const selected={cursor,version:1};
  same(await json('learner',exactOwn,true,selected),expected,'Exact own release selected from the current list must match.');
  for(const [actor,input] of [['wrong',selected],['learner',{cursor,version:2}],
      ['learner',{cursor:absentCard,version:1}]]) {
    const rejected=await get(actor,exactOwn,false,input);
    assert.ok(rejected.status===404&&noStore(rejected.cache)&&!startsPdf(rejected.bytes),
      'Unrelated or changed own selection must not deliver a report.');
  }

  async function exactPdf(actor,path,version,allowed=true) {
    const reply=await get(actor,path+'/pdf?version='+version,true);
    if(!allowed||version!==1) {
      assert.ok(reply.status===404&&reply.type!=='application/pdf'&&!startsPdf(reply.bytes),
        version===1?'An unrelated actor or child path must not download a report.':'An unpublished version must not be downloadable.');
      return;
    }
    assert.ok(reply.status===200&&reply.type==='application/pdf'&&noStore(reply.cache)&&reply.nosniff==='nosniff'&&
      reply.disposition==='attachment; filename="Eduverse-Report-Card.pdf"',
      'The private exact report attachment headers are required.');
    return fingerprint(reply.bytes,name);
  }
  const ownPdf=await exactPdf('learner',own,1);
  const linkedPdf=await exactPdf('guardian',guardian,1);
  assert.ok(typeof ownPdf==='string'&&ownPdf===linkedPdf,'Own and linked PDF page content must match.');
  await exactPdf('learner',own,2);
  await exactPdf('guardian',guardian,2);
  await exactPdf('wrong',own,1,false);
  await exactPdf('guardian',own+'/children/'+unlinkedChild,1,false);
}

if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)) {
  test('same admitted learner and verified guardian read only the exact first V104 JSON and PDF', {timeout:65_000}, async()=>{
    const workspace=process.env.EDUVERSE_SMOKE_V104_PDF_WORKSPACE;
    assert.ok(process.env.EDUVERSE_SMOKE_V104_PDF_OPT_IN==='1'&&process.getuid()!==0&&
      !process.env.NODE_OPTIONS&&!process.env.NODE_DEBUG&&!process.env.NODE_DEBUG_NATIVE&&!process.env.NODE_V8_COVERAGE&&
      /^\/tmp\/edu-auth-check\.[A-Za-z0-9]{6}$/.test(workspace??''),'Explicit disposable V104 PDF opt-in is required.');
    const dir=await lstat(workspace);
    assert.ok(dir.isDirectory()&&dir.uid===process.getuid()&&(dir.mode&0o777)===0o700&&await realpath(workspace)===workspace,
      'The current private V101–V104 fixture workspace is required.');
    await requireFrozenFonts(workspace);
    const prior=await loadPrivateSigners(workspace,'lifecycle-signers.json',['registrar','guardian','student']);
    const fresh=await loadPrivateSigners(workspace,'lifecycle-learner.json',['learner']);
    const actors={registrar:prior.registrar,guardian:prior.guardian,wrong:prior.student,learner:fresh.learner};
    const current=Math.floor(Date.now()/1000);
    const actorClaims=Object.fromEntries(Object.entries(actors).map(([actor,token])=>[actor,claims(token,current)]));
    assert.ok(new Set(Object.values(actorClaims).map(value=>value.sub)).size===4&&
      new Set(Object.values(actorClaims).map(value=>value.email)).size===4&&
      /^synthetic-v103-learner-[a-f0-9]{12}@example\.test$/.test(actorClaims.learner.email),
      'Four original distinct disposable V101–V104 signers are required.');
    await proveV104FirstPdf((actor,path,binary,selection)=>directGet(actors[actor],path,binary,selection));
  });
}
