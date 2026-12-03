import assert from 'node:assert/strict';
import test from 'node:test';
import {randomBytes} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement,isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as attendanceContracts from '../lib/attendance-contracts.ts';
import * as batchContracts from '../lib/attendance-batch-contracts.ts';
import * as correctionContracts from '../lib/attendance-correction-contracts.ts';
import * as reviewedContracts from '../lib/reviewed-attendance-contracts.ts';
import {matchingReviewedReceipt,reviewedAttendanceCapability,reviewedAttendanceInput,reviewedAttendanceUrl,
  reviewedAttendanceVerification,type ReviewedAttendanceAttempt} from '../lib/reviewed-attendance-contracts.ts';
import {openReviewedAttendance,sealReviewedAttendance} from '../lib/reviewed-attendance-ticket.ts';

const id=(n:number)=>'96d5bcb8-0ed4-4140-b13d-'+String(n).padStart(12,'0');
const input={operationId:id(1),marks:[{studentId:id(10),status:'ABSENT' as const,expectedRevision:0}]};
const receipt={operationId:id(1),appliedCount:1};
const context={schoolId:id(2),yearId:id(3),classId:id(4),date:'2026-04-12',after:'FIRST',view:'assigned' as const};
const attempt={context,input};
const a='a'.repeat(64),b='b'.repeat(64);

test('only affirmative capability enables the separate lane; receipts are exact, minimal and historical',()=>{
  assert.equal(reviewedAttendanceCapability.safeParse({enabled:true}).success,true);
  for(const raw of [{enabled:false},{enabled:'yes'},{enabled:true,schoolId:id(1)},null])
    assert.equal(reviewedAttendanceCapability.safeParse(raw).success,false);
  assert.equal(matchingReviewedReceipt(input,receipt),true);
  assert.equal(matchingReviewedReceipt(input,{...receipt,operationId:id(2)}),false);
  assert.equal(matchingReviewedReceipt(input,{...receipt,appliedCount:2}),false);
  assert.deepEqual(reviewedAttendanceVerification.parse({receipt:null}),{receipt:null});
  assert.deepEqual(reviewedAttendanceVerification.parse({receipt}),{receipt});
  assert.equal(reviewedAttendanceVerification.safeParse({receipt:{...receipt,marks:input.marks}}).success,false);
});

test('exact reviewed input recognizes distinct rows and valid attendance selections only',()=>{
  assert.equal(reviewedAttendanceInput.safeParse(input).success,true);
  assert.equal(reviewedAttendanceInput.safeParse({...input,marks:[]}).success,false);
  assert.equal(reviewedAttendanceInput.safeParse({...input,marks:[input.marks[0],input.marks[0]]}).success,false);
  assert.equal(reviewedAttendanceInput.safeParse({...input,marks:[{...input.marks[0],status:'MAYBE'}]}).success,false);
  assert.equal(reviewedAttendanceInput.safeParse({...input,marks:[{...input.marks[0],expectedRevision:-1}]}).success,false);
  assert.equal(reviewedAttendanceUrl(context),'/workspace/'+id(2)+'/attendance/batch/reviewed?year='+id(3)+'&class='+id(4)+'&date=2026-04-12&view=assigned&after=FIRST');
  assert.equal(reviewedAttendanceUrl(context).includes(id(10)),false);
});

test('opaque exact signed review accepts a full capped batch only in the exact browser session',async()=>{
  const key=randomBytes(32);
  const max:ReviewedAttendanceAttempt={...attempt,input:{...input,marks:Array.from({length:50},(_,i)=>({studentId:id(i+10),status:'EXCUSED',expectedRevision:123}))}};
  const ticket=await sealReviewedAttendance(key,a,max);
  assert.equal(ticket.includes(id(10)),false);
  assert.ok(ticket.length<10_000);
  assert.deepEqual(await openReviewedAttendance(key,a,ticket),max);
  assert.equal(await openReviewedAttendance(key,b,ticket),null);
  assert.equal(await openReviewedAttendance(randomBytes(32),a,ticket),null);
  assert.equal(await openReviewedAttendance(key,a,ticket+'tamper'),null);
});

