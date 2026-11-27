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
const slots = {cedarAuthor:"registrar",willowAuthor:"reviewer",legacy:"publisher",operator:"guardian"};
const uuid = /^[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12}$/;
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
    const env = process.env.EDUVERSE_SMOKE_ACADEMIC_PROGRAMS_DRAFT_FIXTURE;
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
    throw new Error('Refused invalid disposable Academic Programs signer input.');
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

const programs=items=>({kind:'PROGRAMS',heading:'Program summaries',items});
const program=(title,summary='A neutral overview')=>({title,summary});
const simple=title=>({title,blocks:[programs([program('Program overview')])]});
const first={
  title:'Private Cedar composition',
  blocks:[
    {kind:'LEARNING_APPROACH',heading:'Shared learning',body:'Explore a broad curriculum.'},
    programs([program('Café studies'),program('B.Tech Computer Science')]),
    {kind:'OVERVIEW',heading:'Learning pathways',body:'Independent project exploration.'},
  ],
};
const submitted={...first,title:'  '+first.title+'  ',blocks:[first.blocks[0],
  programs([program('  Cafe\u0301 studies  '),program('B.Tech Computer Science')]),first.blocks[2]]};
const willowFirst=simple('Private Willow composition');
const editA=simple('Private Cedar studio edition');
const editB=simple('Private Cedar seminar edition');
const textNotPublic=[first.title,willowFirst.title,editA.title,editB.title,'Café studies','B.Tech Computer Science'];
const empty={revision:0,draft:null};

