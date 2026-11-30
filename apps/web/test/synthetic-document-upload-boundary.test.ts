import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname, resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {isValidElement, type ReactElement, type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const source = 'app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]/upload-form.tsx';
const id = (n: number) => '37c941f3-cc20-4cf1-8031-' + String(n).padStart(12, '0');
const docId = id(3), url = '/workspace/' + id(1) + '/admissions/' + id(2) + '/test-documents/' + docId + '/content';
const statusUrl = url.slice(0, -'/content'.length) + '?after=' + id(6);
const fixtureFile = new File(['%PDF-1.7 fictional test bytes'], 'fixture.pdf', {type: 'application/pdf'});
const alternateFile = new File(['%PDF-1.7 alternate fictional test bytes'], 'fixture-other.pdf', {type: 'application/pdf'});
const exact = {id: docId, state: 'SCANNING'};
const disabled = /<fieldset disabled=""/;
type Element = ReactElement<Record<string,unknown>>;
function find(value: ReactNode, predicate: (node: Element) => boolean): Element | undefined {
  if (Array.isArray(value)) for (const child of value) {
    const match = find(child, predicate);
    if (match) return match;
  }
  if (isValidElement(value)) {
    const node = value as Element;
    if (predicate(node)) return node;
    return find(node.props.children as ReactNode, predicate);
  }
}
function fixture(reply:()=>Response|Promise<Response> = () => Response.json(exact,{status:201})) {
  let selected: File | null = fixtureFile, resetCount = 0, hook = 0;
  const confirm = {checked:true};
  const calls: RequestInit[] = [], state: unknown[] = [];
  const refs:Array<{current:unknown}>=[];
  const layouts:Array<()=>void|(()=>void)>=[];
  const teardown:Array<()=>void>=[];
  const effects:Array<()=>void>=[];
  let layoutCommitted=false;
  let mountedType:Element['type']|undefined;
  const focusEvents:Array<{target:string;rendered:string}>=[];
  const touchedSubmit={},unrelatedControl={},body={};
  const ownerDocument:{body:object;activeElement:object}={body,activeElement:body};
  let refHook=0,rendered='';
  const fileControl={focus:()=>{ownerDocument.activeElement=fileControl;focusEvents.push({target:'file',rendered});}};
  const refreshControl={focus:()=>{ownerDocument.activeElement=refreshControl;focusEvents.push({target:'refresh',rendered});}};
  const entries = () => {
    const fields = new FormData();
    if (selected) fields.set('file', selected);
    if (confirm.checked) fields.set('synthetic', 'yes');
    return fields;
  };
  const host = {
    ownerDocument,
    contains:(node:unknown)=>node===touchedSubmit||node===fileControl||node===refreshControl,
    reset: () => { resetCount++; selected = null; confirm.checked = false; },
    querySelector: (query: string) => { assert.equal(query, 'input[name="synthetic"]'); return confirm; },
  };
  function readDraft() { return entries(); }
  const localFetch: typeof fetch = async (input, init) => {
    assert.equal(input, url);
    assert.equal(init?.method, 'PUT');
    assert.equal(init?.mode, 'same-origin');
    assert.equal(init?.cache, 'no-store');
    assert.equal(new Headers(init?.headers).get('x-eduverse-synthetic-confirmed'), 'yes');
    assert.equal(init?.body, selected);
    calls.push(init!);
    return reply();
  };
  const modules = new Map<string,unknown>();
  function load(path: string): unknown {
    if (modules.has(path)) return modules.get(path);
    const {outputText, diagnostics} = ts.transpileModule(readFileSync(path, 'utf8'), {fileName:path, reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS, target:ts.ScriptTarget.ES2022, jsx:ts.JsxEmit.ReactJSX,
        esModuleInterop:true, ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module = {exports:{}};
    const from = (name: string): unknown => {
      if (name === 'react') return {
        useSyncExternalStore: () => true,
        useRef(value:unknown) {return refs[refHook++]??(refs[refHook-1]={current:value});},
        useEffect(effect:()=>void) {effects.push(effect);},
        useLayoutEffect(effect:()=>void|(()=>void)) {if(!layoutCommitted)layouts.push(effect);},
        useState(value: unknown) {
          const slot = hook++;
          if (slot >= state.length) state[slot] = value;
          return [state[slot], (updated: unknown) => {state[slot] = updated;}];
        },
      };
      if (!name.startsWith('.')) return external(name);
      const local = resolve(dirname(path), name);
      return load([local, local + '.ts', local + '.tsx'].find(existsSync) ?? local);
    };
    compileFunction(outputText, ['require','module','exports','fetch','FormData'], {filename:path})(
      from, module, module.exports, localFetch, readDraft);
    modules.set(path,module.exports);
    return module.exports;
  }
  const {SyntheticUploadForm} = load(resolve(web, source)) as
    typeof import('../app/workspace/[schoolId]/admissions/[caseId]/test-documents/[docId]/upload-form');
  return {calls, resets: () => resetCount, attested: () => confirm.checked, selected: () => selected,
    attest:() => {confirm.checked = true;},
    focusEvents,
    unmount:()=>{ assert.ok(layoutCommitted); for(const cleanup of teardown.splice(0))cleanup(); },
    focusSubmit:()=>{ownerDocument.activeElement=touchedSubmit;},
    focusBody:()=>{ownerDocument.activeElement=body;},
    focusElsewhere:()=>{ownerDocument.activeElement=unrelatedControl;},
    render() {
      hook = 0;
      refHook = 0;
      // Scope wrapper is not the form. Execute the matched keyed child with
      // one mounted hook frame, as React does for this fixture's fixed slot.
      const slot={url,docId,statusUrl};
      const keyed = SyntheticUploadForm(slot) as Element;
      assert.equal(keyed.key,JSON.stringify([url,docId,statusUrl]));
      assert.equal(typeof keyed.type,'function');
      if(mountedType)assert.equal(keyed.type,mountedType);
      mountedType=keyed.type;
      const tree=(keyed.type as (props:Record<string,unknown>)=>Element)(keyed.props);
      assert.equal(tree.type,'form');
      const file = find(tree, (node) => node.type === 'input' && node.props.name === 'file');
      const submit = tree.props.onSubmit as (event: {preventDefault:()=>void;currentTarget:typeof host})=>Promise<void>;
      const change = file?.props.onChange as ((e: {currentTarget:{form:typeof host}})=>void)|undefined;
      const refresh=find(tree,(node)=>node.type==='a'&&node.props.href===statusUrl);
      const setHost=(element:Element|undefined,hostNode:object)=>{
        if(element?.props.ref)(element.props.ref as {current:object}).current=hostNode;
      };
      setHost(file,fileControl);setHost(refresh,refreshControl);
      rendered=renderToStaticMarkup(tree);
      for(const layout of layouts.splice(0)){
        const cleanup=layout();
        if(cleanup)teardown.push(cleanup);
      }
      layoutCommitted=true;
      for(const effect of effects.splice(0))effect();
      return {
        html:rendered,
        async upload(){let intercepted=false; await submit({preventDefault:()=>{intercepted=true;},currentTarget:host});assert.ok(intercepted);},
        replace(value:File){selected=value;change?.({currentTarget:{form:host}});},
      };
    },
  };
}

test('replacing the selected test file requires fresh synthetic attestation', async()=>{
  const f = fixture();
  f.render().replace(alternateFile);
  assert.equal(f.attested(),false);
  await f.render().upload();
  assert.equal(f.calls.length,0);
  assert.match(f.render().html,/Confirm that the selected file contains no real personal information/);
  f.attest();
  await f.render().upload();
  assert.equal(f.calls.length,1);
  assert.equal(f.calls[0]?.body,alternateFile);
  assert.match(f.render().html,/awaiting a scan verdict/);
});

test('unavailable or indeterminate upload results clear the file and require refreshing exact slot eligibility',async()=>{
  for(const [reply,message] of [
    [()=>new Response(null,{status:401}),/Sign in again/],
    [()=>new Response(null,{status:403}),/no longer have permission/],
    [()=>new Response(null,{status:404}),/no longer available/],
    [()=>new Response(null,{status:409}),/no longer pending/],
    [()=>new Response(null,{status:503}),/Upload could not be confirmed/],
    [()=>Response.json(exact,{status:202}),/Upload could not be confirmed/],
    [()=>Response.json({...exact,id:id(9)},{status:201}),/Upload could not be confirmed/],
    [()=>{throw new DOMException('Private timeout','TimeoutError');},/Upload could not be confirmed/],
  ] as const){
    const f=fixture(reply);
    await f.render().upload();
    assert.equal(f.selected(),null);
    assert.equal(f.attested(),false);
    assert.equal(f.resets(),1);
    const stop=f.render();
    assert.match(stop.html,message);
    assert.match(stop.html,disabled);
    assert.doesNotMatch(stop.html,/fixture\.pdf|Private timeout|Test file received|Download exact/);
    await stop.upload();
    assert.equal(f.calls.length,1);
  }
});

test('explicit content corrections stay editable and a valid exact receipt still waits for scan',async()=>{
  for(const status of [400,413,415]){
    const f=fixture(()=>new Response(null,{status}));
    await f.render().upload();
    assert.doesNotMatch(f.render().html,disabled);
    assert.equal(f.selected(),fixtureFile);
    assert.equal(f.resets(),0);
  }
  const f=fixture();
  await f.render().upload();
  assert.equal(f.selected(),null);
  assert.equal(f.resets(),1);
  assert.match(f.render().html,disabled);
  assert.match(f.render().html,/awaiting a scan verdict; it is not available to download/);
});

test('a receipt or unconfirmed upload associates the precise next status check, not a download or repeat',async()=>{
  for(const [reply,receipt] of [[()=>Response.json(exact,{status:201}),true],[()=>new Response(null,{status:503}),false]] as const){
    const f=fixture(reply);
    const initial=f.render();
    assert.ok(initial.html.includes('href="'+statusUrl+'">Refresh slot status</a>'));
    assert.doesNotMatch(initial.html,/aria-describedby="test-file-upload-result"/);
    await initial.upload();
    const result=f.render();
    assert.equal(result.html.split('Refresh slot status').length-1,1);
    assert.ok(result.html.includes('href="'+statusUrl+'" aria-describedby="test-file-upload-result">Refresh slot status</a>'));
    assert.match(result.html,/<p id="test-file-upload-result" role="status">/);
    assert.equal(result.html.includes('Test file received.'),receipt);
    assert.doesNotMatch(result.html,/Download exact clean test file|Staff review recorded|Clean verdict|fixture\.pdf/);
    assert.match(result.html,disabled);
    await result.upload();
    assert.equal(f.calls.length,1);
  }
});

test('two activations of the same rendered upload handler send one PUT and cannot overwrite its verified receipt',async()=>{
  let release!:()=>void,posted!:()=>void;
  const responseGate=new Promise<void>((resolve)=>{release=resolve;});
  const reachedServer=new Promise<void>((resolve)=>{posted=resolve;});
  const f=fixture(async()=>{
    posted();
    await responseGate;
    return Response.json(exact,{status:201});
  });
  const mounted=f.render();
  const first=mounted.upload(),second=mounted.upload();
  await reachedServer;
  await new Promise<void>((resolve)=>setImmediate(resolve));
  const requestsBeforeReceipt=f.calls.length;
  release();
  await Promise.all([first,second]);
  assert.equal(requestsBeforeReceipt,1);
  assert.equal(f.calls.length,1);
  assert.equal(f.resets(),1);
  assert.match(f.render().html,/Test file received.*awaiting a scan verdict/);
  // A queued event from the same old ready render cannot replace the receipt.
  await mounted.upload();
  assert.equal(f.calls.length,1);
  assert.match(f.render().html,/Test file received.*awaiting a scan verdict/);
});

test('a rejected local file signature and one definite 415 allow fresh verified corrections',async()=>{
  let attempts=0;
  const f=fixture(()=>++attempts===1?new Response(null,{status:415}):Response.json(exact,{status:201}));
  const invalid=new File(['not a PDF'], 'bad.pdf', {type:'application/pdf'});
  f.render().replace(invalid);f.attest();
  await f.render().upload();
  assert.equal(f.calls.length,0);
  assert.match(f.render().html,/file bytes do not match/);
  f.render().replace(fixtureFile);f.attest();
  await f.render().upload();
  assert.equal(f.calls.length,1);
  assert.doesNotMatch(f.render().html,disabled);
  f.render().replace(alternateFile);f.attest();
  await f.render().upload();
  assert.equal(f.calls.length,2);
  assert.match(f.render().html,/awaiting a scan verdict/);
});

test('terminal and uncertain keyboard uploads focus the exact described status action only after the result renders',async()=>{
  for(const [make,notice] of [
    [()=>Response.json(exact,{status:201}),/Test file received/],
    [()=>new Response(null,{status:503}),/Upload could not be confirmed/],
  ] as const){
    const f=fixture(make);
    f.focusSubmit();
    await f.render().upload();
    f.focusBody(); // Model a focused button becoming disabled in the browser.
    assert.equal(f.focusEvents.length,0);
    f.render();
    assert.equal(f.focusEvents.length,1);
    assert.equal(f.focusEvents[0]?.target,'refresh');
    const markup=f.focusEvents[0]?.rendered??'';
    assert.match(markup,notice);
    assert.ok(markup.includes('href="'+statusUrl+'" aria-describedby="test-file-upload-result"'));
    f.render();
    assert.equal(f.focusEvents.length,1);
    assert.equal(f.calls.length,1);
  }
});

test('definite rejection returns focus to file selection and pending transfers never seize external focus',async()=>{
  const wrongType=fixture(()=>new Response(null,{status:415}));
  wrongType.focusSubmit();
  await wrongType.render().upload();
  wrongType.focusBody();
  wrongType.render();
  assert.equal(wrongType.focusEvents[0]?.target,'file');
  assert.match(wrongType.focusEvents[0]?.rendered??'',/does not match a supported PDF/);
  assert.match(wrongType.focusEvents[0]?.rendered??'',/<input(?=[^>]*name="file")(?=[^>]*aria-describedby="test-file-upload-result")[^>]*>/);

  let posted!:()=>void,settle!:()=>void;
  const entered=new Promise<void>((resolve)=>{posted=resolve;});
  const wait=new Promise<void>((resolve)=>{settle=resolve;});
  const f=fixture(async()=>{posted();await wait;return new Response(null,{status:503});});
  f.focusSubmit();
  const upload=f.render().upload();
  await entered;
  f.focusElsewhere();
  settle();
  await upload;
  assert.match(f.render().html,/Upload could not be confirmed/);
  assert.equal(f.focusEvents.length,0);
});

test('this exact mounted fixture runs real layout cleanup and ignores a late PUT receipt after leaving',async()=>{
  let posted!:()=>void,settle!:()=>void;
  const entered=new Promise<void>((resolve)=>{posted=resolve;});
  const waiting=new Promise<void>((resolve)=>{settle=resolve;});
  const f=fixture(async()=>{posted();await waiting;return Response.json(exact,{status:201});});
  f.focusSubmit();
  const mounted=f.render();
  const work=mounted.upload();
  await entered;
  assert.equal(f.calls.length,1);
  const signal=f.calls[0]?.signal;
  assert.ok(signal);
  assert.equal(signal.aborted,false);
  f.unmount();
  assert.equal(signal.aborted,true);
  settle();
  await work;
  await mounted.upload();
  assert.equal(f.calls.length,1);
  assert.equal(f.resets(),0);
  assert.deepEqual(f.focusEvents,[]);
});
