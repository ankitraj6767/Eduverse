import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {createHash} from 'node:crypto';
import {lstat, open, realpath} from 'node:fs/promises';
import {Agent, request} from 'node:http';
import {connect} from 'node:net';
import {dirname, resolve} from 'node:path';
import {test} from 'node:test';
import {isDeepStrictEqual} from 'node:util';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const school = id => '/api/v1/schools/' + id;
const slots = {review:'registrar',promote:'reviewer',partial:'publisher',family:'guardian',learner:'student'};
const uuid = /^[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12}$/;
const V = (section,n) => 'ad860000-0000-4000-800'+section+'-'+String(n).padStart(12,'0');
const main=V(1,1), directLearner=V(1,2), foreignLearner=V(1,3);
const source=V(2,1), successor=V(2,2), foreignYear=V(2,3);
const sourceClass=V(3,1), nextClass=V(3,2), foreignClass=V(3,3), sibling=V(3,4);
const invoice=V(8,1), historical='2024-02-05', zone='Asia/Kolkata';
const protect = value => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const put = body => ({method:'PUT',body});
const same = (actual, expected, stage = 'exact synthetic response projection') =>
  assert.ok(isDeepStrictEqual(actual,expected),stage);

class Direct extends Agent {
  createConnection() {
    return connect({host:'127.0.0.1',port:8080,family:4,autoSelectFamily:false});
  }
}

async function loadTokens() {
  try {
    if (!process.getuid || process.getuid() === 0) throw new Error();
    const env = process.env.EDUVERSE_SMOKE_PLACEMENT_TRANSITION_FIXTURE;
    if (!env || resolve(env) !== env || await realpath(env) !== env) throw new Error();
    const parent = dirname(env), dir = await lstat(parent);
    if (!dir.isDirectory() || dir.uid !== process.getuid() || (dir.mode & 0o777) !== 0o700 ||
        await realpath(parent) !== parent) throw new Error();
    const file = await open(env, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const s = await file.stat();
      if (!s.isFile() || s.uid !== process.getuid() || (s.mode & 0o777) !== 0o600 ||
          s.size < 100 || s.size > 80000) throw new Error();
      const bytes = Buffer.alloc(s.size + 1), {bytesRead} = await file.read(bytes, 0, bytes.length, 0);
      if (bytesRead !== s.size) throw new Error();
      const {tokens} = JSON.parse(bytes.subarray(0,bytesRead).toString('ascii'));
      const scoped = {}, subjects = new Set();
      const now = Math.floor(Date.now()/1000);
      for (const [label,slot] of Object.entries(slots)) {
        const jwt = tokens[slot];
        if (typeof jwt !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(jwt)) throw new Error();
        const c = JSON.parse(Buffer.from(jwt.split('.')[1], 'base64url'));
        if (typeof c.sub !== 'string' || c.sub.length !== 36 || !uuid.test(c.sub) || subjects.has(c.sub) ||
            c.iss !== 'http://localhost:8081/realms/eduverse' ||
            !(c.aud === 'eduverse-api' || Array.isArray(c.aud) && c.aud.includes('eduverse-api')) ||
            typeof c.email !== 'string' || !c.email.endsWith('@example.test') || c.email_verified !== true ||
            !Number.isSafeInteger(c.iat) || !Number.isSafeInteger(c.exp) ||
            c.iat < now-300 || c.iat > now+5 || c.exp < now+30 ||
            c.exp <= c.iat || c.exp-c.iat > 300) throw new Error();
        subjects.add(c.sub);
        scoped[label] = jwt;
      }
      return {tokens:scoped,subjects};
    } finally { await file.close(); }
  } catch {
    throw new Error('Refused invalid disposable placement transition signer input.');
  }
}

function direct(path, method, bearer, payload) {
  if (!path.startsWith('/api/v1/') || path.includes('\\') || !['GET','PUT'].includes(method)) {
    throw new Error('Refused unexpected fixture request.');
  }
  const agent = new Direct({keepAlive:false});
  return new Promise((accept,reject) => {
    const fail = () => reject(new Error('Disposable loopback request failed.'));
    const req = request({hostname:'127.0.0.1',port:8080,method,path,agent,maxHeaderSize:8192,
      signal:AbortSignal.timeout(8000),headers:{Accept:'application/json','Cache-Control':'no-store',
        ...(bearer ? {Authorization:'Bearer '+bearer} : {}),
        ...(payload == null ? {} : {'Content-Type':'application/json','Content-Length':Buffer.byteLength(payload)})}}, res => {
      const chunks=[];
      let size=0;
      res.on('error',fail);
      res.on('aborted',fail);
      res.on('data', chunk => {
        size += chunk.length;
        if (size > 65536) { fail(); res.destroy(); }
        else chunks.push(chunk);
      });
      res.on('end', () => {
        if (!res.complete) return fail();
        accept({status:res.statusCode,cache:res.headers['cache-control'],text:Buffer.concat(chunks).toString('utf8')});
      });
    });
    req.on('error',fail);
    req.end(payload);
  }).finally(() => agent.destroy());
}

