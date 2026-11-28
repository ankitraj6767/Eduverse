import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { compileFunction } from 'node:vm';
import { isValidElement, type ReactElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import * as batchContracts from '../lib/attendance-batch-contracts.ts';
import * as attendanceContracts from '../lib/attendance-contracts.ts';
import * as correctionContracts from '../lib/attendance-correction-contracts.ts';
import { attendanceBatchInput, exactBatchResult, prepareBatch } from '../lib/attendance-batch-contracts.ts';

const learner = (n: number) => '96d5bcb8-0ed4-4140-b13d-' + String(n).padStart(12, '0');
const mark = (n: number) => ({ studentId: learner(n), status: 'PRESENT' as const, expectedRevision: 0 });
test('batch bodies require 1–50 unique students, explicit statuses and exact safe integer revisions', () => {
  assert.equal(attendanceBatchInput.safeParse({ marks: [] }).success, false);
  assert.equal(attendanceBatchInput.safeParse({ marks: Array.from({ length: 50 }, (_, n) => mark(n)) }).success, true);
  assert.equal(attendanceBatchInput.safeParse({ marks: Array.from({ length: 51 }, (_, n) => mark(n)) }).success, false);
  assert.equal(attendanceBatchInput.safeParse({ marks: [mark(1), mark(1)] }).success, false);
  for (const bad of [{ status: '' }, { expectedRevision: -1 }, { expectedRevision: '1' }, { expectedRevision: Number.MAX_SAFE_INTEGER }]) {
    assert.equal(attendanceBatchInput.safeParse({ marks: [{ ...mark(1), ...bad }] }).success, false);
  }
});
test('draft maps only explicitly chosen eligible rows, and acknowledgment must match every mark exactly', () => {
  const rows = [
    { studentId: learner(1), studentNumber: 'FIRST', displayName: 'One', status: null, revision: null },
    { studentId: learner(2), studentNumber: 'SECOND', displayName: 'Two', status: 'EXCUSED' as const, revision: 2 },
    { studentId: learner(3), studentNumber: 'THIRD', displayName: 'Three', status: null, revision: null },
  ];
  const draft = { [learner(1)]: 'PRESENT' as const, [learner(2)]: 'EXCUSED' as const, [learner(4)]: 'LATE' as const };
  const open = { closed: false, requiresApprovalForExisting: false };
  assert.deepEqual(prepareBatch(rows, draft, open), [mark(1)]);
  assert.deepEqual(prepareBatch(rows, { ...draft, [learner(2)]: 'LATE' }, { ...open, requiresApprovalForExisting: true }), [mark(1)]);
  assert.deepEqual(prepareBatch(rows, draft, { ...open, closed: true }), []);
  assert.ok(exactBatchResult({ marks: [mark(1)] }, { marks: [{ studentId: learner(1), status: 'PRESENT', revision: 1 }] }));
  assert.ok(!exactBatchResult({ marks: [mark(1)] }, { marks: [{ studentId: learner(2), status: 'PRESENT', revision: 1 }] }));
  assert.ok(!exactBatchResult({ marks: [mark(1)] }, { marks: [{ studentId: learner(1), status: 'PRESENT', revision: 2 }] }));
});

const editorFile = '../app/workspace/[schoolId]/attendance/batch/editor.tsx';
type Snapshot = import('../app/workspace/[schoolId]/attendance/batch/actions.ts').BatchSnapshot;
type Outcome = import('../app/workspace/[schoolId]/attendance/batch/actions.ts').BatchOutcome;
const requireModule = createRequire(import.meta.url);
const context = batchContracts.attendanceBatchContext.parse({
  schoolId:learner(80),yearId:learner(81),classId:learner(82),date:'2026-11-23',after:'',view:'assigned',
});
const initial:Snapshot = {
  caps:{closed:false,requiresApprovalForExisting:false},next:undefined,
  rows:[
    {studentId:learner(1),studentNumber:'S001',displayName:'One',status:null,revision:null},
    {studentId:learner(2),studentNumber:'S002',displayName:'Two',status:null,revision:null},
  ],
};
const refreshed:Snapshot = {...initial,rows:[
  {...initial.rows[0],status:'PRESENT',revision:1},{...initial.rows[1],status:'EXCUSED',revision:2},
]};
const uncertain:Outcome={kind:'unconfirmed',message:'Synthetic server acknowledgement was unconfirmed.'};

type EditorProps = {
  id?:string;type?:string;value?:string;checked?:boolean;disabled?:boolean;children?:ReactNode;
  onClick?:()=>void;onSubmit?:(e:{preventDefault:()=>void})=>void;
  onChange?:(e:{target:{value:string;checked:boolean}})=>void;
};
function node(source:ReactNode, type:string, predicate:(p:EditorProps)=>boolean=()=>true):ReactElement<EditorProps>{
  function find(value:ReactNode):ReactElement<EditorProps>|undefined{
    if(Array.isArray(value))return value.map(find).find(Boolean);
    if(!isValidElement<EditorProps>(value))return undefined;
    return value.type===type&&predicate(value.props)?value:find(value.props.children);
  }
  const found=find(source);
  assert.ok(found,'Missing '+type);
  return found;
}
function batchEditor(firstSave:'rejected'|'unconfirmed'){
  const file = new URL(editorFile,import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true},
  });
  assert.deepEqual(diagnostics,[]);
  const implementation={} as typeof import('../app/workspace/[schoolId]/attendance/batch/editor.tsx');
  const states:unknown[]=[], attempts:unknown[][]=[], reloads:unknown[]=[];
  let index=0, inflight:Promise<unknown>|undefined;
  const stubs={
    saveAttendanceBatch:async (...args:unknown[])=>{
      attempts.push(args);
      if(attempts.length===1){
        if(firstSave==='rejected')throw new Error('Synthetic action response lost');
        return uncertain;
      }
      return {kind:'saved',output:{marks:[{studentId:learner(2),status:'PRESENT',revision:3}]},message:'Saved 1 attendance mark.'};
    },
    reloadAttendanceBatch:async (scope:unknown)=>{
      reloads.push(scope);
      if(reloads.length===1)throw new Error('Synthetic reload response lost');
      return {kind:'loaded',snapshot:refreshed};
    },
  };
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(name==='react')return {
      useId:()=> 'batch-fixture',useSyncExternalStore:()=>true,
      useState:(seed:unknown)=>{
        const key=index++;
        if(!(key in states))states[key]=seed;
        return [states[key],(next:unknown)=>{
          states[key]=typeof next==='function'?next(states[key]):next;
        }];
      },
      useTransition:()=>[false,(fn:()=>Promise<unknown>)=>{inflight=fn();}],
    };
    if(name.endsWith('/attendance-contracts'))return attendanceContracts;
    if(name.endsWith('/attendance-batch-contracts'))return batchContracts;
    if(name.endsWith('/attendance-correction-contracts'))return correctionContracts;
    if(name==='./actions')return stubs;
    if(name.endsWith('.module.css'))return {};
    return requireModule(name);
  },implementation);
  const view=()=>{index=0;return implementation.BatchEditor({context,initial,canRequestCorrection:false});};
  const settle=async()=>{
    const pending=inflight;
    inflight=undefined;
    await pending;
  };
  const select=(n:number)=>node(view(),'select',(p)=>p.id==='batch-fixture-'+learner(n)).props.onChange?.({target:{value:'PRESENT',checked:false}});
  const confirm=()=>node(view(),'input',(p)=>p.type==='checkbox').props.onChange?.({target:{value:'',checked:true}});
  const submit=async()=>{node(view(),'form').props.onSubmit?.({preventDefault:()=>{}});await settle();};
  const reload=async()=>{
    node(view(),'button',(p)=>p.children==='Reload current marks').props.onClick?.();
    await settle();
  };
  return {view,select,confirm,submit,reload,attempts,reloads,html:()=>renderToStaticMarkup(view())};
}

