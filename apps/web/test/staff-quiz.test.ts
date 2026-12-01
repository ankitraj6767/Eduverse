import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as React from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as quizContracts from '../lib/staff-quiz-contracts.ts';
import {canAppendQuiz,canPublishQuiz,quizCourseContext,newStaffQuizQuestion,staffQuizPaper,staffQuizPath,staffQuizExactFilter}
  from '../lib/staff-quiz-contracts.ts';
const schoolId='042541f0-fe3a-4733-ace7-4d5e5250202a',yearId='22ae9cbb-1cee-4ef1-9240-0f758cf19753',
  classId='0bb3d1a8-e11d-4eb1-803d-4139f9945562',courseId='ca72df99-0bfb-47b9-8884-59f3de37bb50',quizId='f5c7441b-0c20-48f1-b5b0-259c893b90fc',
  questionId='ac062932-02b9-4fac-91e1-8f8f0097cdd9';
const input={prompt:'  Fictional question? ',choices:['First',' Second ','Third'],correctIndex:'1',expectedRevision:'2'};
const question={position:1,id:questionId,prompt:'Fictional question?',choices:['First','Second','Third'],correctIndex:1};
const quiz={id:quizId,title:'Synthetic quiz',state:'DRAFT' as const,revision:2};
test('single-line question input requires ordered distinct choices and an exact zero-based correct choice',()=>{
  assert.deepEqual(newStaffQuizQuestion.parse(input),{prompt:'Fictional question?',choices:['First','Second','Third'],correctIndex:1,expectedRevision:2});
  for(const bad of [{choices:['First',' first ']},{choices:['Only']},{correctIndex:'3'},{correctIndex:''},{correctIndex:'01'},
    {expectedRevision:'0.1'},{prompt:'bad\u0000record'},{prompt:'Two\nlines'},{choices:['1','2','3','4','5','6','7']}])
    assert(!newStaffQuizQuestion.safeParse({...input,...bad}).success);
});
test('staff paper order and publication freeze are exact; empty drafts cannot publish',()=>{
  const empty=staffQuizPaper.parse({quiz,questions:[]});
  assert(canAppendQuiz(empty));
  assert(!canPublishQuiz(empty));
  const paper=staffQuizPaper.parse({quiz,questions:[question]});
  assert(canPublishQuiz(paper));
  assert(!staffQuizPaper.safeParse({quiz,questions:[{...question,position:2}]}).success);
  assert(!staffQuizPaper.safeParse({quiz,questions:[question,{...question,position:2}]}).success);
  assert(!staffQuizPaper.safeParse({quiz,questions:[{...question,correctIndex:3}]}).success);
  const published=staffQuizPaper.parse({quiz:{...quiz,state:'PUBLISHED'},questions:[question]});
  assert(!canAppendQuiz(published));
  assert(!canPublishQuiz(published));
});
test('quiz navigation keeps class and course context and capability has no question projection',()=>{
  const scope={schoolId,yearId,classId,courseId};
  assert.equal(staffQuizPath(scope,quizId),'/workspace/'+schoolId+'/learning-courses/'+courseId+'/quizzes/'+quizId+'?year='+yearId+'&class='+classId);
  assert.throws(()=>staffQuizPath(scope,quizId,questionId));
  assert(!staffQuizExactFilter.safeParse({year:yearId,class:[classId,yearId]}).success);
  const context={courseTitle:'Synthetic course',courseState:'DRAFT',classLabel:'Fictional class',section:'A',yearLabel:'Synthetic year'};
  assert(quizCourseContext.safeParse(context).success);
  assert(!quizCourseContext.safeParse({...context,questions:[question]}).success);
});

test('controlled quiz authoring remains read-only until the exact form can capture answers and confirmation',()=>{
  const file=new URL('../app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/forms.tsx',import.meta.url);
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{
    fileName:file.pathname,reportDiagnostics:true,compilerOptions:{
      module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,ignoreDeprecations:'6.0',
    },
  });
  assert.deepEqual(diagnostics,[]);
  const require=createRequire(import.meta.url);
  const scope={schoolId,yearId,classId,courseId};
  const appendProps={scope,quiz:quizId,revision:2};
  const publishProps={...appendProps,title:quiz.title,quantity:2,audience:'Fictional class',context:{
    courseTitle:'Synthetic course',courseState:'DRAFT' as const,classLabel:'Fictional class',section:'A',yearLabel:'Synthetic year',
  }};
  const disabledFieldset=/<fieldset[^>]* disabled=""/;
  const unexpectedWrite=()=>assert.fail('Rendering a quiz must not dispatch any write');
  function implementation(clientState?:unknown[]){
    const exports={} as typeof import('../app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/forms.tsx');
    const read=(name:string)=>{
      if(name.endsWith('.module.css'))return {};
      if(name==='./actions')return {appendQuizQuestion:unexpectedWrite,createQuizDraft:unexpectedWrite,publishReviewedQuiz:unexpectedWrite};
      if(name.endsWith('/staff-quiz-contracts'))return quizContracts;
      if(name==='react'){
        if(!clientState)return React;
        return {...React,useSyncExternalStore:(_subscribe:unknown,client:()=>boolean)=>client(),
          useState:()=>[clientState.shift(),unexpectedWrite],useActionState:()=>[{kind:'idle'},unexpectedWrite,false]};
      }
      return require(name);
    };
    compileFunction(outputText,['require','exports'],{filename:file.pathname})(read,exports);
    return exports;
  }
  const renderAppend=(states?:unknown[])=>renderToStaticMarkup(React.createElement(implementation(states).QuizQuestionForm,appendProps));
  const renderPublish=(states?:unknown[])=>renderToStaticMarkup(React.createElement(implementation(states).QuizPublicationForm,publishProps));
  assert.match(renderAppend(),disabledFieldset);
  assert.match(renderPublish(),disabledFieldset);
  const duplicate=renderAppend(['Which state flows?',['Solid',' solid '],'1']);
  assert.doesNotMatch(duplicate,disabledFieldset);
  assert.match(duplicate,/role="status">Choices must be distinct, ignoring case and surrounding spaces/);
  assert.match(duplicate,/<button[^>]* disabled="">Append question<\/button>/);
  const needsAnswer=renderAppend(['Which state flows?',['Solid','Liquid'],'']);
  assert.doesNotMatch(needsAnswer,/Choices must be distinct/);
  assert.match(needsAnswer,/<button[^>]* disabled="">Append question<\/button>/);
  assert.match(renderAppend(['Which state flows?',['Solid','Liquid'],'1']),
    /<button class="button primary" type="submit">Append question<\/button>/);
  const readyToReview=renderPublish([false]);
  assert.doesNotMatch(readyToReview,disabledFieldset);
  assert.match(readyToReview,/<button[^>]* disabled="">Publish and freeze quiz<\/button>/);
  assert.match(renderPublish([true]),/<button class="button primary" type="submit">Publish and freeze quiz<\/button>/);
});

