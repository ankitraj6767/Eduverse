import assert from 'node:assert/strict';
import { once } from 'node:events';
import { existsSync, readFileSync } from 'node:fs';
import { createServer, type ServerResponse } from 'node:http';
import { createRequire } from 'node:module';
import type { AddressInfo } from 'node:net';
import { dirname, resolve } from 'node:path';
import { test, type TestContext } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import type { AdmissionState } from '../app/workspace/[schoolId]/admissions/actions.ts';

const web = fileURLToPath(new URL('../',import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '608d0b6a-88bb-46fe-bf31-' + String(n).padStart(12,'0');
const school = id(1), caseId = id(2), pipelineId = id(3), listCursor = id(4);
const actor = 'synthetic-admission-review-only', occurredAt = '2026-12-08T08:00:00Z';
const native = '/api/v1/schools/'+school, path = native+'/admission-cases/'+caseId;
const move = path+'/moves', history = path+'/history?limit=25&after=4';
const pipeline = native+'/admission-pipelines/'+pipelineId;
const membership = '/api/v1/me/schools', answers = path+'/form-answers';
const workspace = '/workspace/'+school+'/admissions';
const grants = ['admissions.read','admissions.transition','admissions.decide'];
const draft = {id:caseId,pipelineId,reference:'LOOPBACK-CASE-01',applicantName:'Fictional applicant',
  stageKey:'draft',stageLabel:'Draft review',outcome:'OPEN',revision:4};
const approved = {...draft,stageKey:'approved',stageLabel:'Accepted',outcome:'ADMITTED',revision:5};
const payload = {targetStage:'approved',expectedRevision:4};
type Reducer = (previous:AdmissionState,fields:FormData)=>Promise<AdmissionState>;
const form = () => {
  const fields = new FormData();
  fields.set('targetStage','approved'); fields.set('revision','4');
  return fields;
};
const json = (res:ServerResponse,body:unknown) => {
  res.writeHead(200,{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'});
  res.end(JSON.stringify(body));
};

async function fixture(t:TestContext,breakReceipt:boolean) {
  const traffic: [string,string][] = [], revalidated:string[] = [], transportErrors:unknown[] = [];
  const moves:unknown[] = [];
  let row = draft;
  // The loopback HTTP fixture is a stateful response model, not Spring or a DB.
  const server = createServer(async(req,res) => {
    try {
      const method = req.method??'', url = req.url??'';
      traffic.push([method,url]);
      assert.equal(req.headers.authorization,'Bearer '+actor);
      assert.equal(req.headers.accept,'application/json');
      if (method==='GET' && url===membership) return json(res,[{id:school,slug:'synthetic-school',displayName:'Synthetic School',permissions:grants}]);
      if (method==='GET' && url===path) return json(res,row);
      if (method==='GET' && url===pipeline) return json(res,{id:pipelineId,label:'Synthetic pipeline',createdAt:occurredAt,
        stages:[{key:'draft',label:'Draft review',entryPoint:true,outcome:'OPEN'},{key:'approved',label:'Accepted',entryPoint:false,outcome:'ADMITTED'}],
        transitions:[{fromStage:'draft',toStage:'approved'}]});
      if (method==='GET' && url===history) return json(res,moves);
      if (method==='GET' && url===answers) { res.writeHead(404); return res.end(); }
      if (method==='POST' && url===move) {
        assert.equal(req.headers['content-type'],'application/json');
        let body = '';
        for await (const chunk of req) body += String(chunk);
        assert.deepEqual(JSON.parse(body),payload);
        assert.equal(row.revision,4,'this fixture accepts only one exact stage change');
        row = approved;
        moves.push({revision:5,previousStage:'draft',nextStage:'approved',occurredAt});
        if (!breakReceipt) return json(res,row);
        // Deliberately complete the HTTP reply with incomplete JSON *after*
        // the synthetic mutation. It must not become an acknowledgement.
        res.writeHead(200,{'Content-Type':'application/json','Cache-Control':'no-store'});
        return res.end('{"id":');
      }
      assert.fail('Unexpected fixture HTTP request: '+method+' '+url);
    } catch(error) {
      transportErrors.push(error);
      if (!res.headersSent) res.writeHead(500);
      res.end();
    }
  });
  t.after(() => { server.closeAllConnections(); return new Promise<void>((done)=>server.close(()=>done())); });
  server.listen(0,'127.0.0.1');
  await once(server,'listening');
  const origin = 'http://127.0.0.1:'+(server.address() as AddressInfo).port;
  const fetchBoundary:typeof fetch = async (url,request) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(request?.cache,'no-store');
    assert.equal(request?.redirect,'error');
    return fetch(url,request);
  };

  let current:AdmissionState = {kind:'idle'}, reducer:Reducer|undefined;
  const modules = new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown> {
    const prior = modules.get(file);
    if (prior) return prior;
    const {outputText,diagnostics} = ts.transpileModule(readFileSync(file,'utf8'),{
      fileName:file,reportDiagnostics:true,compilerOptions:{module:ts.ModuleKind.CommonJS,
        jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>} = {exports:{}};
    modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string):unknown => {
      if (name==='server-only') return {};
      if (name==='next/headers') return {headers:async()=>new Headers({origin})};
      if (name==='next/cache') return {revalidatePath:(url:string)=>revalidated.push(url)};
      if (name==='next/navigation') return {notFound:()=>assert.fail('Unexpected notFound'),redirect:()=>assert.fail('Unexpected redirect')};
      if (name==='next/link') return ({href,children}:{href:string;children:ReactNode})=>createElement('a',{href},children);
      if (name==='react' && file.endsWith('/admissions/forms.tsx')) return {
        useActionState:(dispatch:Reducer)=>{ reducer=dispatch; return [current,()=>{},false]; },
        useSyncExternalStore:()=>true,useEffect:()=>{},useRef:(value:unknown)=>({current:value}),
      };
      if (!name.startsWith('.')) return external(name);
      const base = resolve(dirname(file),name);
      if (base===resolve(web,'lib/auth')) return {sessionToken:async()=>actor,appOrigin:()=>origin,key:()=>new Uint8Array(32)};
      if (base===resolve(web,'app/mark')) return {EduverseMark:()=>null};
      return load([base+'.ts',base+'.tsx',base].find(existsSync)??base);
    },mod,mod.exports,fetchBoundary,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const home = 'app/workspace/[schoolId]/admissions/';
  const page = load(resolve(web,home+'[caseId]/page.tsx')).default as
    typeof import('../app/workspace/[schoolId]/admissions/[caseId]/page.tsx')['default'];
  const editor = load(resolve(web,home+'forms.tsx')).AdmissionUpdateForm as
    typeof import('../app/workspace/[schoolId]/admissions/forms.tsx')['AdmissionUpdateForm'];
  return {
    traffic,revalidated,moves,transportErrors,
    async casePage() {
      return renderToStaticMarkup(await page({params:Promise.resolve({schoolId:school,caseId}),
        searchParams:Promise.resolve({caseListAfter:listCursor,revisionAfter:'4'})}));
    },
    reducer() { assert.ok(reducer); return reducer; },
    actionView(state:AdmissionState) {
      current = state;
      return renderToStaticMarkup(createElement(editor,{school,caseId,revision:4,operation:'move',
        stages:[{key:'approved',label:'Accepted',outcome:'ADMITTED'}]}));
    },
  };
}

for(const breakReceipt of [false,true]) {
  test(breakReceipt?'a committed decision with undecodable HTTP receipt stays unconfirmed until the exact manual read':
    'the real staff reducer and HTTP client confirm one exact OPEN to ADMITTED move', {timeout:15_000}, async(t)=>{
    const f = await fixture(t,breakReceipt);
    const prior = await f.casePage();
    assert.match(prior,/<strong>Draft review<\/strong> · In progress/);
    assert.match(prior,/value="approved">Accepted \(final decision: Approved\)/);
    const edit = f.reducer();
    f.traffic.length=0;
    const result = await edit({kind:'idle'},form());
    assert.deepEqual(f.traffic,[['GET',path],['POST',move]]);
    assert.equal(result.kind,breakReceipt?'unconfirmed':'success');
    assert.equal(result.enrollmentCheck,undefined);
    assert.deepEqual(f.revalidated,breakReceipt?[]:[workspace,workspace+'/'+caseId]);
    const locked = f.actionView(result);
    assert.match(locked,/<fieldset\b[^>]*disabled=""/);
    assert.match(locked,/>Reload case<\/button>/);
    if (breakReceipt) {
      assert.match(locked,/Could not confirm the change/);
      assert.doesNotMatch(locked,/Admission case updated|SyntaxError|Unexpected end/);
    } else assert.match(locked,/role="status"[^>]*>Admission case updated\./);
    assert.equal(await edit(result,form()),result);
    assert.deepEqual(f.traffic,[['GET',path],['POST',move]],'queued submission sends no traffic');
    assert.deepEqual(f.moves,[{revision:5,previousStage:'draft',nextStage:'approved',occurredAt}]);

    f.traffic.length=0;
    const confirmed = await f.casePage();
    assert.match(confirmed,/<strong>Accepted<\/strong> · Approved/);
    assert.match(confirmed,/<strong>Draft review → Accepted<\/strong>/);
    assert.match(confirmed,new RegExp('href="'+workspace+'\\?after='+listCursor+'"'));
    assert.match(confirmed,/Your role cannot view enrollment status/);
    assert.doesNotMatch(confirmed,/name="targetStage"|Enrolled as|Continue to class placement|Pay/);
    assert.deepEqual(f.traffic.slice(0,2),[['GET',membership],['GET',path]]);
    assert.deepEqual(f.traffic.slice(2).map(([verb,url])=>verb+' '+url).sort(),
      [history,pipeline,answers].map(url=>'GET '+url).sort());
    assert.deepEqual(f.transportErrors,[]);
    assert.equal(f.moves.length,1,'manual read does not repeat the decision');
  });
}