const external=createRequire(import.meta.url);
const editorPath='../app/workspace/[schoolId]/attendance/batch/reviewed/';
const lib='../../../../../../lib/';
function load<T>(loc:string,imports:Record<string,unknown>):T {
  const file=new URL(loc,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true},
  });
  assert.deepEqual(diagnostics,[]);
  const exports={} as T;
  compileFunction(outputText,['require','exports'])((name:string)=>Object.hasOwn(imports,name)?imports[name]:external(name),exports);
  return exports;
}
type Snapshot=import('../app/workspace/[schoolId]/attendance/batch/actions.ts').BatchSnapshot;
const roster:Snapshot={
  next:undefined,
  caps:{closed:false,requiresApprovalForExisting:false},
  rows:[
    {studentId:id(10),displayName:'First learner',studentNumber:'S-01',status:'PRESENT',revision:4},
    {studentId:id(11),displayName:'Second learner',studentNumber:'S-02',status:null,revision:null},
  ],
};
type Props={children?:ReactNode;id?:string;type?:string;'aria-label'?:string;
  onChange?:(event:{target:{value:string;checked:boolean}})=>void;
  onSubmit?:(event:{preventDefault:()=>void})=>void};
function find(node:ReactNode,match:(node:ReactElement<Props>)=>boolean):ReactElement<Props>|undefined {
  if(Array.isArray(node))return node.map(child=>find(child,match)).find(Boolean);
  if(!isValidElement<Props>(node))return undefined;
  return match(node)?node:find(node.props.children,match);
}
function editorFixture(){
  const states:unknown[]=[],refs:{current:unknown}[]=[],work:Promise<void>[]=[],calls:unknown[][]=[];
  const ticket='synthetic-selected-marks';
  let hook=0,ref=0;
  const module=load<typeof import('../app/workspace/[schoolId]/attendance/batch/reviewed/editor.tsx')>(editorPath+'editor.tsx',{
    [lib+'attendance-contracts']:attendanceContracts,[lib+'attendance-batch-contracts']:batchContracts,
    [lib+'attendance-correction-contracts']:correctionContracts,[lib+'reviewed-attendance-contracts']:reviewedContracts,
    '../editor.module.css':{},
    './actions':{
      prepareReviewedAttendance:async (...args:unknown[])=>{calls.push(['prepare',...args]);return {kind:'review',ticket};},
      submitReviewedAttendance:async (...args:unknown[])=>{calls.push(['submit',...args]);return {kind:'confirmed',count:2,historical:false};},
      checkReviewedAttendance:()=>assert.fail('Unexpected check of a prepared batch'),
    },
    react:{
      useId:()=>'synthetic-editor',
      useState:(initial:unknown)=>{
        const index=hook++;
        if(!(index in states))states[index]=initial;
        return [states[index],(update:unknown)=>{states[index]=typeof update==='function'?update(states[index]):update;}];
      },
      useRef:(initial:unknown)=>refs[ref++]??(refs[ref-1]={current:initial}),
      useTransition:()=>[false,(fn:()=>Promise<void>)=>{work.push(fn());}],
      useSyncExternalStore:()=>true,
    },
  });
  const view=(snapshot=roster)=>{hook=0;ref=0;return module.ReviewedAttendanceEditor({context,snapshot,canRequestCorrection:false});};
  const pick=(student:string,status:string)=>{
    const field=find(view(),node=>node.type==='select'&&node.props.id==='synthetic-editor-'+student);
    assert.ok(field?.props.onChange);
    field.props.onChange({target:{value:status,checked:false}});
  };
  async function apply(tree:ReactNode,label:string){
    const field=find(tree,node=>node.type==='form'&&node.props['aria-label']===label);
    assert.ok(field?.props.onSubmit);
    field.props.onSubmit({preventDefault:()=>{}});
    await Promise.all(work.splice(0));
  }
  return {view,pick,apply,calls,ticket};
}
test('review shows before and selected status for the exact sealed attendance selections after a same-scope roster refresh',async()=>{
  const f=editorFixture();
  f.pick(id(10),'ABSENT');
  f.pick(id(11),'LATE');
  await f.apply(f.view(),'Select reviewed attendance changes');
  assert.deepEqual(f.calls,[['prepare',context,{marks:[
    {studentId:id(10),expectedRevision:4,status:'ABSENT'},{studentId:id(11),expectedRevision:0,status:'LATE'},
  ]}]]);
  const updated:Snapshot={...roster,rows:[{...roster.rows[0],displayName:'Refreshed learner name',status:'ABSENT',revision:5}]};
  for(const snapshot of [updated,roster]){
    const html=renderToStaticMarkup(f.view(snapshot));
    assert.match(html,/Review 2 attendance changes/);
    assert.match(html,/First learner.*Before: Present\. Selected: Absent\./);
    assert.match(html,/Second learner.*Before: Not marked\. Selected: Late\./);
    assert.match(html,/Confirm exactly 2 attendance changes for this class and date/);
    assert.doesNotMatch(html,/Refreshed learner name|Review 0 attendance changes/);
  }
  const check=find(f.view(updated),node=>node.type==='input'&&node.props.type==='checkbox');
  assert.ok(check?.props.onChange);
  check.props.onChange({target:{value:'on',checked:true}});
  await f.apply(f.view(updated),'Save exact attendance review');
  assert.deepEqual(f.calls[1],['submit',f.ticket,true]);
  assert.match(renderToStaticMarkup(f.view(updated)),/This batch applied 2 attendance marks/);
});

