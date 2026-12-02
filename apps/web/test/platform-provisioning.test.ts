import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import { isValidElement, type ReactElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/platform-contracts.ts';
import * as joinContracts from '../lib/invitation-join-contracts.ts';
import { platformAccessSchema, provisionedSchoolSchema, provisionSchoolSchema } from '../lib/platform-contracts.ts';

test('platform can only initialize a private school and a precisely scoped owner credential', () => {
  const input = { slug: 'fixture-school', displayName: ' Fixture school ', brandColor: '#385347', timezone: 'Asia/Kolkata',
    locale: 'en-IN', ownerEmail: 'owner.fixture@example.test', publicEnabled: true };
  assert.equal(Object.hasOwn(provisionSchoolSchema.parse(input), 'publicEnabled'), false);
  assert.equal(provisionSchoolSchema.safeParse({ ...input, slug: 'Upper Case' }).success, false);
  assert.equal(platformAccessSchema.safeParse({ canProvision: false }).success, false);
  const receipt = {
    id: '56a96001-6125-4a35-9b90-103856790a37', slug: input.slug, displayName: 'Fixture school', publicEnabled: false,
    ownerInvitation: { id: '72715310-0102-4a79-af92-9707c34ab893', expiresAt: '2026-11-27T13:15:00Z', token: 'Z'.repeat(43) },
  };
  assert.deepEqual(provisionedSchoolSchema.parse(receipt), receipt);
  assert.equal(provisionedSchoolSchema.safeParse({ ...receipt, publicEnabled: true }).success, false);
  assert.equal(provisionedSchoolSchema.safeParse({ ...receipt, ownerInvitation: { ...receipt.ownerInvitation, token: 'short' } }).success, false);
});


type ProvisionState = import('../app/platform/schools/actions.ts').ProvisionState;
const fixtureReceipt=provisionedSchoolSchema.parse({
  id:'56a96001-6125-4a35-9b90-103856790a37',slug:'fixture-school',displayName:'Fixture school',publicEnabled:false,
  ownerInvitation:{id:'72715310-0102-4a79-af92-9707c34ab893',expiresAt:'2026-11-27T13:15:00Z',token:'Z'.repeat(43)},
});
const external=createRequire(import.meta.url);

function mountedProvisioning(scenario:'success'|'denied'|'malformed'|'unconfirmed'|'unreviewed'){
  let index=0, state:ProvisionState={kind:'idle'}, mounted=false, focused=0;
  const stateValues:unknown[]=[], frames:Array<()=>void>=[], calls:unknown[][]=[];
  let reduce:((state:ProvisionState, fields:FormData)=>Promise<ProvisionState>)|undefined;
  const heading={focus:()=>{focused++;}};
  const document={getElementById:(id:string)=>id==='private-school-created'&&mounted?heading:null};
  class ApiError extends Error { readonly status:number; constructor(status:number){super('Synthetic API rejection');this.status=status;} }
  const api={ApiError,async response(path:string,token:string,input?:unknown,method?:string){
    calls.push([path,token,method,input]);
    if(path==='/api/v1/platform/access'){
      if(scenario==='denied')throw new ApiError(403);
      return Response.json({canProvision:true});
    }
    assert.equal(path,'/api/v1/platform/schools');
    assert.equal(method,'POST');
    if(scenario==='unconfirmed')throw new DOMException('Synthetic lost acknowledgement','TimeoutError');
    return Response.json(scenario==='malformed'?{...fixtureReceipt,slug:'another-school'}:fixtureReceipt,{status:201});
  }};
  function load<T>(path:string,require:(name:string)=>unknown):T{
    const source=new URL(path,import.meta.url);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(source,'utf8'),{
      fileName:source.pathname,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022},
    });
    assert.deepEqual(diagnostics,[]);
    const exports={} as T;
    compileFunction(outputText,['require','exports','document','requestAnimationFrame'])(
      require,exports,document,(callback:()=>void)=>{frames.push(callback);});
    return exports;
  }
  const backend=load<typeof import('../lib/platform-api.ts')>('../lib/platform-api.ts',name=>{
    if(name==='server-only')return {};
    if(name==='./api')return api;
    if(name==='./platform-contracts')return contracts;
    return external(name);
  });
  const origin='https://eduverse.example';
  const actions=load<typeof import('../app/platform/schools/actions.ts')>('../app/platform/schools/actions.ts',name=>{
    if(name==='next/headers')return {headers:async()=>new Headers({origin})};
    if(name.endsWith('/auth'))return {appOrigin:()=>origin,sessionToken:async()=>'synthetic-operator'};
    if(name.endsWith('/api'))return api;
    if(name.endsWith('/platform-api'))return backend;
    if(name.endsWith('/platform-contracts'))return contracts;
    return external(name);
  });
  const {ProvisionSchoolForm}=load<typeof import('../app/platform/schools/form.tsx')>('../app/platform/schools/form.tsx',name=>{
    if(name==='react')return {
      useActionState:(next:typeof reduce)=>{reduce=next;return [state,()=>{},false];},
      useState:(seed?:unknown)=>{
        const position=index++;
        if(!(position in stateValues))stateValues[position]=seed;
        return [stateValues[position],(value:unknown)=>{stateValues[position]=value;}];
      },
      useSyncExternalStore:()=>true,
    };
    if(name==='./actions')return actions;
    if(name.endsWith('/invitation-join-contracts'))return joinContracts;
    if(name.endsWith('.module.css'))return {};
    return external(name);
  });
  const commit=()=>{
    index=0;
    const rendered=ProvisionSchoolForm() as ReactElement<{children:ReactNode[]}>;
    const h2=rendered.props.children.find(node=>isValidElement(node)&&node.type==='h2') as
      ReactElement<{id?:string;ref?:(node:typeof heading)=>void}>|undefined;
    const appeared=!mounted&&h2?.props.id==='private-school-created';
    mounted=h2?.props.id==='private-school-created';
    if(appeared)h2.props.ref?.(heading);
    return renderToStaticMarkup(rendered);
  };
  const submit=async()=>{
    assert.ok(reduce);
    const form=new FormData();
    for(const [key,value] of Object.entries({slug:'fixture-school',displayName:'Fixture school',brandColor:'#385347',
      timezone:'Asia/Kolkata',locale:'en-IN',ownerEmail:'owner.fixture@example.test'}))form.set(key,value);
    if(scenario!=='unreviewed')form.set('confirm','on');
    state=await reduce(state,form);
  };
  return {commit,submit,calls,focused:()=>focused,flushFrames:()=>frames.splice(0).forEach(callback=>callback())};
}

