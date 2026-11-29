import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {lstat, open, realpath} from 'node:fs/promises';
import {dirname, resolve} from 'node:path';
import {Agent, request} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';
import {isDeepStrictEqual} from 'node:util';

const ipv4 = '127.0.0.1';
const apiPort = 8080;
const maxReply = 64 * 1024;
const cedarId='ab100000-0000-4000-8000-000000000001', willowId='ab100000-0000-4000-8000-000000000002';
const cedar='/schools/'+cedarId, willow='/schools/'+willowId;
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const slots={admin:'registrar',supervisor:'reviewer',other:'publisher'};
const permission='transport.routes.assigned';
const roleLabel='Synthetic Transport Supervisor';
const assigned='ae110000-0000-4000-8000-000000000001', unrelated='ae110000-0000-4000-8000-000000000002';
const foreign='ae110000-0000-4000-8000-000000000003', assignedStop='ae110000-0000-4000-8001-000000000001';
const student='ae110000-0000-4000-8002-000000000001', exam='ae110000-0000-4000-8005-000000000001';
const invoice='ae110000-0000-4000-8007-000000000001';
const cedarCampus={id:'ae110000-0000-4000-8011-000000000001',code:'QA_C_CEDAR',label:'Synthetic Cedar campus'};
const willowCampus={id:'ae110000-0000-4000-8011-000000000002',code:'QA_C_WILLOW',label:'Synthetic Willow campus'};