test('signed exact transition facts follow a real promotion and preserve historical family reads', {timeout:75000}, async () => {
  for (const flag of ['NODE_OPTIONS','NODE_DEBUG','NODE_DEBUG_NATIVE','NODE_V8_COVERAGE']) {
    assert.ok(!process.env[flag],'do not instrument signed fixture transport');
  }
  const {tokens,subjects}=await loadTokens();
  const A=school(cedar), B=school(willow);
  const ctx=(base,y,c,s)=>base+'/academic-years/'+y+'/classes/'+c+'/students/'+s+'/placement-transition-context';
  const root=ctx(A,source,sourceClass,main);
  const validDate = /^\d{4}-\d{2}-\d{2}$/;
  const localDateParts=new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts();
  const today=['year','month','day'].map(part=>localDateParts.find(item=>item.type===part)?.value).join('-');
  assert.ok(validDate.test(today),'exact fixture school-local day');
  const minimal=['hasExactOutgoingPromotion','hasLaterDatedPlacementYear','otherPlacementYearIncludesSchoolToday',
    'schoolToday','sourceYearContainsSchoolToday','timezone'].sort();
  const sensitive=/hasExactOutgoingPromotion|sourceYearContainsSchoolToday|otherPlacementYearIncludesSchoolToday|hasLaterDatedPlacementYear|schoolToday|Synthetic Private Learner|QA-OLD-INVOICE/;
  async function req(actor,path,status,step,{method='GET',body}={}) {
    const response=await direct(path,method,actor===null?null:tokens[actor],body ? JSON.stringify(body) : null);
    assert.ok(response.status===status,step+': unexpected HTTP '+response.status);
    assert.ok(!Object.values(tokens).some(t=>response.text.includes(t)),step+': never echo a signer');
    if (path.endsWith('/placement-transition-context')) {
      assert.ok(![...subjects].some(s=>response.text.includes(s)),step+': no identity disclosure');
      if(status===200) assert.ok(response.cache?.split(',').some(v=>v.trim().toLowerCase()==='no-store'),step+': no-store');
      else assert.ok(!sensitive.test(response.text),step+': no protected fact on denial');
    }
    if(status>=300)return null;
    try{return JSON.parse(response.text);}catch{throw new Error(step+': malformed fixture response');}
  }
  async function facts(path,sourceToday,promoted,otherToday,later,step) {
    const v=await req('review',path,200,step);
    assert.ok(v && isDeepStrictEqual(Object.keys(v).sort(),minimal),step+': exact closed response shape');
    same(v,{
      schoolToday:today,timezone:zone,sourceYearContainsSchoolToday:sourceToday,hasExactOutgoingPromotion:promoted,
      otherPlacementYearIncludesSchoolToday:otherToday,hasLaterDatedPlacementYear:later,
    }, step+': exact configured booleans');
  }
  async function historicalReads() {
    const date='?from='+historical+'&to='+historical;
    const own=await req('learner',A+'/my-attendance'+date,200,'existing exact learner historical attendance');
    const linked=await req('family',A+'/my-attendance/children/'+main+date,200,'existing exact guardian historical attendance');
    const fee=await req('family',A+'/my-fee-invoices/'+invoice,200,'existing exact guardian issued invoice');
    assert.ok(Array.isArray(own)&&own.length===1&&own[0]?.status==='PRESENT','nonempty exact synthetic attendance control');
    same(linked,own,'guardian and student both read the same historical evidence');
    assert.ok(fee?.invoice?.totalMinor===25000,'nonempty exact synthetic issued invoice control');
    // Only hashes retained; private historical payloads cannot enter diagnostics.
    return [protect(own),protect(linked),protect(fee)];
  }

  const moduleRows=await req('review',A+'/modules',200,'module default-off catalogue');
  assert.ok(Array.isArray(moduleRows),'module catalogue shape');
  same(moduleRows.find(row=>row?.key==='placement_lifecycle'),{key:'placement_lifecycle',enabled:false,revision:0});
  await req(null,root,401,'anonymous cannot look up placement');
  await req('review',root,403,'preview disabled by default even when roles are configured');
  same(await req('review',A+'/modules/placement_lifecycle',200,'true operator explicit opt-in',put({enabled:true,expectedRevision:0})),
    {key:'placement_lifecycle',enabled:true,revision:1});
  for (const actor of ['promote','partial','family','learner']) {
    await req(actor,root,403,'independent permissions, not role labels or own/linked access');
    await req(actor,ctx(A,source,sibling,main),403,'denied cannot distinguish placement existence');
  }
  await req('review',ctx(A,source,sibling,main),404,'authorized wrong school-local class');
  await req('review',ctx(A,successor,sourceClass,main),404,'authorized wrong year and class tuple');
  await req('review',ctx(B,foreignYear,foreignClass,foreignLearner),403,'Willow permission and opt-in are independent');
  await facts(root,false,false,false,false,'closed source before actual promotion');
  await facts(ctx(A,source,sibling,directLearner),false,false,true,true,'direct current successor alone is not promotion');
  const before=await historicalReads();

  const promotePath=A+'/academic-years/'+source+'/students/'+main+'/promotion';
  const target={targetYearId:successor,targetClassId:nextClass};
  const moved=await req('promote',promotePath,200,'existing authorized promotion',put(target));
  assert.ok(moved?.studentId===main&&moved?.sourceYearId===source&&moved?.targetYearId===successor&&
    moved?.targetClassId===nextClass&&typeof moved?.promotedAt==='string'&&Number.isFinite(Date.parse(moved.promotedAt)),
    'exact existing promotion created matching recorded evidence');
  same(await req('promote',promotePath,200,'idempotent existing promotion replay',put(target)),moved,'exact replay no second promotion');
  await facts(root,false,true,true,true,'historical source retains actual outgoing evidence');
  await facts(ctx(A,successor,nextClass,main),true,false,false,false,'successor is exact observation with no invented future');
  await facts(ctx(A,source,sibling,directLearner),false,false,true,true,'direct sibling still differs from actual promotion');
  await req('family',root,403,'linked historical access has no staff transition exposure');
  same(await historicalReads(),before,'existing own/linked attendance and issued invoice are unchanged after actual promotion and context reads');
});
