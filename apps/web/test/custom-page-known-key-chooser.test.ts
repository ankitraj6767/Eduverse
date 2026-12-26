import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToReadableStream} from 'react-dom/server';
import test from 'node:test';
import ts from 'typescript';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6',other='4b015a56-bceb-48ae-bdcd-536e529ee9e7';
const draft='website.custom-pages.draft',publish='website.custom-pages.publish';
const origin='https://fixture.example',apiOrigin='http://127.0.0.1:8080',member='/api/v1/me/schools';
const root='/workspace/'+school+'/custom-pages',known='school-information';
const token=[Buffer.from('{"alg":"RS256"}').toString('base64url'),
  Buffer.from('{"sub":"synthetic-custom-page-staff"}').toString('base64url'),'synthetic'].join('.');
const noAccess=new Error('Synthetic not found'),redirected=new Error('Synthetic redirect');
const schoolRow=(permissions:string[]=[draft,publish],id=school)=>({id,slug:'fixture-school',displayName:'Synthetic school',permissions});
type Row=ReturnType<typeof schoolRow>;
type Query=Record<string,string|string[]|undefined>;

function fixture({enabled=true,initial=[schoolRow()],signed=true,dashboard=false}:{
  enabled?:boolean;initial?:Row[];signed?:boolean;dashboard?:boolean;
}={}){
  let rows=initial,current:string|null=signed?token:null,requestOrigin:string|null=origin;
  let membershipStatus=200,afterMembership:()=>void=()=>{};
  const calls:string[]=[],redirects:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const http:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,apiOrigin);assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);assert.equal(options?.cache,'no-store');
    assert.equal(options?.redirect,'error');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    calls.push(url.pathname+url.search);
    if(url.pathname===member){
      assert.equal(url.search,'');
      const response=Response.json(rows,{status:membershipStatus});afterMembership();
      return response;
    }
    // Existing dashboard checks still run, but the chooser never requests a
    // custom page, module, list, native review, or mutation on its own.
    assert.ok(dashboard,'Unexpected native chooser read');
    assert.doesNotMatch(url.pathname,/custom-pages|website\/custom-pages/);
    return new Response(null,{status:404});
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound(){throw noAccess;},redirect(location:string){redirects.push(location);throw redirected;}};
      if(name==='next/headers')return {headers:async()=>new Headers(requestOrigin===null?{}:{origin:requestOrigin})};
      if(name==='next/link')return ({children,href,className}:{children?:ReactNode;href:string;className?:string})=>
        createElement('a',{href,className},children);
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>current,appOrigin:()=>origin};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,http,{env:{EDUVERSE_API_ORIGIN:apiOrigin,EDUVERSE_CUSTOM_PUBLIC_PAGES_ENABLED:enabled?'true':'false'}});
    return mod.exports;
  }
  const {default:Page}=load(resolve(web,'app/workspace/[schoolId]/custom-pages/page.tsx')) as typeof import('../app/workspace/[schoolId]/custom-pages/page.tsx');
  const {chooseKnownCustomPage}=load(resolve(web,'app/workspace/[schoolId]/custom-pages/actions.ts')) as typeof import('../app/workspace/[schoolId]/custom-pages/actions.ts');
  const render=async(node:ReactNode)=>{const stream=await renderToReadableStream(node);await stream.allReady;return new Response(stream).text();};
  return {calls,redirects,choose:chooseKnownCustomPage,setRows:(value:Row[])=>{rows=value;},
    setStatus:(value:number)=>{membershipStatus=value;},setOrigin:(value:string|null)=>{requestOrigin=value;},
    afterMembership:(fn:()=>void)=>{afterMembership=fn;},rotate:()=>{current='different-token';},
    async page(id=school,query:Query={}){return render(await Page({params:Promise.resolve({schoolId:id}),searchParams:Promise.resolve(query)}));},
    async dashboard(){
      const {default:Dashboard}=load(resolve(web,'app/workspace/[schoolId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/page.tsx');
      return render(await Dashboard({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({})}));
    }};
}

test('a private known-key chooser shows only its current literal modes without reading native page settings',async()=>{
  for(const permissions of [[draft],[publish],[draft,publish]]){
    const f=fixture({initial:[schoolRow(permissions)]}),html=await f.page();
    assert.match(html,/Open a known custom page/);
    assert.match(html,/does not search or list pages/);
    assert.match(html,/name="page"/);
    assert.doesNotMatch(html,/value="school-information"/);
    assert.equal(html.includes('value="draft"'),permissions.includes(draft));
    assert.equal(html.includes('value="review"'),permissions.includes(publish));
    assert.deepEqual(f.calls,[member]);
  }
});