// An explicit non-global agent never inherits Node's ambient proxy dispatcher.
// Even socket creation fixes the numeric peer, rather than accepting client options.
class DirectLoopbackAgent extends Agent {
  #port;
  constructor(port) {
    super({keepAlive:false});
    this.#port=port;
  }
  createConnection() {
    return connect({host:ipv4,port:this.#port,family:4,autoSelectFamily:false});
  }
}

async function directHttp(port, method, path, headers, payload, timeout=8_000) {
  if (!Number.isInteger(port) || port<1 || port>65_535 || !/^\/(?!\/)/.test(path))
    throw new Error('Invalid direct loopback request.');
  const agent = new DirectLoopbackAgent(port);
  try {
    return await new Promise((resolve,reject) => {
      const fail=()=>reject(new Error('Direct loopback operation failed.'));
      const req=request({protocol:'http:',hostname:ipv4,port,method,path,headers,agent,
        setHost:true,maxHeaderSize:8192,signal:AbortSignal.timeout(timeout)}, res=>{
        let length=0;
        const chunks=[];
        res.on('error',fail);
        res.on('aborted',fail);
        res.on('data',chunk=>{
          length+=chunk.length;
          if (length>maxReply) {
            fail();
            res.destroy();
            return;
          }
          chunks.push(chunk);
        });
        res.on('end',()=>{
          if (!res.complete) { fail(); return; }
          resolve({status:res.statusCode,cache:res.headers['cache-control'],
            text:Buffer.concat(chunks,length).toString('utf8')});
        });
      });
      req.on('error',fail);
      // No redirect support, even on a 3xx response with a Location header.
      req.end(payload);
    });
  } finally { agent.destroy(); }
}

async function loadPrivateSigners(filename, requested) {
  const limit=65_536;
  try {
    const full=resolve(filename);
    const owner=process.getuid();
    const directory=dirname(full);
    const dir=await lstat(directory);
    if (!dir.isDirectory() || dir.uid!==owner || (dir.mode & 0o077) || await realpath(directory)!==directory)
      throw new Error();
    const file=await open(full,constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const info=await file.stat();
      if (!info.isFile() || info.uid!==owner || (info.mode & 0o077) || info.size<1 || info.size>=limit)
        throw new Error();
      const bytes=Buffer.alloc(limit);
      const {bytesRead}=await file.read(bytes,0,bytes.length,0);
      if (bytesRead!==info.size || (await file.stat()).size!==info.size) throw new Error();
      const parsed=JSON.parse(bytes.subarray(0,bytesRead).toString('utf8'));
      if (!parsed?.tokens || typeof parsed.tokens!=='object' || Array.isArray(parsed.tokens)) throw new Error();
      return Object.fromEntries(requested.map(slot=>[slot,parsed.tokens[slot]]));
    } finally { await file.close(); }
  } catch { throw new Error('A private disposable signed fixture is required.'); }
}

function syntheticClaims(token, now) {
  try {
    if (typeof token!=='string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(token)) throw new Error();
    const claim=JSON.parse(Buffer.from(token.split('.')[1],'base64url').toString('utf8'));
    const allowedIssuer=['http://127.0.0.1:8081/realms/eduverse','http://localhost:8081/realms/eduverse'];
    const audience=Array.isArray(claim?.aud)?claim.aud:[claim?.aud];
    if (typeof claim?.sub!=='string' || !uuid.test(claim.sub) || !allowedIssuer.includes(claim.iss) ||
        !audience.includes('eduverse-api') || !Number.isSafeInteger(claim.iat) || !Number.isSafeInteger(claim.exp) ||
        claim.exp<=now+5 || claim.iat>now+5 || claim.exp<=claim.iat || claim.exp-claim.iat>300 ||
        claim.email_verified!==true || typeof claim.email!=='string' || !claim.email.endsWith('@example.test'))
      throw new Error();
    return claim;
  } catch { throw new Error('Fresh, verified disposable eduverse-api signer required.'); }
}

test('a signed custom transport role authorizes only the exact route, not campus catalogue access', {timeout:75_000}, async () => {
  if (process.env.NODE_DEBUG || process.env.NODE_DEBUG_NATIVE || process.env.NODE_V8_COVERAGE || process.env.NODE_OPTIONS)
    throw new Error('Disable Node debug logging, coverage and injected options before the signed fixture.');
  const file=process.env.EDUVERSE_SMOKE_CUSTOM_TRANSPORT_SUPERVISOR_FIXTURE;
  if (!file) throw new Error('The private disposable signer fixture is required.');
  const keys=await loadPrivateSigners(file,Object.values(slots));
  const tokenByActor=Object.fromEntries(Object.entries(slots).map(([actor,slot])=>[actor,keys[slot]]));
  const now=Math.floor(Date.now()/1000);
  const claims=Object.fromEntries(Object.entries(tokenByActor).map(([actor,token])=>[actor,syntheticClaims(token,now)]));
  assert.equal(new Set(Object.values(claims).map(claim=>claim.sub)).size,3,'three distinct genuine signers required');
  const same=(actual,expected,message)=>assert.ok(isDeepStrictEqual(actual,expected),message);
  // No paths with IDs, bodies, raw replies, signatures, invite material, or subjects are attached to failures.
  async function req(actor, method, path, status, body, {noStore=false, step='exact scope'} = {}) {
    if (!path.startsWith('/')||path.startsWith('//')) throw new Error('Invalid internal acceptance path.');
    const headers={};
    if (actor) headers.Authorization='Bearer '+tokenByActor[actor];
    let payload;
    if (body!==undefined) {
      payload=Buffer.from(JSON.stringify(body),'utf8');
      assert.ok(payload.length<=8192,'bounded synthetic request required');
      headers['Content-Type']='application/json';
      headers['Content-Length']=payload.length;
    }
    let response;
    try{ response=await directHttp(apiPort,method,'/api/v1'+path,headers,payload); }
    catch { throw new Error(step+': local request failed'); }
    assert.equal(response.status,status,step);
    if(noStore) assert.ok(typeof response.cache==='string'&&response.cache.split(',')
      .some(d=>d.trim().toLowerCase()==='no-store'),step+': private receipt requires no-store');
    if(status===204||status>=400) return null;
    try{return JSON.parse(response.text);}catch{throw new Error(step+': invalid JSON receipt');}
  }
  const get=(actor,path,status=200,options)=>req(actor,'GET',path,status,undefined,options);
  const post=(actor,path,body,status=200,options)=>req(actor,'POST',path,status,body,options);
  const put=(actor,path,body,status=200,options)=>req(actor,'PUT',path,status,body,options);
  const cap=school=>school+'/transport/route-capabilities';
  const routes=school=>school+'/transport/routes';
  const detail=(school,id)=>routes(school)+'/'+id;
  const strict=path=>path+'?assignedOnly=true';
  const campuses=school=>school+'/campuses';
  const campus=(school,id)=>campuses(school)+'/'+id;
  const ownCampus=(school,id)=>school+'/my-campus-access/'+id;
  const roleRoot=cedar+'/roles';
  const grants=detail(cedar,assigned)+'/supervisors';
  const subject=claims.supervisor.sub;
  const studentPath=cedar+'/students/'+student;
  const feePath=cedar+'/fee-invoices/'+invoice;
  const markPath=cedar+'/exam-sessions/'+exam+'/students/'+student+'/mark';
  const routeBody={id:assigned,code:'QA-C-ASSIGNED',label:'Synthetic assigned route',state:'PUBLISHED',revision:2};
  const capBody={canRead:true,canManage:false,timezone:'Asia/Kolkata'};
  const detailBody={route:routeBody,stops:[
    {id:assignedStop,position:1,label:'Synthetic assigned stop',pickup:'07:20',dropOff:'15:30'},
  ]};
  const privateGet=(actor,path,status=200,step)=>get(actor,path,status,{noStore:status===200,step});
  const grantsRead=()=>privateGet('admin',grants,200,'authorization grant administration');
  const effective=async(expected)=>{
    const memberships=await get('supervisor','/me/schools',200,{step:'exact active school memberships'});
    assert.equal(memberships.length,2);
    same(memberships.find(row=>row.id===cedarId)?.permissions,expected,'Cedar effective role is not broadened');
    same(memberships.find(row=>row.id===willowId)?.permissions,[],'no Willow permissions appear');
  };

  // Real same-ID positive controls precede denied reads. Unrelated and foreign
  // routes are both published; these are not merely missing-record probes.
  same(await privateGet('admin',detail(cedar,assigned),200,'legitimate assigned route'),detailBody,'assigned control');
  const nearby=await privateGet('admin',detail(cedar,unrelated),200,'legitimate Cedar peer route');
  assert.ok(nearby.route.id===unrelated&&nearby.route.state==='PUBLISHED'&&nearby.stops.length===1,'published Cedar peer control');
  const willowControl=await privateGet('other',detail(willow,foreign),200,'legitimate Willow route');
  assert.ok(willowControl.route.id===foreign&&willowControl.route.state==='PUBLISHED'&&willowControl.stops.length===1,'published Willow control');
  const cedarCampusDetail={...cedarCampus,state:'ACTIVE',revision:0};
  const willowCampusDetail={...willowCampus,state:'ACTIVE',revision:0};
  same(await privateGet('admin',campus(cedar,cedarCampus.id),200,'real Cedar campus control'),
    cedarCampusDetail,'known Cedar active catalogue row');
  same(await privateGet('other',campus(willow,willowCampus.id),200,'real Willow campus control'),
    willowCampusDetail,'known Willow active catalogue row');
  same(await privateGet('admin',ownCampus(cedar,cedarCampus.id),200,'real Cedar exact grant control'),
    cedarCampus,'current exact campus grant returns only safe fields');
  const identity=await get('admin',studentPath,200,{step:'authorized exact private student'});
  assert.ok(identity.id===student&&identity.studentNumber==='QA-C-INERT','exact learner control present');
  const fee=await get('admin',feePath,200,{step:'authorized exact issued invoice'});
  assert.ok(fee.invoice.id===invoice&&fee.invoice.studentId===student&&fee.invoice.state==='ISSUED'&&fee.totalMinor===24123&&fee.lines.length===1,
    'exact issued finance control present');
  const grade=await get('admin',markPath,200,{step:'authorized exact grade'});
  assert.ok(grade.version===1&&grade.revision===1&&grade.status==='SCORED'&&grade.points===73.5,'exact exam mark control present');

  await effective([]);
  await get(null,strict(detail(cedar,assigned)),401,{step:'anonymous strict detail'});
  await privateGet('supervisor',strict(cap(cedar)),403,'no capability before custom role');
  await privateGet('supervisor',strict(routes(cedar)),403,'no catalogue before custom role');
  await privateGet('supervisor',strict(detail(cedar,assigned)),403,'no assigned detail before custom role');
  const catalog=await get('admin',cedar+'/role-capabilities',200,{step:'delegable capabilities'});
  assert.ok(catalog.some(row=>row.key===permission),'manager must genuinely hold the delegable assigned permission');
  // Adequate ordinary read and assigned permission coexist, but without an
  // exact personal grant this actor cannot use the strict branch to fall back.
  await privateGet('admin',strict(cap(cedar)),403,'dual authority is not a strict route capability');
  same(await privateGet('admin',strict(routes(cedar))),[],'strict list must not fall back to broad read');
  await privateGet('admin',strict(detail(cedar,assigned)),404,'strict detail must not fall back to broad read');
  const priorRoles=await get('admin',roleRoot,200,{step:'no preseeded custom role'});
  assert.ok(!priorRoles.some(role=>role.label===roleLabel),'role must be API created');
  const created=await post('admin',roleRoot,{label:roleLabel,permissions:[permission]},201,{step:'create reviewed custom role'});
  assert.ok(uuid.test(created.id)&&created.label===roleLabel&&created.revision===0,'fresh persisted role');
  same(created.permissions,[permission],'only assigned-route permission is delegated');
  const role=roleRoot+'/'+created.id;
  const members=role+'/members';
  await put('admin',members,{subject},204,{step:'assign exact custom role to active member'});
  await put('admin',members,{subject},204,{step:'idempotent same role assignment'});
  await effective([permission]);
  await privateGet('supervisor',strict(cap(cedar)),403,'role alone is not a route capability');
  same(await privateGet('supervisor',strict(routes(cedar))),[],'role alone yields no routes');
  await privateGet('supervisor',strict(detail(cedar,assigned)),404,'role alone exposes no exact record');
  same(await grantsRead(),[],'route grant was not seeded');

  const granted=await post('admin',grants,{subject},201,{noStore:true,step:'assign one exact published route'});
  assert.ok(uuid.test(granted.id)&&granted.active===true&&granted.subject===subject,'one reviewed exact route grant');
  same(await privateGet('supervisor',strict(cap(cedar))),capBody,'strict capability has no manage');
  same(await privateGet('supervisor',strict(routes(cedar))),[routeBody],'strict view contains only assigned published route');
  same(await privateGet('supervisor',strict(detail(cedar,assigned))),detailBody,'strict view has only route and exact stop metadata');
  await privateGet('supervisor',strict(detail(cedar,unrelated)),404,'actual same-school route is unrelated');
  await privateGet('supervisor',strict(detail(cedar,foreign)),404,'actual foreign route ID cannot be swapped into Cedar');
  await privateGet('supervisor',strict(detail(willow,foreign)),403,'active other-school membership has no assigned permission');
  await privateGet('supervisor',grants,403,'route reader cannot enumerate grants');
  await put('supervisor',detail(cedar,assigned)+'/draft',{label:'Unauthorized edit',expectedRevision:2},403,
    {step:'route reader cannot manage routes'});
  await privateGet('supervisor',campuses(cedar),403,'granted route cannot list same-school campuses');
  await privateGet('supervisor',campus(cedar,cedarCampus.id),403,'granted route cannot see known Cedar campus');
  await privateGet('supervisor',campus(willow,willowCampus.id),403,'other active membership cannot see known Willow campus');
  await privateGet('supervisor',ownCampus(cedar,cedarCampus.id),403,'route delegation cannot authorize an assigned campus read');
  await get('supervisor',studentPath,403,{step:'same exact student remains private'});
  await get('supervisor',feePath,403,{step:'same exact invoice remains private'});
  await get('supervisor',markPath,403,{step:'same exact exam mark remains private'});

  await req('admin','DELETE',members,204,{subject},{step:'withdraw exact role independently'});
  await effective([]);
  assert.ok((await grantsRead()).some(g=>g.id===granted.id&&g.active===true),'durable route grant remains independent');
  await privateGet('supervisor',strict(cap(cedar)),403,'role removal disables capabilities');
  await privateGet('supervisor',strict(routes(cedar)),403,'role removal disables list');
  await privateGet('supervisor',strict(detail(cedar,assigned)),403,'role removal disables exact detail');
  await put('admin',members,{subject},204,{step:'repeat explicit authorization assignment'});
  same(await privateGet('supervisor',strict(detail(cedar,assigned))),detailBody,'current role plus retained grant restores exact read');
  const revoked=await put('admin',grants+'/'+granted.id+'/revoke',undefined,200,
    {noStore:true,step:'revoke the exact route grant'});
  assert.ok(revoked.id===granted.id&&revoked.active===false&&revoked.subject===subject,'only selected route grant revoked');
  await effective([permission]);
  await privateGet('supervisor',strict(cap(cedar)),403,'route revoke disables capability despite active custom role');
  same(await privateGet('supervisor',strict(routes(cedar))),[],'route revoke removes only granted route');
  await privateGet('supervisor',strict(detail(cedar,assigned)),404,'exact route no longer visible');
  same(await privateGet('admin',detail(cedar,assigned)),detailBody,'route content unchanged');
  same(await privateGet('admin',detail(cedar,unrelated)),nearby,'unrelated route unchanged');
  same(await privateGet('other',detail(willow,foreign)),willowControl,'Willow control unchanged');
  same(await privateGet('admin',campus(cedar,cedarCampus.id),200,'preserved Cedar campus control'),
    cedarCampusDetail,'Cedar catalogue row unchanged');
  same(await privateGet('other',campus(willow,willowCampus.id),200,'preserved Willow campus control'),
    willowCampusDetail,'Willow catalogue row unchanged');
  same(await privateGet('admin',ownCampus(cedar,cedarCampus.id),200,'preserved Cedar scoped grant control'),
    cedarCampus,'existing campus grant unchanged');
  same(await get('admin',studentPath),identity,'protected student unchanged');
  same(await get('admin',feePath),fee,'protected finance unchanged');
  same(await get('admin',markPath),grade,'protected exam mark unchanged');
});
