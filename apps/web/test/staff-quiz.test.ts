import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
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