test('chooser page fails closed for disabled, signed-out, foreign, duplicate, incomplete, or changed authority',async()=>{
  const disabled=fixture({enabled:false});await assert.rejects(disabled.page(),cause=>cause===noAccess);assert.deepEqual(disabled.calls,[]);
  const unsigned=fixture({signed:false});await assert.rejects(unsigned.page(),cause=>cause===redirected);assert.deepEqual(unsigned.redirects,['/workspace']);assert.deepEqual(unsigned.calls,[]);
  for(const rows of [[schoolRow([])],[schoolRow([draft,draft])],[schoolRow([draft],other)],[schoolRow([draft]),schoolRow([publish])],
    [schoolRow([draft]),schoolRow([publish],school.toUpperCase())]]){
    const f=fixture({initial:rows});await assert.rejects(f.page(),cause=>cause===noAccess);assert.deepEqual(f.calls,[member]);
  }
  const incomplete=fixture();incomplete.setStatus(206);await assert.rejects(incomplete.page(),cause=>cause===noAccess);assert.deepEqual(incomplete.calls,[member]);
  const changed=fixture();changed.afterMembership(changed.rotate);await assert.rejects(changed.page(),cause=>cause===noAccess);assert.deepEqual(changed.calls,[member]);
  const invalid=fixture();
  for(const id of [school.toUpperCase(),'00000000-0000-0000-0000-000000000000','../other'])
    await assert.rejects(invalid.page(id),cause=>cause===noAccess);
  await assert.rejects(invalid.page(school,{page:known}),cause=>cause===noAccess);
  assert.deepEqual(invalid.calls,[]);
});

test('only explicit existing key and selected authorized mode cause exact same-school redirect, never a native request',async()=>{
  for(const [grant,mode] of [[draft,'draft'],[publish,'review']] as const){
    const f=fixture({initial:[schoolRow([grant])]});
    await assert.rejects(f.choose({school,page:known,mode}),cause=>cause===redirected);
    assert.deepEqual(f.redirects,[root+'/'+known+'/'+mode]);assert.deepEqual(f.calls,[member]);
    const wrong=mode==='draft'?'review':'draft';
    assert.deepEqual(await f.choose({school,page:known,mode:wrong}),{kind:'unavailable'});
    assert.deepEqual(f.redirects,[root+'/'+known+'/'+mode]);assert.deepEqual(f.calls,[member,member]);
  }
});

test('server action rejects malformed, reserved, foreign, revoked and origin-mismatched choices without native page reads',async()=>{
  const f=fixture(),input={school,page:known,mode:'draft'};
  for(const raw of [{...input,page:'home'},{...input,page:'a--b'},{...input,page:'a-'},{...input,page:'Mixed'},
    {...input,page:'%2e%2e'},{...input,page:'a/b'},{...input,page:'a'.repeat(41)},
    {...input,mode:['draft','review']},{...input,extra:true},{...input,school:school.toUpperCase()}]){
    assert.deepEqual(await f.choose(raw),{kind:'unavailable'});
  }
  f.setOrigin(null);assert.deepEqual(await f.choose(input),{kind:'unavailable'});
  f.setOrigin('https://foreign.invalid');assert.deepEqual(await f.choose(input),{kind:'unavailable'});
  assert.deepEqual(f.calls,[]);assert.deepEqual(f.redirects,[]);
  const disabled=fixture({enabled:false});assert.deepEqual(await disabled.choose(input),{kind:'unavailable'});assert.deepEqual(disabled.calls,[]);
  const unsigned=fixture({signed:false});assert.deepEqual(await unsigned.choose(input),{kind:'unavailable'});assert.deepEqual(unsigned.calls,[]);
  for(const rows of [[schoolRow([])],[schoolRow([draft,draft])],[schoolRow([publish])],[schoolRow([draft],other)],[schoolRow([draft]),schoolRow([draft])]]){
    const d=fixture({initial:rows});assert.deepEqual(await d.choose(input),{kind:'unavailable'});
    assert.deepEqual(d.calls,[member]);assert.deepEqual(d.redirects,[]);
  }
  const revoked=fixture();await revoked.page();revoked.setRows([schoolRow([publish])]);
  assert.deepEqual(await revoked.choose(input),{kind:'unavailable'});assert.deepEqual(revoked.calls,[member,member]);assert.deepEqual(revoked.redirects,[]);
  const changed=fixture();changed.afterMembership(changed.rotate);
  assert.deepEqual(await changed.choose(input),{kind:'unavailable'});assert.deepEqual(changed.calls,[member]);assert.deepEqual(changed.redirects,[]);
});

test('school dashboard discovers the exact chooser only when enabled and the original literal grant is still present',async()=>{
  for(const permissions of [[draft],[publish]]){
    const f=fixture({dashboard:true,initial:[schoolRow(permissions)]});
    assert.ok((await f.dashboard()).includes('href="'+root+'"'));
    assert.equal(f.calls.filter(path=>path===member).length,2);
  }
  for(const [enabled,permissions] of [[false,[draft]],[true,[]]] as const){
    const f=fixture({dashboard:true,enabled,initial:[schoolRow([...permissions])]});
    assert.doesNotMatch(await f.dashboard(),/Open a known custom page/);
    assert.equal(f.calls.filter(path=>path===member).length,1);
  }
  const changed=fixture({dashboard:true,initial:[schoolRow([draft])]});
  changed.afterMembership(()=>changed.setRows([schoolRow([publish])]));
  assert.doesNotMatch(await changed.dashboard(),/Open a known custom page/);
  assert.equal(changed.calls.filter(path=>path===member).length,2);
});