test('confirmed school creation focuses the mounted receipt even if the animation frame ran before commit',async()=>{
  const f=mountedProvisioning('success');
  assert.match(f.commit(),/Create private school and owner code/);
  await f.submit();
  assert.equal(f.focused(),0);
  f.flushFrames();
  assert.equal(f.focused(),0,'the confirmed heading has not been committed yet');
  const html=f.commit();
  assert.match(html,/<h2[^>]*tabindex="-1"[^>]*>Private school created<[/]h2>/);
  assert.match(html,/Fixture school is unpublished. You have not been added to this school/);
  assert.doesNotMatch(html,new RegExp(fixtureReceipt.ownerInvitation.token+'|Private owner invitation code'));
  assert.match(html,/Reveal owner code once/);
  assert.ok(html.includes('href="/join-school?school='+fixtureReceipt.id+'"'));
  assert.doesNotMatch(html,/owner.fixture@example.test|[?&](?:token|email)=/);
  assert.equal(f.focused(),1);
  f.commit();
  f.flushFrames();
  assert.equal(f.focused(),1);
  assert.equal(f.calls.filter(([, ,method])=>method==='POST').length,1);
});

test('unconfirmed, mismatched, denied and unreviewed creates never mount or focus the receipt',async()=>{
  for(const [scenario,message,posts] of [
    ['malformed',/could not confirm/,1],['unconfirmed',/could not confirm/,1],
    ['denied',/do not have permission/,0],['unreviewed',/Confirm the school and intended owner/,0],
  ] as const){
    const f=mountedProvisioning(scenario);
    f.commit();
    await f.submit();
    f.flushFrames();
    const html=f.commit();
    assert.match(html,message);
    assert.doesNotMatch(html,/Private school created|Reveal owner code once|Join link for this exact school/);
    assert.equal(f.focused(),0);
    assert.equal(f.calls.filter(([, ,method])=>method==='POST').length,posts);
  }
});
