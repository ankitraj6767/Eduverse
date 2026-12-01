import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as circulation from '../lib/library-circulation-contracts.ts';
import {borrowerSchema,circulationId,circulationSearchSchema,loanCapabilitySchema,loanReviewInput,reviewTicketPayload,
  staffLoanDueStatus,staffLoanSchema,strictCirculationPage,validLoanDue} from '../lib/library-circulation-contracts.ts';
const school='836fe27e-a88d-4222-9ecf-fa8e8f5a450d';
const copyId='67535cbf-1883-4b7d-b298-0a4a7286624b';
const bookId='f4201db5-1766-4504-8348-93dfd8349f56';
const studentId='1bfcfcea-870d-4989-a071-c85d17f2d0f5';
const issue={copyPage:{search:'Shelf'},borrowerPage:{search:'School'},copyId,bookId,studentId,dueOn:'2026-11-30'};

test('circulation dates stay exact and school-local, through a leap-year boundary',()=>{
  assert(validLoanDue('2024-02-29','2024-02-29'));
  assert(validLoanDue('2025-02-28','2024-02-29'));
  for (const raw of ['2024-02-28','2025-03-01','2025-02-29','2024-02-29T00:00:00Z'])
    assert.equal(validLoanDue(raw,'2024-02-29'),false);
  assert.deepEqual(circulation.loanDueWindow('9999-12-30'),{first:'9999-12-30',last:'9999-12-31'});
  assert(validLoanDue('9999-12-31','9999-12-30'));
  assert.equal(circulation.loanDueWindow('0000-01-01'),null);
  assert.equal(loanCapabilitySchema.safeParse({canRead:false,canIssue:true,schoolToday:'2026-11-26'}).success,false);
});
test('staff loan status compares only valid school civil dates; return takes precedence',()=>{
  const loan={dueOn:'2024-02-29',returnedOn:null};
  assert.equal(staffLoanDueStatus(loan,'2024-02-28'),'On loan');
  assert.equal(staffLoanDueStatus(loan,'2024-02-29'),'Due today');
  assert.equal(staffLoanDueStatus(loan,'2024-03-01'),'Past due');
  for(const today of [undefined,'','2025-02-29','2024-2-29','2024-02-29T23:45:00+05:30','0000-01-01'])
    assert.equal(staffLoanDueStatus(loan,today),'On loan');
  assert.equal(staffLoanDueStatus({...loan,dueOn:'2025-02-29'},'2025-03-01'),'On loan');
  assert.equal(staffLoanDueStatus({...loan,returnedOn:'2024-03-01'},'2024-03-02'),'Returned');
  assert.equal(staffLoanDueStatus({...loan,returnedOn:'2024-02-28'},'2024-02-29'),'Returned');
  assert.equal(staffLoanDueStatus({...loan,returnedOn:'2024-02-28'}),'Returned');
});
test('draft review accepts only exact query bounds, canonical ids, and justified selection input',()=>{
  assert.deepEqual(loanReviewInput.parse(issue),issue);
  assert.equal(loanReviewInput.safeParse({...issue, studentName:'browser must not supply name'}).success,false);
  assert.equal(circulationId.parse(studentId.toUpperCase()),studentId);
  for (const search of ['','a',' school\u200d ','\u0000ah']) assert.equal(circulationSearchSchema.safeParse({search}).success,false);
  assert.equal(circulationSearchSchema.parse({search:'  School '}).search,'School');
});
test('receipt and borrower projections never carry private ancillary fields',()=>{
  const loan={id:school,bookId,copyId,studentId,title:'Fictional book',accessionCode:'SHELF.01',studentName:'Fictional Reader',
    issuedOn:'2026-11-26',dueOn:'2026-11-27',returnedOn:null};
  assert.deepEqual(staffLoanSchema.parse({...loan,contact:'omit',operationId:school}),loan);
  assert.deepEqual(borrowerSchema.parse({studentId,studentName:loan.studentName,contact:'omit'}),
    {studentId,studentName:loan.studentName});
  assert.equal(staffLoanSchema.safeParse({...loan,returnedOn:'2026-11-25'}).success,false);
});
test('unknown or non-ascending pages cannot carry wrong selections forward',()=>{
  assert.deepEqual(strictCirculationPage(['a','b'],(id)=>id),['a','b']);
  assert.throws(()=>strictCirculationPage(['a','a'],(id)=>id));
  assert.throws(()=>strictCirculationPage(['a','b'],(id)=>id,'b'));
  assert.equal(reviewTicketPayload.safeParse({school,session:'a'.repeat(64),operationId:school}).success,false);
});