test('a rejected save transport keeps exact selections locked until the user reloads current marks',async()=>{
  const f=batchEditor('rejected');
  f.select(1);f.select(2);f.confirm();
  await f.submit();
  assert.deepEqual(f.attempts,[[context,{marks:[mark(1),mark(2)]},true]]);
  assert.match(f.html(),/We could not confirm whether the batch saved/);
  assert.match(f.html(),/Reload current marks/);
  assert.match(f.html(),/<fieldset[^>]* disabled=""/);
  assert.equal(node(f.view(),'select',(p)=>p.id==='batch-fixture-'+learner(1)).props.value,'PRESENT');
  assert.equal(node(f.view(),'select',(p)=>p.id==='batch-fixture-'+learner(2)).props.value,'PRESENT');
  assert.equal(node(f.view(),'input',(p)=>p.type==='checkbox').props.checked,false);
  await f.submit();
  assert.equal(f.attempts.length,1);
  assert.deepEqual(f.reloads,[]);
});

test('failed reload preserves the locked draft; successful reload removes already-saved rows and requires new confirmation',async()=>{
  const f=batchEditor('unconfirmed');
  f.select(1);f.select(2);f.confirm();
  await f.submit();
  await f.reload();
  assert.match(f.html(),/Your draft has not been cleared/);
  assert.match(f.html(),/<fieldset[^>]* disabled=""/);
  assert.equal(node(f.view(),'select',(p)=>p.id==='batch-fixture-'+learner(1)).props.value,'PRESENT');
  assert.equal(node(f.view(),'select',(p)=>p.id==='batch-fixture-'+learner(2)).props.value,'PRESENT');
  await f.reload();
  assert.deepEqual(f.reloads,[context,context]);
  assert.match(f.html(),/Current marks reloaded. Review and re-confirm/);
  assert.equal(node(f.view(),'select',(p)=>p.id==='batch-fixture-'+learner(1)).props.value,'');
  assert.equal(node(f.view(),'select',(p)=>p.id==='batch-fixture-'+learner(2)).props.value,'PRESENT');
  await f.submit();assert.equal(f.attempts.length,1);
  f.confirm();await f.submit();
  assert.deepEqual(f.attempts[1],[context,{marks:[{...mark(2),expectedRevision:2}]},true]);
  assert.match(f.html(),/Saved 1 attendance mark/);
});
