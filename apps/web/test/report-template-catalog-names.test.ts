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

const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const uuid=(n:number)=>'3690172d-61fe-4a41-9344-'+String(n).padStart(12,'0');
const [schoolId,after,first,second,unique]=[1,2,3,4,5].map(uuid);
const base='/workspace/'+schoolId+'/report-card-templates';
const api='/api/v1/schools/'+schoolId+'/report-card-templates';
const member='/api/v1/me/schools',origin='http://127.0.0.1:8080',token='fixture-template-reader';
const rows=[
  {id:first,key:'primary',label:'Term report',version:1},
  {id:second,key:'middle',label:'Term report',version:1},
  {id:unique,key:'annual',label:'Annual report',version:2},
];
const denied=new Error('fixture denied');

function fixture(){
  const calls:{path:string;search:string}[]=[];
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');assert.equal(options?.cache,'no-store');assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push({path:url.pathname,search:url.search});
    if(url.pathname===member)return Response.json([{id:schoolId,slug:'synthetic-school',displayName:'Synthetic school',permissions:['reports.cards.draft']}]);
    if(url.pathname===api)return Response.json(rows);
    const found=rows.find(({id})=>url.pathname===api+'/'+id);
    assert.ok(found);
    return Response.json({...found,sections:[{kind:'EXAM_RESULTS',heading:'Saved '+found.key+' heading'}]});
  };
  const modules=new Map<string,Record<string,unknown>>();
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true}});
    assert.deepEqual(diagnostics,[]);
    const mod:{exports:Record<string,unknown>}={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'])((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;}};
      if(name==='next/link')return ({children,prefetch:_prefetch,...props}:{children?:ReactNode;href:string;prefetch?:boolean})=>
        createElement('a',props,children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token};
      if(name==='./form')return {ReportTemplateEditor:()=>assert.fail('no editor for the draft-only actor')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const page=load(resolve(web,'app/workspace/[schoolId]/report-card-templates/page.tsx')) as typeof import('../app/workspace/[schoolId]/report-card-templates/page.tsx');
  async function render(search:Record<string,string>){
    calls.length=0;
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(search)}));
  }
  return {calls,render};
}

test('same-name same-version latest report templates have distinguishable catalog links that open the exact immutable version',async()=>{
  const f=fixture(),html=await f.render({after});
  const links=[...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*aria-label="([^"]+)"[^>]*>View exact version<[/]a>/g)];
  assert.equal(links.length,3);
  const names=links.map(([, ,name])=>name);
  assert.equal(new Set(names).size,3,'different saved template keys are indistinguishable by accessible name');
  assert.match(names[0]!,/^View exact version.*Term report.*version 1.*primary$/);
  assert.match(names[1]!,/^View exact version.*Term report.*version 1.*middle$/);
  assert.equal(names[2],'View Annual report version 2');
  assert.deepEqual(f.calls,[{path:member,search:''},{path:api,search:'?limit=25&after='+after}]);
  for(const [i,row] of rows.entries()){
    const link=new URL(links[i]![1]!.replaceAll('&amp;','&'),origin);
    assert.equal(link.pathname,base);
    assert.deepEqual([...link.searchParams],[['after',after],['version',row.id]]);
    const detail=await f.render(Object.fromEntries(link.searchParams));
    assert.ok(detail.includes('Saved '+row.key+' heading'));
    assert.ok(detail.includes('href="'+base+'?after='+after+'">Back to template catalog</a>'));
    assert.deepEqual(f.calls,[{path:member,search:''},{path:api+'/'+row.id,search:''}]);
  }
});