const external=createRequire(import.meta.url);
type NodeProps={children?:ReactNode;name?:string;type?:string;'aria-label'?:string;
  onChange?:(event:{target:{value:string}})=>void;onSubmit?:(event:{preventDefault:()=>void})=>void};
function findNode(tree:ReactNode, match:(node:ReactElement<NodeProps>)=>boolean):ReactElement<NodeProps>|undefined{
  if(Array.isArray(tree))return tree.map(child=>findNode(child,match)).find(Boolean);
  if(!isValidElement<NodeProps>(tree))return undefined;
  return match(tree)?tree:findNode(tree.props.children,match);
}
function checkout(schoolToday='2024-02-29'){
  const source=new URL('../app/workspace/[schoolId]/library-circulation/issue/review.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(source,'utf8'),{fileName:source.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022}});
  assert.deepEqual(diagnostics,[]);
  const exports={} as typeof import('../app/workspace/[schoolId]/library-circulation/issue/review.tsx');
  const calls:unknown[][]=[];
  const state:unknown[]=[true,undefined,{row:{bookId,copyId,title:'Fictional book',accessionCode:'SHELF.01'},scope:issue.copyPage},
    {row:{studentId,studentName:'Synthetic borrower'},scope:issue.borrowerPage},schoolToday];
  const flight={current:false};
  let index=0;
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(name==='react')return {useEffect:()=>{},useRef:()=>flight,useState:(seed:unknown)=>{
      const slot=index++;if(!(slot in state))state[slot]=seed;
      return [state[slot],(value:unknown)=>{state[slot]=value;}];
    }};
    if(name==='../actions')return {reviewLibraryIssue:async (...args:unknown[])=>{
      calls.push(args);
      return {kind:'error',message:'Synthetic read-only review test'};
    }};
    if(name.endsWith('.module.css'))return {};
    if(name.endsWith('/library-circulation-contracts'))return circulation;
    return external(name);
  },exports);
  const view=()=>{
    index=0;
    const tree=exports.ReviewIssueForm({school,schoolToday,base:'/workspace/'+school+'/library-circulation'});
    const form=findNode(tree,node=>node.type==='form'&&node.props['aria-label']==='Prepare exact loan review');
    assert.ok(form?.props.onSubmit);
    const date=findNode(form,node=>node.type==='input'&&node.props.type==='date');
    assert.ok(date?.props.onChange);
    return {html:renderToStaticMarkup(form),edit:(value:string)=>date.props.onChange!({target:{value}}),
      submit:()=>form.props.onSubmit!({preventDefault:()=>{}})};
  };
  return {calls,view};
}

test('the checkout review visibly blocks an invalid edited date and retains the exact school-local window',async()=>{
  const f=checkout();
  f.view().edit('2025-03-01');
  const invalid=f.view();
  assert.match(invalid.html,/<button[^>]*disabled=""[^>]*>Review loan/);
  assert.match(invalid.html,/min="2024-02-29"[^>]*max="2025-02-28"/);
  assert.match(invalid.html,/aria-describedby="loan-issue-due-window"/);
  assert.match(invalid.html,/aria-invalid="true"/);
  assert.match(invalid.html,/The selected date is outside this range/);
  invalid.submit();
  assert.deepEqual(f.calls,[]);
  for(const date of ['', '2024-02-28', '2025-02-29']){
    f.view().edit(date);
    const changed=f.view();
    assert.match(changed.html,/<button[^>]*disabled=""[^>]*>Review loan/);
    changed.submit();
    assert.deepEqual(f.calls,[]);
  }

  for(const date of ['2024-02-29','2025-02-28']){
    f.view().edit(date);
    const valid=f.view();
    assert.doesNotMatch(valid.html,/aria-invalid="true"|outside this range|<button[^>]*disabled=""[^>]*>Review loan/);
    assert.match(valid.html,/Choose a date from 2024-02-29 to 2025-02-28/);
    valid.submit();
    await new Promise<void>((done)=>setImmediate(done));
    assert.deepEqual(f.calls.at(-1),[school,{...issue,dueOn:date}]);
  }
  assert.equal(f.calls.length,2);
  const unverified=checkout('2024-02-30');
  const unavailable=unverified.view();
  assert.match(unavailable.html,/due-date window could not be verified/);
  assert.match(unavailable.html,/<button[^>]*disabled=""[^>]*>Review loan/);
  assert.doesNotMatch(unavailable.html,/min="|max="/);
  unavailable.submit();
  assert.deepEqual(unverified.calls,[]);
});
