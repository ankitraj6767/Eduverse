import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url));
const external=createRequire(import.meta.url);
const root='/workspace/';
const schoolId='e278c001-0000-4000-8000-000000000001';
const ticketId='e278c001-0000-4000-8000-000000000002';
const otherId='e278c001-0000-4000-8000-000000000003';
const queue=root+schoolId+'/helpdesk/queue';
const current=queue+'/'+ticketId;
const api='/api/v1/schools/'+schoolId+'/helpdesk';
const read=api+'/queue/'+ticketId;
const caps=api+'/capabilities';
const notFound=new Error('Synthetic exact reader not found');
const signedOut=new Error('Synthetic sign-in required');
const ticket={
  id:ticketId,state:'OPEN',revision:0,assignedToMe:false,categoryId:otherId,categoryLabel:'Synthetic category',
  title:'Synthetic private ticket',body:'Synthetic private ticket message',resolution:null,
  createdAt:'2026-11-29T04:30:00Z',closedAt:null,
};

class FixtureApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic private upstream error');this.status=status;}
}

function fixture(initial:Response|Error){
  const token='synthetic-helpdesk-session';
  let allowed=true, result=initial;
  const calls:string[]=[];
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};
    modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports'])((name:string)=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw notFound;},redirect:(url:string)=>{
        assert.equal(url,'/workspace');throw signedOut;
      }};
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>assert.fail('No recovery is authorized')};
      if(path===resolve(web,'lib/api'))return {
        ApiError:FixtureApiError,memberships:async(session:string)=>{
          assert.equal(session,token);
          return [{id:schoolId,displayName:'Synthetic school',permissions:['helpdesk.queue.read']}];
        },
        async response(url:string,session:string,body?:unknown,method?:string){
          assert.equal(session,token);
          assert.equal(body,undefined);
          assert.equal(method,undefined);
          calls.push(url);
          if(url===caps)return Response.json({canRead:allowed,canManage:false,canConfigure:false});
          assert.equal(url,read,'Only the original exact ticket may be read');
          if(result instanceof Error)throw result;
          return result.clone();
        },
      };
      if(name.endsWith('/homework/frame'))return {HomeworkFrame:({title,children}:{title:string;children:ReactNode})=>
        createElement('main',{},createElement('h1',{},title),children)};
      if(name.endsWith('/forms'))return {HelpdeskActionForm:()=>assert.fail('No ticket write is authorized')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports);
    return mod.exports;
  }
  const path='app/workspace/[schoolId]/helpdesk/queue/[ticketId]/page.tsx';
  const route=load(resolve(web,path)) as typeof import('../app/workspace/[schoolId]/helpdesk/queue/[ticketId]/page.tsx');
  return {calls,setResult(value:Response|Error){result=value;},deny(){allowed=false;},
    async render(){return renderToStaticMarkup(await route.default({params:Promise.resolve({schoolId,ticketId})}));}};
}

test('exact ticket temporary failure keeps a read-only retry and private queue return without revealing earlier ticket context',async()=>{
  for(const error of [new FixtureApiError(502),new FixtureApiError(503),new FixtureApiError(504),
    new DOMException('Synthetic private upstream timeout','TimeoutError')]){
    const f=fixture(error);
    const html=await f.render();
    assert.match(html,/<h1>Helpdesk ticket temporarily unavailable<\/h1>/);
    assert.ok(html.includes('href="'+current+'">Retry this ticket</a>'));
    assert.ok(html.includes('href="'+queue+'">Back to private queue</a>'));
    assert.doesNotMatch(html,/Synthetic private ticket|Synthetic category|Synthetic private upstream|Ticket ID:|follow-up notes|Review and confirm|return to open queue|No ticket exists/i);
    assert.deepEqual(f.calls,[caps,read]);
    f.setResult(Response.json(ticket));
    const restored=await f.render();
    assert.match(restored,/<h1>Synthetic private ticket<\/h1>/);
    assert.match(restored,/Synthetic private ticket message/);
    assert.doesNotMatch(restored,/Retry this ticket/);
    assert.deepEqual(f.calls,[caps,read,caps,read]);
    f.deny();
    await assert.rejects(f.render(),notFound);
    assert.deepEqual(f.calls,[caps,read,caps,read,caps]);
  }
});

test('exact ticket auth, no record and malformed or mismatched responses do not become temporary recovery',async()=>{
  for(const status of [403,404,401,400,429,500]){
    const error=new FixtureApiError(status),f=fixture(error);
    await assert.rejects(f.render(),status===401?signedOut:[403,404].includes(status)?notFound:error);
    assert.deepEqual(f.calls,[caps,read]);
  }
  for(const body of [{...ticket,id:otherId},{...ticket,body:null}]){
    const f=fixture(Response.json(body));
    await assert.rejects(f.render());
    assert.deepEqual(f.calls,[caps,read]);
  }
});