test('the exact reviewed editor identity changes on another class date or roster page, not a same-scope refresh',async()=>{
  const StubEditor=()=>null;
  const page=load<typeof import('../app/workspace/[schoolId]/attendance/batch/reviewed/page.tsx')>(editorPath+'page.tsx',{
    'next/link':({children}:{children:ReactNode})=>createElement('a',{},children),
    'next/navigation':{notFound:()=>assert.fail('Unexpected denial'),redirect:()=>assert.fail('Unexpected redirect')},
    [lib+'api']:{ApiError:Error},
    [lib+'attendance-batch-api']:{proveAttendanceBatch:async()=>({schoolName:'Synthetic school',yearLabel:'Year',classLabel:'Class 7',section:'A'}),loadBatchPage:async()=>roster},
    [lib+'attendance-batch-contracts']:batchContracts,
    [lib+'reviewed-attendance-api']:{requireReviewedAttendance:async()=>null},
    [lib+'reviewed-attendance-contracts']:reviewedContracts,
    [lib+'reviewed-attendance-session']:{reviewedAttendanceSession:async()=>({token:'fixture-token'})},
    '../../../../../mark':{EduverseMark:()=>null},
    '../../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    './editor':{ReviewedAttendanceEditor:StubEditor},
  });
  const identity=async(scope=context)=>{
    const tree=await page.default({params:Promise.resolve({schoolId:scope.schoolId}),
      searchParams:Promise.resolve({year:scope.yearId,class:scope.classId,date:scope.date,after:scope.after,view:scope.view})});
    const value=find(tree,node=>node.type===StubEditor);
    assert.ok(value);
    return value.key;
  };
  const original=await identity();
  assert.ok(original);
  assert.equal(await identity(),original);
  for(const next of [{...context,date:'2026-04-13'},{...context,classId:id(6)},{...context,after:'OTHER'}])
    assert.notEqual(await identity(next),original);
});

