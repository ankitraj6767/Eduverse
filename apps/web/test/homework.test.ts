import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import { familyHomeworkSchema, homeworkPublicationSchema, newHomeworkSchema } from '../lib/homework-contracts.ts';

const uid = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const base = { termId: uid, subjectId: uid, title: '  Practice fractions  ', instructions: 'Read page 2.', dueOn: '2028-02-29' };
test('homework accepts plain class-wide content with bounded text and valid calendar dates', () => {
  assert.equal(newHomeworkSchema.parse(base).title, 'Practice fractions');
  for (const extra of [{instructions: '   '}, {title: 'a'.repeat(141)}, {instructions: 'a'.repeat(4001)}, {dueOn: '2027-02-29'}, {termId: 'not-a-term'}])
    assert.equal(newHomeworkSchema.safeParse({...base, ...extra}).success, false);
});
test('publication uses exact safe revision and family reads drop private extras', () => {
  assert.deepEqual(homeworkPublicationSchema.parse({ id: uid, published: 'false', expectedRevision: '0' }),
    { id: uid, published: false, expectedRevision: 0 });
  for (const expectedRevision of ['9007199254740991', '-1', '+2', '01', '1e2', '']) {
    assert.equal(homeworkPublicationSchema.safeParse({ id: uid, published: 'true', expectedRevision }).success, false);
  }
  const row = familyHomeworkSchema.parse({ ...base, id: uid, classLabel: 'Example', section: 'A', subjectLabel: 'Math', studentId: uid, revision: 1, actor: 'Private' });
  assert.deepEqual(Object.keys(row).sort(), ['classLabel', 'dueOn', 'id', 'instructions', 'section', 'subjectLabel', 'title']);
});

type HomeworkState=import('../app/workspace/[schoolId]/homework/actions.ts').HomeworkState;
const scope={schoolId:uid,yearId:uid,classId:uid};
const item={id:uid,title:'Practice fractions',revision:1,published:false};
const published:HomeworkState={kind:'success',saved:{revision:2,published:true},message:'Published for linked families. No notifications were sent.'};
const withdrawn:HomeworkState={kind:'success',saved:{revision:3,published:false},message:'Withdrawn from the family portal. No notifications were sent.'};
function publicationFixture(state:HomeworkState){
  const file=new URL('../app/workspace/[schoolId]/homework/forms.tsx',import.meta.url);
  const external=createRequire(import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX},
  });
  assert.deepEqual(diagnostics,[]);
  const module={} as typeof import('../app/workspace/[schoolId]/homework/forms.tsx');
  let dispatch:((previous:HomeworkState,body:FormData)=>Promise<HomeworkState>)|undefined;
  const calls:unknown[][]=[];
  compileFunction(outputText,['require','exports'])((name:string)=>{
    if(name.endsWith('.module.css'))return {};
    if(name==='react')return {useSyncExternalStore:()=>true,useActionState:(action:typeof dispatch)=>{dispatch=action;return [state,()=>{},false];}};
    if(name==='./actions')return {setHomeworkPublication:async (...args:unknown[])=>{calls.push(args);return withdrawn;}};
    return external(name);
  },module);
  const view=(row=item)=>module.PublicationForm({scope,item:row});
  return {view,calls,markup:(row=item)=>renderToStaticMarkup(view(row)),dispatch:(form:FormData)=>{
    assert.ok(dispatch);
    return dispatch(state,form);
  }};
}
function firstForm(node:ReactNode):ReactElement<{children?:ReactNode}>|undefined{
  if(Array.isArray(node))return node.map(firstForm).find(Boolean);
  if(!isValidElement<{children?:ReactNode}>(node))return undefined;
  return node.type==='form'?node:firstForm(node.props.children);
}

test('a fresher server revision supersedes either retained publication receipt and binds the next explicit action',async()=>{
  for(const [receipt,fresh,button,expected] of [
    [published,{...item,revision:3,published:false},'Publish homework','true'],
    [withdrawn,{...item,revision:4,published:true},'Withdraw homework','false'],
  ] as const){
    const f=publicationFixture(receipt);
    const html=f.markup(fresh);
    assert.match(html,new RegExp('>'+button+'<'));
    assert.match(html,new RegExp('name="expectedRevision" value="'+fresh.revision+'"'));
    assert.match(html,new RegExp('name="published" value="'+expected+'"'));
    assert.doesNotMatch(html,/role="status"|No notifications were sent/);
    const form=firstForm(f.view(fresh));
    assert.equal(form?.key,fresh.revision+':'+fresh.published);
    assert.match(html,/<input(?=[^>]+name="confirm")(?=[^>]+required="")[^>]+>/);
    assert.deepEqual(f.calls,[]);
    const data=new FormData();
    data.set('expectedRevision',String(fresh.revision));
    data.set('published',expected);
    data.set('confirm','on');
    await f.dispatch(data);
    assert.deepEqual(f.calls,[[scope,item.id,data]]);
  }
});

test('an acknowledged newer result is shown before the list catches up, but a contradictory same revision cannot show its old publication state',()=>{
  const f=publicationFixture(published);
  for(const sameOrOlder of [item,{...item,revision:2,published:true}]){
    const html=f.markup(sameOrOlder);
    assert.match(html,/name="expectedRevision" value="2"/);
    assert.match(html,/>Withdraw homework</);
    assert.match(html,/role="status"[^>]*>Published for linked families/);
  }
  const disputed=f.markup({...item,revision:2,published:false});
  assert.match(disputed,/>Publish homework</);
  assert.notEqual(firstForm(f.view({...item,revision:2,published:false}))?.key,firstForm(f.view())?.key);
  assert.doesNotMatch(disputed,/role="status"|No notifications were sent/);
  const newerSame=f.markup({...item,revision:4,published:true});
  assert.match(newerSame,/>Withdraw homework</);
  assert.match(newerSame,/name="expectedRevision" value="4"/);
  assert.doesNotMatch(newerSame,/role="status"|No notifications were sent/);
});