const rootUrl='/api/v1/schools/'+schoolId+'/academic-years/'+yearId+'/classes/'+classId+'/learning-courses/'+courseId+'/quizzes';
const memberPath='/api/v1/me/schools',syntheticOrigin='http://127.0.0.1:8080';
const pageFile='app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/[quizId]/page.tsx';
const web=fileURLToPath(new URL('../',import.meta.url));
const pageDenied=new Error('Synthetic not found');

function exactPaperFixture({courseState='DRAFT',paperState='PUBLISHED',granted=true,validId=true}:{
  courseState?:'DRAFT'|'PUBLISHED';paperState?:'DRAFT'|'PUBLISHED'|'ARCHIVED';granted?:boolean;validId?:boolean;
}={}){
  const calls:string[]=[],modules=new Map<string,Record<string,unknown>>();
  const readFetch:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,syntheticOrigin);
    assert.equal(url.search,'');
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer synthetic-only');
    const path=url.pathname;
    calls.push(path);
    if(path===memberPath)return Response.json([{id:schoolId,displayName:'Synthetic school',slug:'synthetic-school',
      permissions:granted?['learning.quizzes.manage']:[]}]);
    if(path===rootUrl+'/capabilities')return Response.json({courseTitle:'Synthetic course',courseState,classLabel:'Synthetic class',
      section:'A',yearLabel:'Synthetic year'});
    assert.equal(path,rootUrl+'/'+quizId);
    return Response.json({quiz:{...quiz,state:paperState,id:validId?quizId:courseId},questions:[question]});
  };
  const loader=createRequire(import.meta.url);
  function load(file:string):Record<string,unknown>{
    const cached=modules.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    modules.set(file,module.exports);
    const requireModule=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw pageDenied;},redirect:()=>{throw pageDenied;}};
      if(name==='next/link')return ({children,href}:{children?:React.ReactNode;href:string})=>React.createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {panel:'panel',items:'items',item:'item',instructions:'instructions'};
      if(!name.startsWith('.'))return loader(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-only'};
      if(path===resolve(dirname(resolve(web,pageFile)),'../forms'))return {
        QuizQuestionForm:()=>React.createElement('p',{},'Existing question entry control'),
        QuizPublicationForm:()=>React.createElement('p',{},'Existing publication control'),
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      requireModule,module,module.exports,readFetch,{env:{EDUVERSE_API_ORIGIN:syntheticOrigin}});
    return module.exports;
  }
  return {calls,async render(){
    const page=load(resolve(web,pageFile)) as typeof import('../app/workspace/[schoolId]/learning-courses/[courseId]/quizzes/[quizId]/page.tsx');
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId,courseId,quizId}),
      searchParams:Promise.resolve({year:yearId,class:classId})}));
  }};
}

test('exact frozen paper reopened under a private draft course still explains why learners cannot open it',async()=>{
  const f=exactPaperFixture();
  const html=await f.render();
  assert.match(html,/Published · paper frozen/);
  assert.match(html,/Learners cannot open this quiz while its course is a private draft\./);
  assert.doesNotMatch(html,/Existing question entry control|Existing publication control/);
  assert.deepEqual(f.calls,[memberPath,rootUrl+'/capabilities',rootUrl+'/'+quizId]);
});

test('exact paper does not claim learner availability in a published course, or the draft-course blocker for draft or archived quizzes',async()=>{
  for(const options of [{courseState:'PUBLISHED'},{paperState:'DRAFT'},{paperState:'ARCHIVED'}] as const){
    const f=exactPaperFixture(options),html=await f.render();
    assert.doesNotMatch(html,/Learners cannot open this quiz while its course is a private draft|available to all|all learners can open/i);
    if('paperState' in options&&options.paperState==='DRAFT'){
      assert.match(html,/Existing question entry control/);
      assert.match(html,/Existing publication control/);
    }else assert.doesNotMatch(html,/Existing question entry control|Existing publication control/);
    assert.deepEqual(f.calls,[memberPath,rootUrl+'/capabilities',rootUrl+'/'+quizId]);
  }
});

test('a missing original grant or mismatched paper identity cannot render publication status',async()=>{
  const denied=exactPaperFixture({granted:false});
  await assert.rejects(denied.render(),pageDenied);
  assert.deepEqual(denied.calls,[memberPath]);
  const mismatch=exactPaperFixture({validId:false});
  await assert.rejects(mismatch.render(),/Unexpected staff quiz identity/);
});