test('signed Academic Programs drafts are exact, revision-isolated and private', {timeout:60000}, async () => {
  for(const flag of ['NODE_OPTIONS','NODE_DEBUG','NODE_DEBUG_NATIVE','NODE_V8_COVERAGE'])
    assert.ok(!process.env[flag],'do not instrument signed fixture transport');
  const {tokens,subjects}=await loadTokens();
  const path=id=>school(id)+'/website/pages/academic-programs/draft';
  const toggle=id=>school(id)+'/modules/website';
  async function call(actor,route,statuses,stage,{method='GET',body,privatePath=false}={}) {
    assert.ok(actor===null||Object.hasOwn(tokens,actor),'exact synthetic actor required');
    const {status,cache,text}=await direct(route,method,actor===null?null:tokens[actor],
      body===undefined?null:JSON.stringify(body));
    assert.ok(statuses.includes(status),stage+': unexpected HTTP '+status);
    assert.ok(!Object.values(tokens).some(t=>text.includes(t)),stage+': no signer echo');
    if(privatePath&&status===200) {
      assert.ok(cache?.split(',').some(v=>v.trim().toLowerCase()==='no-store'),stage+': no-store');
      assert.ok(![...subjects,cedar,willow].some(value=>text.includes(value)),stage+': no identity disclosure');
    }
    if(status!==200||!privatePath) {
      assert.ok(!textNotPublic.some(value=>text.includes(value)),stage+': no private text');
    }
    if(status!==200)return {status};
    try{return {status,body:JSON.parse(text)};}catch{throw new Error(stage+': malformed fixture response');}
  }
  const response=async(actor,route,status,stage,opts)=> (await call(actor,route,[status],stage,opts)).body;
  const read=(actor,id,status,stage)=>response(actor,path(id),status,stage,{privatePath:true});
  const save=(actor,id,status,stage,document,expectedRevision)=>
    response(actor,path(id),status,stage,{...put({expectedRevision,...document}),privatePath:true});

  async function publicProof() {
    const fingerprints=[];
    for(const [slug,label] of [['cedar-school','Cedar'],['willow-school','Willow']]) {
      const base='/api/v1/public/schools/'+slug;
      const brand=await response(null,base,200,'public branding '+label);
      assert.ok(brand?.slug===slug&&brand?.displayName===label+' School','nonempty exact public branding '+label);
      const homepage=await response(null,base+'/homepage',200,'existing published homepage '+label);
      same(homepage,{slug,blocks:[{kind:'ABOUT',heading:'Existing '+label+' homepage',body:'Independent public introduction.'}]},
        'nonempty exact published homepage '+label);
      const list=await response(null,base+'/admission-forms',200,'existing public admissions list '+label);
      assert.ok(Array.isArray(list)&&list.length===1&&list[0]?.formKey==='qa-programs-intake',
        'nonempty exact public admissions list '+label);
      const detail=await response(null,base+'/admission-forms/qa-programs-intake',200,'existing public admissions detail '+label);
      same(detail,{formKey:'qa-programs-intake',title:'Existing '+label+' intake',
        guidance:'Independent public admission form.',questions:[
          {key:'program',label:'Program',required:true,options:['One','Two']},
        ]},'nonempty exact public admissions detail '+label);
      fingerprints.push(...[brand,homepage,list,detail].map(protect));
    }
    return fingerprints;
  }

  await read(null,cedar,401,'anonymous private exact route denied');
  for(const [author,id] of [['cedarAuthor',cedar],['willowAuthor',willow]]) {
    await read(author,id,403,'default-off website denies existing exact author');
    const modules=await response('operator',school(id)+'/modules',200,'existing module-off projection');
    same(Array.isArray(modules)?modules.find(m=>m?.key==='website'):null,{key:'website',enabled:false,revision:0},
      'website is initially default-off in each distinct tenancy');
    await response(author,toggle(id),403,'draft authority cannot enable website',put({enabled:true,expectedRevision:0}));
    same(await response('operator',toggle(id),200,'genuine separate signed website operator',
      put({enabled:true,expectedRevision:0})),{key:'website',enabled:true,revision:1});
  }
  const before=await publicProof();
  for(const [actor,id] of [['legacy',cedar],['operator',cedar],['willowAuthor',cedar],['cedarAuthor',willow]]) {
    await read(actor,id,403,'exact draft authority and school membership remain necessary');
    await save(actor,id,403,'denied write does not create revision',simple('Denied draft title'),0);
  }
  same(await read('cedarAuthor',cedar,200,'Cedar initial exact workspace'),empty);
  same(await read('willowAuthor',willow,200,'Willow initial exact workspace'),empty);
  same(await save('cedarAuthor',cedar,200,'Cedar saves typed neutral document',submitted,0),{revision:1});
  same(await read('cedarAuthor',cedar,200,'Cedar reads trimmed NFC ordered composition'),{revision:1,draft:first});
  same(await read('willowAuthor',willow,200,'Cedar save leaves Willow revision zero'),empty);
  same(await save('willowAuthor',willow,200,'Willow independently saves same numeric revision',willowFirst,0),{revision:1});
  same(await read('willowAuthor',willow,200,'Willow reads its own DISTINCT revision one'),{revision:1,draft:willowFirst});

  await save('cedarAuthor',cedar,400,'degree-looking path rejected instead of saved',simple('B.Tech/path'),1);
  const race=await Promise.all([editA,editB].map(document=>
    call('cedarAuthor',path(cedar),[200,409],'signed concurrent exact Cedar revision edit',
      {...put({expectedRevision:1,...document}),privatePath:true})));
  assert.ok(race.filter(result=>result.status===200).length===1,'exactly one signed race winner');
  const winner=race.findIndex(result=>result.status===200);
  same(race[winner].body,{revision:2},'winner returns only revision');
  same(await read('cedarAuthor',cedar,200,'Cedar current revision reflects exact winner'),
    {revision:2,draft:[editA,editB][winner]});
  same(await read('willowAuthor',willow,200,'Willow revision one remains independent'),{revision:1,draft:willowFirst});

  same(await publicProof(),before,'all existing nonempty anonymous homepage, admission and branding payloads unchanged');
  for(const slug of ['cedar-school','willow-school']) {
    const missing='/api/v1/public/schools/'+slug+'/academic-programs';
    await response(null,missing,401,'no anonymous Academic Programs API surface');
    // Unregistered publication routes are not public allowlist entries.
    // The authenticated fallback must remain denied, not serve a document.
    await response('cedarAuthor',missing,403,'no authenticated fallback publication surface');
  }
});
