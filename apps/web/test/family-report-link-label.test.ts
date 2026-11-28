import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'c71a5ad2-b2cc-4883-abe1-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const child={studentId:id(11),displayName:'Synthetic student'},origin='http://127.0.0.1:8080';
const token='synthetic-report-member',denied=new Error('Synthetic unavailable');
const app='/workspace/'+school.id+'/my-report-cards',member='/api/v1/me/schools',schoolApi='/api/v1/schools/'+school.id;
const reportsApi=schoolApi+'/my-report-cards',linkedApi=schoolApi+'/my-children',ownApi=schoolApi+'/my-student';
const report=(cursor:number,templateLabel:string,termLabel='First term',version=1)=>({
  cursor:id(cursor),yearId:id(cursor+200),termId:id(cursor+300),templateLabel,termLabel,version,
});
const subject=report(21,'Progress report'),alternative=report(22,'Performance summary');
const canary='Private record pointer';

function fixture({rows=[subject,alternative],linked=true}:{
  rows?:ReturnType<typeof report>[];linked?:boolean;
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json([{...school,permissions:[]}]);
    if(path===linkedApi)return Response.json(linked?[child]:[]);
    if(path===ownApi)return Response.json({displayName:child.displayName});
    assert.ok(path===reportsApi||path===reportsApi+'/children/'+child.studentId,path);
    return Response.json(rows.map((row)=>({...row,privateIdentity:canary})));
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name.endsWith('.module.css'))return {};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(path===resolve(web,'lib/family-report-availability-session'))return {reportAvailabilitySession:async()=>null};
      if(path===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const entry=load(resolve(web,'app/workspace/[schoolId]/my-report-cards/page.tsx')) as {
    default:(request:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  return {calls,paths:()=>calls.map(({path})=>path),async render(query:Query={mode:'student'}){
    return renderToStaticMarkup(await entry.default({params:Promise.resolve({schoolId:school.id}),
      searchParams:Promise.resolve(query)}));
  }};
}
function reportLinks(html:string){
  return Array.from(html.matchAll(/<a class="button secondary" aria-label="([^"]+)" href="([^"]+)">(Open report card)<\/a>/g),
    ([,label,href,visible])=>{const url=new URL(href.replaceAll('&amp;','&'),origin);
      return {label,visible,path:url.pathname,query:Object.fromEntries(url.searchParams)};
    });
}

test('same-term released reports have distinct names that start with the visible link text and retain the exact report URL',async()=>{
  const f=fixture(),html=await f.render(),links=reportLinks(html);
  assert.deepEqual(links,[
    {label:'Open report card for First term, Progress report, version 1',visible:'Open report card',path:app,
      query:{mode:'student',report:subject.cursor,version:'1'}},
    {label:'Open report card for First term, Performance summary, version 1',visible:'Open report card',path:app,
      query:{mode:'student',report:alternative.cursor,version:'1'}},
  ]);
  assert.ok(links.every(({label,visible})=>label.startsWith(visible)));
  assert.doesNotMatch(html,new RegExp(canary));
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:ownApi,query:{}},{path:reportsApi,query:{limit:'21'}}]);
});

test('identical spoken captions are numbered within the visible page without exposing year IDs or changing the linked-child URL',async()=>{
  const rows=[subject,report(22,'PROGRESS  REPORT','FIRST TERM'),report(23,'Other report')];
  const f=fixture({rows}),childAfter=id(10),after=id(20);
  const links=reportLinks(await f.render({mode:'children',child:child.studentId,childAfter,after}));
  assert.deepEqual(links.map(({label})=>label),[
    'Open report card for First term, Progress report, version 1, report 1 on this page',
    'Open report card for FIRST TERM, PROGRESS  REPORT, version 1, report 2 on this page',
    'Open report card for First term, Other report, version 1',
  ]);
  assert.ok(links.every(({label})=>rows.every(({yearId,termId})=>!label.includes(yearId)&&!label.includes(termId))));
  assert.deepEqual(links[1].query,{mode:'children',child:child.studentId,childAfter,after,report:rows[1].cursor,version:'1'});
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childAfter}},
    {path:reportsApi+'/children/'+child.studentId,query:{limit:'21',after}}]);
});

test('lookahead does not participate in visible naming or change the next page pointer',async()=>{
  const rows=Array.from({length:21},(_,i)=>report(i+21,i===20?'Template 1':'Template '+(i+1)));
  const f=fixture({rows}),html=await f.render();
  assert.equal(reportLinks(html).length,20);
  assert.match(reportLinks(html)[0].label,/Template 1, version 1$/);
  assert.match(html,new RegExp('after='+rows[19].cursor+'">Next page'));
  assert.doesNotMatch(html,new RegExp(rows[20].cursor));
});

test('an unlinked child still cannot read names, reports or their released metadata',async()=>{
  const f=fixture({linked:false});
  await assert.rejects(f.render({mode:'children',child:child.studentId}),denied);
  assert.deepEqual(f.paths(),[member,linkedApi]);
});