test('the explicit checked receipt requires a complete response for the original operation and never resends',async()=>{
  const token='synthetic-reviewed-staff', origin='https://eduverse.example.test';
  const endpoint='/api/v1/schools/'+context.schoolId+'/academic-years/'+context.yearId+
    '/classes/'+context.classId+'/attendance/'+context.date+'/batch/reviewed';
  const secret=randomBytes(32), ticket=await sealReviewedAttendance(secret,a,attempt);
  for(const [status,range,body,expected,reads] of [
    [200,null,{receipt},'confirmed',1],
    [200,null,{receipt:null},'uncertain',1],
    [206,null,{receipt},'uncertain',0],
    [206,'bytes 0-63/128',{receipt},'uncertain',0],
    [200,'bytes 0-63/128',{receipt},'uncertain',0],
  ] as const){
    const checks:unknown[][]=[], calls:unknown[][]=[];
    let parsed=0;
    const api=load<typeof import('../lib/reviewed-attendance-api.ts')>('../lib/reviewed-attendance-api.ts',{
      'server-only':{}, './attendance-batch-contracts':batchContracts, './reviewed-attendance-contracts':reviewedContracts,
      './api':{response:async(...args:unknown[])=>{
        calls.push(args);
        const reply=Response.json(body,{status,headers:range?{'content-range':range}:{}});
        const read=reply.json.bind(reply);
        reply.json=()=>{parsed++;return read();};
        return reply;
      }},
    });
    const actions=load<typeof import('../app/workspace/[schoolId]/attendance/batch/reviewed/actions.ts')>(editorPath+'actions.ts',{
      'next/headers':{headers:async()=>new Headers({origin})},
      [lib+'api']:{ApiError:Error},
      [lib+'attendance-batch-api']:{proveAttendanceBatch:async(...args:unknown[])=>{checks.push(['scope',...args]);}},
      [lib+'attendance-batch-contracts']:batchContracts,
      [lib+'auth']:{appOrigin:()=>origin,key:()=>secret},
      [lib+'reviewed-attendance-session']:{reviewedAttendanceSession:async()=>({token,binding:a})},
      [lib+'reviewed-attendance-ticket']:{openReviewedAttendance,sealReviewedAttendance},
      [lib+'reviewed-attendance-api']:{...api,requireReviewedAttendance:async(...args:unknown[])=>{checks.push(['capability',...args]);}},
    });
    const result=await actions.checkReviewedAttendance(ticket);
    assert.deepEqual(checks,[['scope',token,context],['capability',token,context]]);
    assert.deepEqual(calls,[[endpoint+'/verify',token,input,'POST']]);
    assert.equal(result.kind,expected,'only a complete exact receipt can confirm historical application, status '+status+(range?' with range':''));
    if(result.kind==='confirmed')assert.deepEqual(result,{kind:'confirmed',count:1,historical:true});
    else assert.match(result.message,/nothing was resent|no changes were sent/i);
    assert.equal(parsed,reads);
  }
});

test('only a complete exact capability opens receipt-enabled attendance or allows an existing review to advance',async()=>{
  const token='synthetic-reviewed-staff',origin='https://eduverse.example.test';
  const endpoint='/api/v1/schools/'+context.schoolId+'/academic-years/'+context.yearId+
    '/classes/'+context.classId+'/attendance/'+context.date+'/batch/reviewed/capabilities';
  const secret=randomBytes(32),ticket=await sealReviewedAttendance(secret,a,attempt);
  const edited={marks:[{studentId:id(11),status:'LATE' as const,expectedRevision:0}]};
  const denied=new Error('not found');
  const Editor=()=>null;
  for(const [status,range,allowed] of [
    [200,null,true],[202,null,false],[206,null,false],[206,'bytes 0-9/20',false],[200,'bytes 0-9/20',false],
  ] as const){
    const calls:unknown[][]=[];
    let parsed=0;
    const api=load<typeof import('../lib/reviewed-attendance-api.ts')>('../lib/reviewed-attendance-api.ts',{
      'server-only':{}, './attendance-batch-contracts':batchContracts,'./reviewed-attendance-contracts':reviewedContracts,
      './api':{response:async(...args:unknown[])=>{
        assert.deepEqual(args,[endpoint,token],'capability denial must not send attendance or look up a receipt');
        calls.push(args);
        const reply=Response.json({enabled:true},{status,headers:{
          'cache-control':'no-store',...(range?{'content-range':range}:{}),
        }});
        const read=reply.json.bind(reply);
        reply.json=()=>{parsed++;return read();};
        return reply;
      }},
    });
    const track:unknown[][]=[];
    const shared={
      [lib+'api']:{ApiError:Error},[lib+'attendance-batch-contracts']:batchContracts,
      [lib+'attendance-batch-api']:{
        proveAttendanceBatch:async(...args:unknown[])=>{
          track.push(['scope',...args]);
          return {schoolName:'Synthetic school',yearLabel:'Year',classLabel:'Class 7',section:'A'};
        },
        loadBatchPage:async(...args:unknown[])=>{
          track.push(['roster',...args]);
          return roster;
        },
      },
      [lib+'reviewed-attendance-api']:api,
      [lib+'reviewed-attendance-session']:{reviewedAttendanceSession:async()=>({token,binding:a})},
    };
    const page=load<typeof import('../app/workspace/[schoolId]/attendance/batch/reviewed/page.tsx')>(editorPath+'page.tsx',{
      ...shared,
      'next/link':({children}:{children:ReactNode})=>createElement('a',{},children),
      'next/navigation':{notFound:()=>{throw denied;},redirect:()=>assert.fail('Unexpected redirect')},
      [lib+'reviewed-attendance-contracts']:reviewedContracts,
      '../../../../../mark':{EduverseMark:()=>null},
      '../../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
      './editor':{ReviewedAttendanceEditor:Editor},
    });
    const actions=load<typeof import('../app/workspace/[schoolId]/attendance/batch/reviewed/actions.ts')>(editorPath+'actions.ts',{
      ...shared,'next/headers':{headers:async()=>new Headers({origin})},
      [lib+'auth']:{appOrigin:()=>origin,key:()=>secret},
      [lib+'reviewed-attendance-ticket']:{openReviewedAttendance,sealReviewedAttendance},
    });
    const open=()=>page.default({params:Promise.resolve({schoolId:context.schoolId}),
      searchParams:Promise.resolve({year:context.yearId,class:context.classId,date:context.date,after:context.after,view:context.view})});
    if(allowed){
      assert.ok(find(await open(),node=>node.type===Editor));
      const prep=await actions.prepareReviewedAttendance(context,edited);
      assert.equal(prep.kind,'review');
      if(prep.kind==='review')assert.deepEqual((await openReviewedAttendance(secret,a,prep.ticket))?.input.marks,edited.marks);
      assert.deepEqual(track,[['scope',token,context],['roster',token,context],['scope',token,context],['roster',token,context]]);
      assert.equal(parsed,2);
    }else{
      await assert.rejects(open(),error=>error===denied);
      assert.equal((await actions.prepareReviewedAttendance(context,edited)).kind,'stop');
      const submit=await actions.submitReviewedAttendance(ticket,true);
      assert.equal(submit.kind,'stop');
      if(submit.kind==='stop')assert.match(submit.message,/No changes were sent/);
      const verify=await actions.checkReviewedAttendance(ticket);
      assert.equal(verify.kind,'uncertain');
      if(verify.kind==='uncertain')assert.match(verify.message,/No changes were sent/);
      assert.deepEqual(track,Array.from({length:4},()=>['scope',token,context]));
      assert.equal(parsed,0);
    }
    assert.deepEqual(calls,Array.from({length:allowed?2:4},()=>[endpoint,token]));
  }
});
