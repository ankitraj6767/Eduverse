import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {EncryptJWT,jwtDecrypt} from 'jose';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,isValidElement,type ReactElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {AcademicState} from '../app/workspace/[schoolId]/academics/actions.ts';

type Query=Record<string,string|string[]|undefined>;
type PlacementReducer=(state:AcademicState,form:FormData)=>Promise<AcademicState>;
type Change={kind:'placement';yearId:string;classId:string;placement?:string};
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'37c941f3-cc20-4cf1-8031-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const student={id:id(2),studentNumber:'S-ENROLLED',displayName:'Synthetic enrolled learner',revision:0};
const other={id:id(3),studentNumber:'S-OTHER',displayName:'Synthetic other learner'};
const year={id:id(4),label:'Academic year 2026',startsOn:'2026-01-01',endsOn:'2026-12-31'};
const classroom={id:id(5),yearId:year.id,label:'Grade 5',section:'A'};
const assignedElsewhere={...classroom,id:id(6),section:'B'};
const admission={id:id(8),pipelineId:id(9),reference:'CASE-PLACEMENT',applicantName:'Synthetic admitted applicant',revision:3,
  stageKey:'approved',stageLabel:'Approved',outcome:'ADMITTED'};
const admissionTime='2026-11-27T10:20:00Z';
const stageTime=(revision:number)=>new Date(Date.UTC(2026,10,27,10,revision)).toISOString();
const admissionGrants=['admissions.read',...['academics.read','academics.manage','students.read']];
const reportGrants=[...admissionGrants,'reports.cards.draft'];
const term=id(104), termIdOther=id(102), reportClassOther=id(106);
const reportCohort=(termId=term,classId=classroom.id,yearId=year.id,termLabel='Fixture midyear')=>({
  cursor:termId+'~'+classId,yearId,yearLabel:year.label,termId,termLabel,classId,classLabel:classroom.label,section:classroom.section,
});
const reportTarget={classId:classroom.id, classLabel:classroom.label, section:classroom.section, studentName:student.displayName,
  termLabel:'Fixture midyear', startsOn:'2026-03-01', endsOn:'2026-06-30'};


const placed=(room=classroom)=>({classId:room.id,yearId:room.yearId,classLabel:room.label,section:room.section});

const member='/api/v1/me/schools',root='/api/v1/schools/'+school.id;
const years=root+'/academic-years',classes=years+'/'+year.id+'/classes',students=root+'/students',detail=students+'/'+student.id;
const placements=detail+'/placements';
const reportCohortsPath=root+'/report-card-cohorts';
const reportDraftPath=years+'/'+year.id+'/terms/'+term+'/students/'+student.id+'/report-card';
const reportContextPath=reportDraftPath+'/context';
const reportTemplatesPath=root+'/report-card-templates';

const caseApi=root+'/admission-cases/'+admission.id,pipelineApi=root+'/admission-pipelines/'+admission.pipelineId;

const unrelatedCaseApi=root+'/admission-cases/'+id(99);
const roster=classes+'/'+classroom.id+'/students',apply=years+'/'+year.id+'/students/'+student.id+'/placement';
const provenanceApi=(learner:string)=>roster+'/'+learner+'/placement-provenance';
const directory='/workspace/'+school.id,profile=directory+'/students/'+student.id,academics=directory+'/academics';
const attendance=directory+'/attendance', attendanceDay='2026-11-27';
const correctionsApi=classes+'/'+classroom.id+'/attendance/'+attendanceDay+'/corrections';
const sourceMarksApi=correctionsApi+'/source-marks', correctionGrant='attendance.corrections.request';
const attendanceRows=Array.from({length:25},(_,i)=>({studentId:id(300+i),studentNumber:'AT-'+String(i).padStart(3,'0'),
  displayName:'Synthetic attendance record '+i,status:null,revision:null}));

const origin='http://127.0.0.1:8080',originalToken='synthetic-registrar',secret=new Uint8Array(32).fill(16);
const academicRows=(type:'ROSTER'|'OPTION', offset:number) => Array.from({length:50},(_,i)=>({
  id:id(offset+i),studentNumber:type+'-'+String(i+1).padStart(3,'0'),displayName:'Synthetic '+type.toLowerCase()+' learner '+(i+1),
}));
const pagedRoster=academicRows('ROSTER',600),pagedCandidates=academicRows('OPTION',700);
const denied=new Error('Synthetic unavailable');
const full=['academics.read','academics.manage','students.read','attendance.read'];
const expectedChange={kind:'placement' as const,yearId:year.id,classId:classroom.id};
function fixture({permissions=full,token=originalToken,readStudent=student,readClass=classroom,studentStatus=200,receiptClass=classroom.id,classOptions,existingPlacements=[],placementStatus=200,writeStatus=200,enrollmentStatus=200,receiptCase=admission.id,caseOutcome='ADMITTED',caseStatus=200,caseReply,historyReply,academicRosterReply,commitOnPut=false,enrolledStudentId=student.id,attendancePagingTarget=false,unmarkedAttendanceTarget=false,attendanceRosterFailures=[],academicPaging=false,provenanceRoster=false,caseRevision=admission.revision,stageEventCount=caseOutcome==='ADMITTED'?caseRevision+1:0,reportCohortReply,reportContextReply,extraReportSchool,correctionHandoff}:{
  permissions?:string[];token?:string;readStudent?:typeof student;readClass?:typeof classroom;studentStatus?:number;receiptClass?:string;
  classOptions?:Array<typeof classroom>;existingPlacements?:Array<ReturnType<typeof placed>>;placementStatus?:number|Error|(() => Response);writeStatus?:number|Response;
  enrollmentStatus?:number;receiptCase?:string;caseOutcome?:string;caseStatus?:number;caseReply?:()=>Response;historyReply?:()=>Response;academicRosterReply?:()=>Response|undefined;commitOnPut?:boolean;enrolledStudentId?:string;attendancePagingTarget?:boolean;unmarkedAttendanceTarget?:boolean;attendanceRosterFailures?:readonly (number|Error|Response)[];academicPaging?:boolean;provenanceRoster?:boolean;stageEventCount?:number;caseRevision?:number;
  reportCohortReply?:(query:URLSearchParams)=>Response;reportContextReply?:()=>Response;extraReportSchool?:string;
  correctionHandoff?:{canRequest?:boolean; source?:'matching'|'neighbor'|'denied'};
}={}){
  const calls:{path:string;query:Record<string,string>;method:string;body?:string}[]=[],revalidated:string[]=[],prepared:Change[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const formModulePath=resolve(web,'app/workspace/[schoolId]/academics/form.tsx');
  let nextRosterRead = 0;
  let placementView:AcademicState={kind:'idle'}, reducer:PlacementReducer|undefined, reloadCount=0;
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams),method:options!.method!,body:options?.body as string|undefined});
    if(options?.method==='PUT'){
      assert.equal(path,apply,'Only the exact enrolled student can be written in the synthetic reviewed test');
      if(commitOnPut)existingPlacements.push(placed(classroom));
      if(writeStatus instanceof Response)return writeStatus;
      return writeStatus===200?Response.json({studentId:student.id,yearId:year.id,classId:receiptClass}):new Response(null,{status:writeStatus});
    }
    assert.equal(options?.method,'GET');
    assert.equal(options?.body,undefined);
    if(path===member)return Response.json([{...school,permissions},...(extraReportSchool?[{...school,id:extraReportSchool,permissions}]:[])]);
    if(path===caseApi)return caseReply?caseReply():caseStatus===200?Response.json({...admission,outcome:caseOutcome,revision:caseRevision,
      stageKey:caseOutcome==='ADMITTED'?'approved':'intake'}):new Response(null,{status:caseStatus});
    if(path===unrelatedCaseApi+'/enrollment')return new Response(null,{status:404});
    if(path===caseApi+'/enrollment')return enrollmentStatus===200?Response.json({
      caseId:receiptCase,studentId:enrolledStudentId,studentNumber:student.studentNumber,enrolledAt:admissionTime,
    }):new Response(null,{status:enrollmentStatus});
    if(path===caseApi+'/history'){
      if(historyReply)return historyReply();
      const after=Number(url.searchParams.get('after')),limit=Number(url.searchParams.get('limit'));
      const key=(revision:number)=>revision%2===0?'intake':'review';
      const events=Array.from({length:stageEventCount},(_,revision)=>({
        revision,occurredAt:stageTime(revision),previousStage:revision===0?null:key(revision-1),
        nextStage:revision===stageEventCount-1?'approved':key(revision),
      }));
      return Response.json(events.filter(({revision})=>revision>after).slice(0,limit));
    }
    if(path===caseApi+'/form-answers')return new Response(null,{status:404});
    if(path===pipelineApi)return Response.json({id:admission.pipelineId,label:'Synthetic pipeline',createdAt:admissionTime,
      stages:[{key:'intake',label:'Intake',entryPoint:true,outcome:'OPEN'},{key:'approved',label:'Approved',entryPoint:false,outcome:'ADMITTED'},
        ...(stageEventCount?[{key:'review',label:'Review',entryPoint:false,outcome:'OPEN'}]:[])],
      transitions:[{fromStage:'intake',toStage:'approved'},
        ...(stageEventCount?[{fromStage:'intake',toStage:'review'},{fromStage:'review',toStage:'intake'},
          {fromStage:'review',toStage:'approved'}]:[])]});
    if(path===years)return Response.json([year]);
    if(path===classes)return Response.json(classOptions??[readClass]);
    if(path===detail)return studentStatus===200?Response.json(readStudent):new Response(null,{status:studentStatus});
    if(path===placements){
      if(placementStatus instanceof Error)throw placementStatus;
      if(typeof placementStatus==='function')return placementStatus();
      return placementStatus===200?Response.json(existingPlacements):new Response(null,{status:placementStatus});
    }
    const rosterReply=path===roster?academicRosterReply?.():undefined;
    if(rosterReply)return rosterReply;
    if(academicPaging && (path===roster || path===students)){
      const after=url.searchParams.get('after')??'';
      const limit=Number(url.searchParams.get('limit'));
      return Response.json((path===roster ? pagedRoster : pagedCandidates).filter(row=>row.studentNumber>after).slice(0,limit));
    }
    if(path===reportCohortsPath) {
      assert.equal(url.searchParams.get('limit'),'25');
      return reportCohortReply?.(url.searchParams) ?? Response.json([reportCohort()]);
    }
    if(path===reportContextPath)return reportContextReply?.()??Response.json(reportTarget);
    if(path===reportDraftPath) return Response.json({}, {status:404});
    if(path===reportTemplatesPath) return Response.json([]);
    if(path===roster||path===classes+'/'+assignedElsewhere.id+'/students')return Response.json(provenanceRoster?[student,other]:[other]);
    if(provenanceRoster&&(path===provenanceApi(student.id)||path===provenanceApi(other.id)||
      (academicPaging&&path===provenanceApi(pagedRoster[24].id))))return Response.json({
      schoolToday:'2026-11-27',timezone:'Asia/Kolkata',academicYearStartsOn:year.startsOn,academicYearEndsOn:year.endsOn,
      placementRecordedAt:'2026-09-27T13:05:02+05:30',outgoingPromotionRecordedAt:null,
    });
    if(correctionHandoff&&path===correctionsApi+'/capabilities') return Response.json({
      canRequest:correctionHandoff.canRequest!==false,canDecide:true,requiresApprovalForExisting:true,
      yearLabel:year.label,classLabel:classroom.label,section:classroom.section,
    });
    if(correctionHandoff&&path===correctionsApi)return Response.json([]);
    if(correctionHandoff&&path===sourceMarksApi){
      if(correctionHandoff.source==='denied')return new Response(null,{status:403});
      const marks=[...(correctionHandoff.source==='neighbor'?[]:[
        {studentId:student.id,studentName:student.displayName,status:'LATE',revision:2},
      ]),{studentId:other.id,studentName:other.displayName,status:'PRESENT',revision:6}];
      return Response.json(marks.filter(row=>row.studentId>(url.searchParams.get('after')??'')));
    }
    if(path.endsWith('/attendance/'+attendanceDay+'/roster')) {
      assert.ok([classroom.id,assignedElsewhere.id].some(classId=>path===classes+'/'+classId+'/attendance/'+attendanceDay+'/roster'));
      const failure=attendanceRosterFailures[nextRosterRead++];
      if(failure instanceof Error)throw failure;
      if(failure instanceof Response)return failure;
      if(failure!==undefined)return new Response('Synthetic private response',{status:failure});
      if(unmarkedAttendanceTarget){
        const after=url.searchParams.get('after')??'';
        const exactPlacement=existingPlacements.some(row=>row.yearId===year.id&&
          path===classes+'/'+row.classId+'/attendance/'+attendanceDay+'/roster');
        return Response.json(exactPlacement&&student.studentNumber>after?[{
          studentId:student.id,studentNumber:student.studentNumber,displayName:student.displayName,status:null,revision:null,
        }]:[]);
      }
      if(attendancePagingTarget){
        const placedLearner={studentId:student.id,studentNumber:student.studentNumber,displayName:student.displayName,status:'PRESENT',revision:1};
        return Response.json(url.searchParams.get('after') ? [placedLearner] : [...attendanceRows.slice(0,24),placedLearner]);
      }
      return Response.json(url.searchParams.get('after') ? [] : attendanceRows);
    }
    assert.equal(path,students);
    return Response.json([{id:student.id,studentNumber:student.studentNumber,displayName:student.displayName},other]);
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const from=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>revalidated.push(path)};
      if(name==='next/link')return ({children,href,className,prefetch}:{children?:ReactNode;href:string;className?:string;prefetch?:boolean})=>
        createElement('a',{href,className,'data-prefetch':prefetch===false?'off':undefined},children);
      if(name.endsWith('.module.css'))return {};
      if(name==='react'&&file===formModulePath)return {...external(name),useActionState:(callback:PlacementReducer)=>{
        reducer=callback;return [placementView,()=>{},false];
      }};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>secret,sessionToken:async()=>token,appOrigin:()=>origin};
      if(path===resolve(web,'app/workspace/[schoolId]/my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(path===resolve(web,'app/workspace/[schoolId]/attendance/corrections/forms'))return {
        RequestMarkCorrection:({mark}:{mark:{studentId:string;revision:number}})=>createElement('p',
          {'data-synthetic-correction':mark.studentId,'data-revision':mark.revision},'Private synthetic review form'),
      };
      if(path===resolve(web,'app/workspace/[schoolId]/admissions/forms'))return {
        AdmissionUpdateForm:()=>assert.fail('Fixture must not display a case write'),};
      if(path===resolve(web,'app/workspace/[schoolId]/academics/form'))return {
        AcademicForm:({children,change}:{children?:ReactNode;change:Change})=>{
          if(change.kind==='placement')prepared.push(change);
          return createElement('form',{'data-kind':change.kind,'data-exact':!!change.placement},children);
        },
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process','window'],{filename:file})(
      from,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}},{location:{reload:()=>{reloadCount++;}}});
    return module.exports;
  }
  const page=async(filepath:string,query:Query={},routeSchool=school.id,reportStudent=student.id,reportYear=year.id)=>{
    const route=load(resolve(web,'app/workspace/[schoolId]',filepath,'page.tsx')) as {
      default:(props:{params:Promise<{schoolId:string;studentId:string;caseId:string;yearId:string;termId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
    };
    return renderToStaticMarkup(await route.default({params:Promise.resolve({
      schoolId:routeSchool,studentId:reportStudent,caseId:admission.id,yearId:reportYear,termId:term,
    }),
      searchParams:Promise.resolve(query)}));
  };
  return {calls,revalidated,prepared,paths:()=>calls.map(({path})=>path),student:(query?:Query)=>page('students/[studentId]',query),academics:(query:Query)=>page('academics',query),
    recordedPlacements:(query:Query)=>page('students/[studentId]/placements',query),
    async historyOrigin(learner:string,caseId:string){
      const {sealAdmissionPlacementHistory}=load(resolve(web,'lib/academic-placement-entry.ts')) as
        typeof import('../lib/academic-placement-entry.ts');
      return sealAdmissionPlacementHistory(secret,token,school.id,learner,{caseId});
    },
    attendance:(query:Query)=>page('attendance',query),corrections:(query:Query)=>page('attendance/corrections',query),admission:(query?:Query)=>page('admissions/[caseId]',query),
    reports:(query:Query,routeSchool?:string)=>page('report-cards',query,routeSchool),
    draft:(query:Query,reportStudent?:string,reportYear?:string)=>page('report-cards/[yearId]/[termId]/[studentId]',query,school.id,reportStudent,reportYear),
    provenance:(query:Query)=>page('academics/placement-provenance',query),
    renderPlacementForm(change:Change,state:AcademicState={kind:'idle'}){
      placementView=state;reducer=undefined;
      const {AcademicForm}=load(formModulePath) as typeof import('../app/workspace/[schoolId]/academics/form');
      const tree=AcademicForm({schoolId:school.id,change,children:createElement('select',{name:'studentId'})});
      assert.ok(reducer);
      const props=tree.props as {children:unknown[];onSubmit?:(event:{preventDefault:()=>void})=>void};
      let prevented=false;
      props.onSubmit?.({preventDefault:()=>{prevented=true;}});
      const reload=props.children.find((node)=>isValidElement(node)&&node.type==='button'&&
        (node as ReactElement<{children:string}>).props.children==='Check placement') as ReactElement<{onClick:()=>void}>|undefined;
      return {html:renderToStaticMarkup(tree),action:reducer as PlacementReducer,prevented,reload:reload?.props.onClick,reloadCount:()=>reloadCount};
    },
    async submit(change:Change,studentId=student.id){
      const {saveAcademic}=load(resolve(web,'app/workspace/[schoolId]/academics/actions.ts')) as {
        saveAcademic:(school:string,change:Change,form:FormData)=>Promise<{kind:string;message?:string}>;
      };
      const form=new FormData();form.set('studentId',studentId);
      return saveAcademic(school.id,change,form);
    }};
}

function extract(html:string,text:string){
  const href=Array.from(html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/g)).find((match)=>match[2].startsWith(text))?.[1];
  assert.ok(href,'Missing exact link: '+text);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}
const exactPlacement=async()=>extract(await fixture().student(),'Place this student').query.placement;

test('an exact enrolled student profile opens a private placement path through existing year and class choices',async()=>{
  const f=fixture();
  const start=extract(await f.student(),'Place this student');
  assert.equal(start.path,academics);
  assert.deepEqual(Object.keys(start.query),['placement']);
  assert.ok(!start.query.placement.includes(student.id));
  assert.ok(!start.query.placement.includes(student.studentNumber));
  assert.ok(!start.query.placement.includes(student.displayName));
  const selection=await f.academics(start.query);
  assert.match(selection,/Placing:<\/strong> Synthetic enrolled learner \(S-ENROLLED\)/);
  assert.deepEqual(extract(selection,'Back to this student record'),{path:profile,query:{}});
  assert.doesNotMatch(selection,/year-name/);
  const yearLink=extract(selection,'View classes');
  assert.deepEqual(yearLink.query,{year:year.id,placement:start.query.placement});
  const classList=await f.academics(yearLink.query);
  assert.doesNotMatch(classList,/class-name/);
  const classLink=extract(classList,'Choose class for placement');
  assert.deepEqual(classLink.query,{year:year.id,class:classroom.id,placement:start.query.placement});
  const classroomHtml=await f.academics(classLink.query);
  assert.match(classroomHtml,/<form data-kind="placement" data-exact="true">/);
  assert.match(classroomHtml,new RegExp('<option value="'+student.id+'" selected="">S-ENROLLED'));
  const options=classroomHtml.match(/<select[^>]*name="studentId"[^>]*>(.*?)<\/select>/)?.[1];
  assert.ok(options);
  assert.doesNotMatch(options,/S-OTHER/);
  assert.match(classroomHtml,/Class attendance/);
  assert.ok(!f.paths().includes(students));
  assert.equal(f.paths().filter((path)=>path===placements).length,2);
  assert.ok(f.calls.every(({method})=>method==='GET'));
});

test('ordinary academic setup keeps its candidate directory, and each original grant is required for the private handoff',async()=>{
  const normal=fixture();
  const html=await normal.academics({year:year.id,class:classroom.id});
  assert.match(html,/data-exact="false"/);
  assert.match(html,/S-OTHER · Synthetic other learner/);
  assert.ok(normal.paths().includes(students));
  assert.ok(!normal.paths().includes(placements));
  const placement=await exactPlacement();
  for(const missing of ['academics.read','academics.manage','students.read']){
    const deniedFixture=fixture({permissions:full.filter((value)=>value!==missing)});
    await assert.rejects(deniedFixture.academics({placement}),denied);
    assert.deepEqual(deniedFixture.paths(),[member]);
    if(missing!=='students.read')assert.doesNotMatch(await deniedFixture.student(),/Place this student/);
  }
});

test('raw, cross-session, absent or mismatched learners and out-of-year classes do not preselect a student',async()=>{
  const placement=await exactPlacement();
  const raw=fixture();
  await assert.rejects(raw.academics({placement:student.id}),denied);
  assert.deepEqual(raw.calls,[]);
  const crossSession=fixture({token:'different synthetic registrar'});
  await assert.rejects(crossSession.academics({placement}),denied);
  assert.deepEqual(crossSession.paths(),[member]);
  const missing=fixture({studentStatus:404});
  await assert.rejects(missing.academics({placement}),denied);
  assert.deepEqual(missing.paths(),[member,detail]);
  const mismatch=fixture({readStudent:{...student,id:other.id}});
  await assert.rejects(mismatch.academics({placement}),/Unexpected student record response/);
  assert.deepEqual(mismatch.paths(),[member,detail]);
  const wrongYear=fixture({readClass:{...classroom,yearId:id(87)}});
  await assert.rejects(wrongYear.academics({year:year.id,class:classroom.id,placement}),denied);
  assert.deepEqual(wrongYear.paths(),[member,detail,years,classes]);
});

test('the existing placement action reauthorizes the bound selection and sends only the exact reviewed target on confirmation',async()=>{
  const placement=await exactPlacement(),picker=fixture();
  await picker.academics({year:year.id,class:classroom.id,placement});
  const confirmation=picker.prepared.at(-1);
  assert.ok(confirmation?.placement);
  assert.notEqual(confirmation.placement,placement);
  await assert.rejects(fixture().academics({placement:confirmation.placement}),denied);
  const f=fixture();
  for(const [change,selected] of [[{...expectedChange,placement},student.id],[confirmation,other.id],
    [{...confirmation,yearId:id(88)},student.id],[{...confirmation,classId:id(89)},student.id]] as const)
    assert.equal((await f.submit(change,selected)).kind,'error');
  assert.ok(f.paths().every(path=>path===member));
  assert.deepEqual(f.revalidated,[]);
  assert.equal((await f.submit(confirmation)).kind,'success');
  assert.deepEqual(f.calls.at(-1),{path:apply,query:{},method:'PUT',body:JSON.stringify({classId:classroom.id})});
  assert.deepEqual(f.revalidated,[academics]);
  const changed=fixture({receiptClass:id(81)});
  assert.equal((await changed.submit(confirmation)).kind,'unconfirmed');
  assert.deepEqual(changed.revalidated,[]);
});

test('an exact registrar reload shows a concurrent same-year placement and cannot submit a second one',async()=>{
  const placement=await exactPlacement();
  const selection={year:year.id,class:classroom.id,placement};
  for (const record of [placed(),placed(assignedElsewhere)]) {
    const f=fixture({classOptions:[classroom,assignedElsewhere],existingPlacements:[record]});
    const html=await f.academics(selection);
    assert.match(html,/Placement already recorded/);
    assert.match(html,new RegExp('already placed in Grade 5 · Section '+record.section));
    assert.doesNotMatch(html,/data-kind="placement"|name="studentId"/);
    assert.deepEqual(f.prepared,[]);
    assert.ok(f.calls.every(({method})=>method==='GET'));
    assert.deepEqual(f.paths().filter((path)=>path.endsWith('/placements')),[placements]);
    if (record.classId===classroom.id) assert.doesNotMatch(html,/Open the recorded class roster/);
    else {
      const href=extract(html,'Open the recorded class roster');
      assert.deepEqual(href,{path:academics,query:{year:year.id,class:assignedElsewhere.id,placement}});
      assert.match(await f.academics(href.query),/Placement already recorded/);
      assert.ok(f.paths().includes(classes+'/'+assignedElsewhere.id+'/students'));
      assert.deepEqual(f.prepared,[]);
    }
  }
});
test('missing recorded class choices, older-year records and bounded ambiguous results are handled honestly',async()=>{
  const placement=await exactPlacement();
  const query={year:year.id,class:classroom.id,placement};
  const offList=fixture({existingPlacements:[placed(assignedElsewhere)]});
  const offHtml=await offList.academics(query);
  assert.match(offHtml,/already placed in Grade 5 · Section B/);
  assert.doesNotMatch(offHtml,/Open the recorded class roster|data-kind="placement"/);
  const older=fixture({existingPlacements:[{...placed(),yearId:id(10),classLabel:'Private older class canary'}]});
  const olderHtml=await older.academics(query);
  assert.match(olderHtml,/data-kind="placement" data-exact="true"/);
  assert.doesNotMatch(olderHtml,/Private older class canary|Placement already recorded/);
  const capped=fixture({existingPlacements:Array.from({length:100},(_,i)=>({...placed(),yearId:id(100+i)}))});
  const cappedHtml=await capped.academics(query);
  assert.match(cappedHtml,/Placement could not be verified/);
  assert.doesNotMatch(cappedHtml,/data-kind="placement"|already placed/);
  assert.deepEqual(capped.prepared,[]);
});
test('new exact lookup denies session outcomes or contradictory rows without producing a writable form',async()=>{
  const placement=await exactPlacement();
  const query={year:year.id,class:classroom.id,placement};
  for (const placementStatus of [401,403,404,503]){
    const f=fixture({placementStatus});
    await assert.rejects(f.academics(query),placementStatus===503?{status:503}:denied);
    assert.deepEqual(f.paths(),[member,detail,years,classes,placements]);
    assert.deepEqual(f.prepared,[]);
  }
  const duplicate=fixture({existingPlacements:[placed(),placed(assignedElsewhere)]});
  await assert.rejects(duplicate.academics(query),{name:'ZodError'});
  assert.deepEqual(duplicate.prepared,[]);
});

test('an existing 409 race leaves the placement untouched and reload locates the winner',async()=>{
  const placement=await exactPlacement();
  const existingPlacements:Array<ReturnType<typeof placed>>=[];
  const f=fixture({classOptions:[classroom,assignedElsewhere],existingPlacements,writeStatus:409});
  const scope={year:year.id,class:classroom.id,placement};
  assert.match(await f.academics(scope),/data-kind="placement" data-exact="true"/);
  const confirmation=f.prepared.at(-1);
  assert.ok(confirmation?.placement);
  existingPlacements.push(placed(assignedElsewhere));
  const conflict=await f.submit(confirmation);
  assert.equal(conflict.kind,'conflict');
  assert.match(conflict.message??'',/already placed in a different class.*placement was not changed/);
  assert.deepEqual(f.revalidated,[]);
  const reload=await f.academics(scope);
  assert.match(reload,/already placed in Grade 5 · Section B/);
  assert.doesNotMatch(reload,/data-kind="placement"/);
  assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
});

const attendanceScope={year:year.id,class:classroom.id};
const fromClass=(html:string)=>extract(html,'Class attendance');
const backToClass=(html:string)=>extract(html,'Grade 5 · A');
test('the exact placed student can return from the date picker and roster paging without searching again',async()=>{
  const placement=await exactPlacement();
  const f=fixture({existingPlacements:[placed()]});
  const source=fromClass(await f.academics({...attendanceScope,placement}));
  assert.equal(source.path,attendance);
  assert.deepEqual(Object.keys(source.query),['year','class','fromPlacement']);
  assert.equal(source.query.year,year.id);
  assert.equal(source.query.class,classroom.id);
  for (const value of [student.id,student.studentNumber,student.displayName,placement]) assert.ok(!source.query.fromPlacement.includes(value));
  const datePicker=await f.attendance(source.query);
  const hidden=datePicker.match(/name="fromPlacement"[^>]*value="([^"]+)"/)?.[1] ??
    datePicker.match(/value="([^"]+)"[^>]*name="fromPlacement"/)?.[1];
  assert.equal(hidden,source.query.fromPlacement);
  assert.deepEqual(backToClass(datePicker),{path:academics,query:{...attendanceScope,placement}});
  assert.doesNotMatch(datePicker,/S-ENROLLED|Synthetic enrolled learner/);
  const dated=await f.attendance({...source.query,date:attendanceDay});
  const next=extract(dated,'Next roster page');
  assert.deepEqual(next,{path:attendance,query:{...attendanceScope,date:attendanceDay,after:attendanceRows[23].studentNumber,
    fromPlacement:source.query.fromPlacement}});
  const nextPage=await f.attendance(next.query);
  assert.deepEqual(backToClass(nextPage),{path:academics,query:{...attendanceScope,placement}});
  const first=extract(nextPage,'First roster page');
  assert.deepEqual(first,{path:attendance,query:{...attendanceScope,date:attendanceDay,fromPlacement:source.query.fromPlacement}});
  const returned=await f.academics(backToClass(nextPage).query);
  assert.match(returned,/already placed in Grade 5 · Section A/);
  assert.doesNotMatch(returned,/data-kind="placement"/);
  assert.ok(f.calls.every(({method,query})=>method==='GET'&&!('fromPlacement' in query)));
  assert.deepEqual(f.prepared,[]);
});
test('ordinary, unplaced and different-recorded-class journeys do not carry or mint a return context',async()=>{
  const placement=await exactPlacement();
  for(const [f,query] of [
    [fixture(),attendanceScope],
    [fixture(),{...attendanceScope,placement}],
    [fixture({classOptions:[classroom,assignedElsewhere],existingPlacements:[placed(assignedElsewhere)]}),{...attendanceScope,placement}],
  ] as const) {
    assert.deepEqual(fromClass(await f.academics(query)),{path:attendance,query:attendanceScope});
  }
});
const hashed=createHash('sha256').update(originalToken).digest('hex');
function expiredEntry(audience:string,payload:Record<string,unknown>,expired=true){
  const now=Math.floor(Date.now()/1000);
  return new EncryptJWT(payload).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience(audience)
    .setIssuedAt(now-(expired? 600:0)).setExpirationTime(now+(expired?-1:600)).encrypt(secret);
}
test('expired, substituted and wrongly scoped context degrades to normal dated attendance without broadening access',async()=>{
  const placement=await exactPlacement(),source=fixture({existingPlacements:[placed()]});
  const valid=fromClass(await source.academics({...attendanceScope,placement})).query.fromPlacement;
  assert.ok(valid);
  const entry={school:school.id,year:year.id,classId:classroom.id,placement,binding:hashed};
  const old=await expiredEntry('eduverse-attendance-placement-return',entry);
  const oldNested=await expiredEntry('eduverse-academic-placement-entry',{school:school.id,student:student.id,binding:hashed});
  const oldPair=await expiredEntry('eduverse-attendance-placement-return',{...entry,placement:oldNested},false);
  const wrongSchool=await expiredEntry('eduverse-attendance-placement-return',{...entry,school:id(25)},false);
  const wrongYear=await expiredEntry('eduverse-attendance-placement-return',{...entry,year:id(25)},false);
  const picker=fixture();
  await picker.academics({...attendanceScope,placement});
  const confirmed=picker.prepared.at(-1)?.placement;
  assert.ok(confirmed);
  const wrappedConfirmation=await expiredEntry('eduverse-attendance-placement-return',{...entry,placement:confirmed},false);
  for (const raw of ['not-a-ticket',[valid,valid],old,oldPair,wrongSchool,wrongYear,placement,wrappedConfirmation]) {
    const f=fixture();
    const html=await f.attendance({...attendanceScope,date:attendanceDay,fromPlacement:raw});
    assert.deepEqual(backToClass(html),{path:academics,query:attendanceScope});
    assert.doesNotMatch(html,/name="fromPlacement"|fromPlacement=/);
    assert.match(html,/Attendance for <time/);
  }
  for(const f of [fixture({token:'synthetic other registrar'}),fixture({permissions:full.filter(value=>value!=='academics.manage')})]){
    const html=await f.attendance({...attendanceScope,fromPlacement:valid});
    assert.deepEqual(backToClass(html),{path:academics,query:attendanceScope});
    assert.doesNotMatch(html,/name="fromPlacement"|placement=/);
    assert.deepEqual(f.paths(),[member,years,classes]);
  }
  const wrongClassFixture=fixture({classOptions:[classroom,assignedElsewhere]});
  const mismatch=await wrongClassFixture.attendance({year:year.id,class:assignedElsewhere.id,fromPlacement:valid});
  assert.deepEqual(extract(mismatch,'Grade 5 · B'),{path:academics,query:{year:year.id,class:assignedElsewhere.id}});
  assert.doesNotMatch(mismatch,/name="fromPlacement"|placement=/);
  const deniedFixture=fixture({permissions:full.filter(value=>value!=='attendance.read')});
  await assert.rejects(deniedFixture.attendance({...attendanceScope,fromPlacement:valid}),denied);
  assert.deepEqual(deniedFixture.paths(),[member]);
});

test('only the exact enrolled case hands off to the same learner’s existing private placement picker',async()=>{
  const f=fixture({permissions:admissionGrants,existingPlacements:[placed()]});
  const html=await f.admission();
  assert.match(html,/Enrolled as/);
  assert.equal(extract(html,'S-ENROLLED').path,profile);
  const next=extract(html,'Continue to class placement');
  assert.match(html,/<a[^>]+data-prefetch="off">Continue to class placement<\/a>/);
  assert.equal(next.path,academics);
  assert.deepEqual(Object.keys(next.query),['placement']);
  for(const privateValue of [student.id,student.displayName,student.studentNumber,admission.id,admission.reference]){
    assert.ok(!next.query.placement.includes(privateValue));
  }
  assert.deepEqual([...f.paths()].sort(),[member,caseApi,pipelineApi,caseApi+'/history',caseApi+'/enrollment',caseApi+'/form-answers'].sort());
  const picker=await f.academics(next.query);
  assert.match(picker,/Placing:<\/strong> Synthetic enrolled learner \(S-ENROLLED\)/);
  assert.doesNotMatch(picker,/Synthetic other learner|name="studentId"/);
  const yearLink=extract(picker,'View classes');
  const classLink=extract(await f.academics(yearLink.query),'Open recorded class roster');
  assert.deepEqual(classLink,{path:academics,query:{year:year.id,class:classroom.id,placement:next.query.placement}});
  const recorded=await f.academics(classLink.query);
  assert.match(recorded,/already placed in Grade 5 · Section A/);
  assert.doesNotMatch(recorded,/data-kind="placement"/);
  assert.deepEqual(f.prepared,[]);
  assert.ok(f.calls.every(({method})=>method==='GET'));
  assert.ok(!f.paths().includes(students));
  const differentSession=fixture({permissions:admissionGrants,token:'synthetic other registrar'});
  await assert.rejects(differentSession.academics(next.query),denied);
  assert.deepEqual(differentSession.paths(),[member]);
});
test('unconfirmed enrollment, wrong case, and permissions never produce a placement link',async()=>{
  for(const options of [{enrollmentStatus:404},{caseOutcome:'OPEN'},
    ...['students.read','academics.manage','academics.read'].map(grant=>({permissions:admissionGrants.filter(role=>role!==grant)}))]){
    const f=fixture({permissions:admissionGrants,...options});
    const html=await f.admission();
    assert.doesNotMatch(html,/Continue to class placement|[?&]placement=/);
    assert.ok(!f.paths().includes(placements));
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
  const role=fixture({permissions:admissionGrants.filter(key=>key!=='admissions.read')});
  await assert.rejects(role.admission(),denied);
  assert.deepEqual(role.paths(),[member]);
  const mismatched=fixture({permissions:admissionGrants,receiptCase:id(81)});
  await assert.rejects(mismatched.admission(),/Unexpected enrollment/);
  const unavailable=fixture({permissions:admissionGrants,caseStatus:403});
  await assert.rejects(unavailable.admission(),denied);
  assert.deepEqual(unavailable.paths(),[member,caseApi]);
});


test('admission placement returns to the exact authorized originating case and its case queue page',async()=>{
  const admissions=directory+'/admissions', path=admissions+'/'+admission.id, caseListAfter=id(88);
  const f=fixture({permissions:admissionGrants});
  const source=await f.admission({caseListAfter});
  const next=extract(source,'Continue to class placement');
  assert.equal(next.path,academics);
  assert.deepEqual(Object.keys(next.query),['placement']);
  for(const value of [admission.id,caseListAfter,admission.reference,student.id]){
    assert.ok(!next.query.placement.includes(value));
  }
  const picker=await f.academics(next.query);
  const selectedYear=await f.academics(extract(picker,'View classes').query);
  const selectedClass=await f.academics(extract(selectedYear,'Choose class for placement').query);
  const exact={path,query:{caseListAfter}};
  for(const page of [picker,selectedYear,selectedClass]){
    assert.deepEqual(extract(page,'Back to this admission case'),exact);
    assert.deepEqual(extract(page,'Back to this student record'),{path:profile,query:{}});
    assert.match(page,/<a[^>]+data-prefetch="off">Back to this admission case<[/]a>/);
  }
  assert.equal(f.paths().filter((api)=>api===caseApi).length,1);
  assert.equal(f.paths().filter((api)=>api===caseApi+'/enrollment').length,1);
  assert.ok(f.calls.every(({method})=>method==='GET'));
  assert.ok(f.prepared[0]?.placement);
  const review=await jwtDecrypt(f.prepared[0].placement!,secret);
  assert.ok(!Object.hasOwn(review.payload,'admissionReturn'));
  assert.deepEqual(review.payload.target,{year:year.id,classId:classroom.id});

  const reopened=await f.admission(exact.query);
  assert.deepEqual(extract(reopened,'Admissions'),{path:admissions,query:{after:caseListAfter}});
  assert.equal(f.paths().filter((api)=>api===caseApi).length,2);
});

test('the origin link is absent from other placement entries or after admission authority is removed',async()=>{
  const f=fixture({permissions:admissionGrants});
  const {query}=extract(await f.admission({caseListAfter:['bad',id(88)]}),'Continue to class placement');
  assert.deepEqual(extract(await f.academics(query),'Back to this admission case'),
    {path:directory+'/admissions/'+admission.id,query:{}});
  const fromStudent=extract(await f.student(),'Place this student');
  assert.doesNotMatch(await f.academics(fromStudent.query),/Back to this admission case/);

  const removed=fixture({permissions:admissionGrants.filter(value=>value!=='admissions.read')});
  const picker=await removed.academics(query);
  assert.match(picker,/Back to this student record/);
  assert.doesNotMatch(picker,/Back to this admission case|\/admissions\//);
  assert.deepEqual(removed.paths(),[member,detail,years]);
  await assert.rejects(removed.admission(),denied);
  assert.ok(!removed.paths().includes(caseApi));
});


test('a lost acknowledgement after exact placement keeps the enrolled learner’s safe registrar continuation',async()=>{
  const f=fixture({permissions:admissionGrants,writeStatus:503,commitOnPut:true});
  const caseListAfter=id(88);
  const link=extract(await f.admission({caseListAfter}),'Continue to class placement');
  const selection={...link.query,year:year.id,class:classroom.id};
  assert.match(await f.academics(selection),/data-kind="placement" data-exact="true"/);
  const confirm=f.prepared.at(-1);
  assert.ok(confirm?.placement);
  const initial=f.renderPlacementForm(confirm);
  const fields=new FormData();fields.set('studentId',student.id);
  const uncertain=await initial.action({kind:'idle'},fields);
  assert.equal(uncertain.kind,'unconfirmed');
  assert.match(uncertain.message??'',/Check the existing placement/);
  const locked=f.renderPlacementForm(confirm,uncertain);
  assert.ok(locked.prevented);
  assert.match(locked.html,/<fieldset[^>]+disabled=""/);
  assert.match(locked.html,/<button[^>]+disabled=""[^>]+type="submit"/);
  assert.match(locked.html,/Check placement/);
  assert.equal(await initial.action(uncertain,fields),uncertain);
  assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
  assert.deepEqual(f.revalidated,[]);
  assert.equal(locked.reloadCount(),0);
  locked.reload?.();
  assert.equal(locked.reloadCount(),1);
  const readback=await f.academics(selection);
  assert.match(readback,/Placement already recorded/);
  assert.match(readback,/Grade 5 · Section A/);
  assert.doesNotMatch(readback,/data-kind="placement"/);
  assert.deepEqual(extract(readback,'Back to this admission case'),{path:directory+'/admissions/'+admission.id,query:{caseListAfter}});
  assert.ok(!f.paths().includes(students));
  assert.equal(f.calls.filter(({method})=>method==='PUT').length,1);
});

test('the first reviewed placement reaches the exact initially unmarked attendance row only after an explicit date',async()=>{
  const existingPlacements:Array<ReturnType<typeof placed>>=[];
  const attendanceGrants=['academics.read','students.read','attendance.read'];
  const f=fixture({permissions:[...admissionGrants,'attendance.read',correctionGrant],existingPlacements,commitOnPut:true,
    unmarkedAttendanceTarget:true,correctionHandoff:{canRequest:true}});
  const caseListAfter=id(88);
  const handoff=extract(await f.admission({caseListAfter}),'Continue to class placement');
  const picker=await f.academics(handoff.query);
  const selectedYear=extract(picker,'View classes');
  const selectedRoom=extract(await f.academics(selectedYear.query),'Choose class for placement');
  const review=await f.academics(selectedRoom.query);
  assert.match(review,/data-kind="placement" data-exact="true"/);
  assert.deepEqual(fromClass(review),{path:attendance,query:attendanceScope});
  assert.deepEqual(existingPlacements,[]);
  const form=f.prepared.at(-1);
  assert.ok(form?.placement);
  const action=f.renderPlacementForm(form);
  const fields=new FormData();fields.set('studentId',student.id);
  const saved=await action.action({kind:'idle'},fields);
  assert.equal(saved.kind,'success');
  assert.deepEqual(existingPlacements,[placed()]);
  const confirmed=f.renderPlacementForm(form,saved);
  assert.ok(confirmed.prevented);
  assert.ok(confirmed.reload);
  assert.equal(await action.action(saved,fields),saved);
  confirmed.reload();

  const readback=await f.academics(selectedRoom.query);
  assert.match(readback,/Placement already recorded/);
  assert.doesNotMatch(readback,/data-kind="placement"/);
  assert.deepEqual(extract(readback,'Back to this admission case'),
    {path:directory+'/admissions/'+admission.id,query:{caseListAfter}});
  const authorized=fromClass(readback);
  const {fromPlacement,...scope}=authorized.query;
  assert.deepEqual({path:authorized.path,query:scope},{path:attendance,query:attendanceScope});
  assert.ok(fromPlacement&&!fromPlacement.includes(student.id));
  const attendanceReads=()=>f.calls.filter(({path})=>path.includes('/attendance/'));
  const datePicker=await f.attendance(authorized.query);
  assert.match(datePicker,/name="fromPlacement"/);
  assert.doesNotMatch(datePicker,/S-ENROLLED|Jump to student from placement|Attendance for <time/);
  await f.attendance({...authorized.query,date:'2027-01-01'});
  assert.deepEqual(attendanceReads(),[]);

  const dateQuery={...authorized.query,date:attendanceDay};
  const first=await f.attendance(dateQuery);
  const exactRow=first.match(/<li id="student-from-placement" tabindex="-1">([\s\S]*?)<[/]li>/)?.[1];
  assert.ok(exactRow);
  assert.match(exactRow,/Synthetic enrolled learner/);
  assert.match(exactRow,/S-ENROLLED/);
  assert.match(exactRow,/Not marked/);
  assert.doesNotMatch(first,/Open correction for this recorded mark|Next roster page/);
  const rosterRead={path:classes+'/'+classroom.id+'/attendance/'+attendanceDay+'/roster',
    query:{after:'',limit:'25'},method:'GET',body:undefined};
  assert.deepEqual(attendanceReads(),[rosterRead,{path:correctionsApi+'/capabilities',query:{},method:'GET',body:undefined}]);

  const viewer=fixture({token:'synthetic-independent-attendance-reader',permissions:attendanceGrants,
    existingPlacements,unmarkedAttendanceTarget:true});
  const ordinary=await viewer.attendance(dateQuery);
  assert.match(ordinary,/Synthetic enrolled learner[\s\S]*?Not marked/);
  assert.doesNotMatch(ordinary,/student-from-placement|Jump to student from placement|Open correction for this recorded mark/);
  assert.deepEqual(viewer.calls.filter(({path})=>path.includes('/attendance/')),[rosterRead]);
  assert.ok(viewer.calls.every(({method})=>method==='GET'));
  const unauthorized=fixture({token:'synthetic-reader-without-attendance',permissions:['academics.read','students.read'],
    existingPlacements,unmarkedAttendanceTarget:true});
  await assert.rejects(unauthorized.attendance(dateQuery),denied);
  assert.deepEqual(unauthorized.paths(),[member]);
  assert.deepEqual(f.calls.filter(({method})=>method!=='GET'),[
    {path:apply,query:{},method:'PUT',body:JSON.stringify({classId:classroom.id})},
  ]);
});

test('exact conflicts and success offer placement readback, but generic placement has no new lock',async()=>{
  const f=fixture();
  const status:AcademicState[]=[{kind:'conflict'},{kind:'success'},{kind:'error'}];
  for(const state of status){
    const actual=f.renderPlacementForm({...expectedChange,placement:'synthetic-exact-ticket'},state);
    assert.equal(actual.prevented,state.kind!=='error');
    assert.equal(Boolean(actual.reload),state.kind!=='error');
    const generic=f.renderPlacementForm(expectedChange,state);
    assert.equal(generic.prevented,false);
    assert.equal(generic.reload,undefined);
  }
});


test('confirmed enrollment can open the actual recorded class attendance directly from the exact year',async()=>{
  const f=fixture({permissions:[...admissionGrants,'attendance.read'],existingPlacements:[placed(assignedElsewhere)],
    classOptions:[classroom,assignedElsewhere]});
  const selected=extract(await f.admission({caseListAfter:id(88)}),'Continue to class placement');
  const yearUrl=extract(await f.academics(selected.query),'View classes');
  const html=await f.academics(yearUrl.query);
  assert.match(html,/Recorded class for this year/);
  assert.match(html,/Grade 5 · Section B/);
  assert.deepEqual(extract(html,'Open recorded class roster'),{path:academics,query:{
    year:year.id,class:assignedElsewhere.id,placement:selected.query.placement,
  }});
  const continuation=extract(html,'Open recorded class attendance');
  assert.equal(continuation.path,attendance);
  const {fromPlacement,...scope}=continuation.query;
  assert.deepEqual(scope,{year:year.id,class:assignedElsewhere.id});
  assert.ok(fromPlacement);
  assert.ok(!fromPlacement.includes(student.id) && !fromPlacement.includes(admission.id));
  assert.equal(f.paths().filter(path=>path===placements).length,1);
  assert.ok(!f.paths().includes(roster));
  assert.ok(!f.paths().some(path=>path.includes('/attendance/')));
  const datePicker=await f.attendance(continuation.query);
  assert.match(datePicker,/name="fromPlacement"/);
  assert.deepEqual(extract(datePicker,'Grade 5 · B'),{path:academics,query:{
    year:year.id,class:assignedElsewhere.id,placement:selected.query.placement,
  }});
  const dated=await f.attendance({...continuation.query,date:attendanceDay});
  assert.match(dated,new RegExp('Attendance for <time[^>]*>'+attendanceDay));
  assert.ok(f.paths().includes(classes+'/'+assignedElsewhere.id+'/attendance/'+attendanceDay+'/roster'));
  assert.ok(!f.paths().includes(classes+'/'+classroom.id+'/attendance/'+attendanceDay+'/roster'));
  assert.ok(f.calls.every(({method})=>method==='GET'));
});

test('an already-placed admission opens classroom rosters without offering a second placement in that year',async()=>{
  const f=fixture({permissions:[...admissionGrants,'attendance.read'],existingPlacements:[placed(assignedElsewhere)],
    classOptions:[classroom,assignedElsewhere]});
  const caseListAfter=id(89);
  const entry=extract(await f.admission({caseListAfter}),'Continue to class placement');
  const yearLink=extract(await f.academics(entry.query),'View classes');
  const yearPage=await f.academics(yearLink.query);
  assert.doesNotMatch(yearPage,/Choose class for placement|Choose an existing academic year and class|Placing:/);
  const another=extract(yearPage,'View roster');
  assert.deepEqual(another,{path:academics,query:{year:year.id,class:classroom.id,placement:entry.query.placement}});
  const unrelated=await f.academics(another.query);
  assert.match(unrelated,/This is not the student’s recorded class/);
  assert.doesNotMatch(unrelated,/Placing:|data-kind="placement"|name="studentId"/);
  assert.deepEqual(extract(unrelated,'Class attendance for Grade 5 · Section A'),{
    path:attendance,query:{year:year.id,class:classroom.id},
  });
  const actual=extract(unrelated,'Open the recorded class roster');
  assert.deepEqual(actual,{path:academics,query:{year:year.id,class:assignedElsewhere.id,placement:entry.query.placement}});
  const recorded=await f.academics(actual.query);
  assert.doesNotMatch(recorded,/not the student’s recorded class|Placing:|data-kind="placement"|name="studentId"/);
  const continuation=extract(recorded,'Class attendance');
  assert.equal(continuation.path,attendance);
  const {fromPlacement,...scope}=continuation.query;
  assert.deepEqual(scope,{year:year.id,class:assignedElsewhere.id});
  assert.ok(fromPlacement);
  assert.ok(!fromPlacement.includes(student.id));
  assert.deepEqual(extract(recorded,'Back to this admission case'),{path:directory+'/admissions/'+admission.id,query:{caseListAfter}});
  assert.deepEqual(f.paths().filter((path)=>path.endsWith('/students')&&path.startsWith(classes)),
    [classes+'/'+classroom.id+'/students',classes+'/'+assignedElsewhere.id+'/students']);
  assert.ok(f.calls.every(({method})=>method==='GET'));
  assert.ok(!f.paths().includes(apply));
});

test('wrong-year, unavailable and unauthorized placement contexts never suggest a guessed attendance link',async()=>{
  const placement=await exactPlacement(),query={year:year.id,placement};
  const generic=fixture({existingPlacements:[placed()]});
  const ordinary=await generic.academics({year:year.id});
  assert.doesNotMatch(ordinary,/Recorded class for this year|Open recorded class attendance/);
  assert.ok(!generic.paths().includes(placements));
  const unplaced=await fixture({existingPlacements:[{...placed(),yearId:id(77)}]}).academics(query);
  assert.doesNotMatch(unplaced,/Recorded class for this year|Open recorded class attendance/);
  const beyondList=await fixture({existingPlacements:[placed(assignedElsewhere)]}).academics(query);
  assert.match(beyondList,/The recorded class is not in the available class list/);
  assert.doesNotMatch(beyondList,/Open recorded class roster|Open recorded class attendance/);
  for(const placementStatus of [503,new DOMException('Private deadline','TimeoutError')]){
    const unavailable=await fixture({placementStatus}).academics(query);
    assert.match(unavailable,/The recorded class could not be verified for this year/);
    assert.doesNotMatch(unavailable,/Open recorded class roster|Open recorded class attendance|Private deadline/);
  }
  const noAttendance=await fixture({permissions:admissionGrants,existingPlacements:[placed()]}).academics(query);
  assert.match(noAttendance,/Open recorded class roster/);
  assert.doesNotMatch(noAttendance,/Open recorded class attendance/);
  for(const placementStatus of [401,403,404]){
    await assert.rejects(fixture({placementStatus}).academics(query),denied);
  }
});


test('enrollment-to-student-record preserves the exact admission history page and explicit academic year choice',async()=>{
  const caseListAfter=id(84),revisionAfter='23',f=fixture({
    permissions:admissionGrants,existingPlacements:[placed()],caseRevision:60,stageEventCount:61,
  });
  const original={caseListAfter,revisionAfter};
  const casePage=await f.admission(original);
  assert.ok(casePage.includes(stageTime(24)));
  assert.ok(!casePage.includes(stageTime(23)));
  const direct=extract(casePage,'Continue to class placement');
  const viaRecord=extract(casePage,'S-ENROLLED');
  assert.deepEqual(viaRecord,{path:profile,query:direct.query});
  assert.match(casePage,/<a[^>]+data-prefetch="off">S-ENROLLED<[/]a>/);
  for(const value of [admission.id,caseListAfter,student.id,student.studentNumber]){
    assert.ok(!viaRecord.query.placement.includes(value));
  }

  const studentPage=await f.student(viaRecord.query);
  assert.match(studentPage,/Synthetic enrolled learner/);
  const restored=extract(studentPage,'Place this student');
  assert.deepEqual(restored,direct);
  const back={path:directory+'/admissions/'+admission.id,query:original};
  assert.deepEqual(extract(studentPage,'Back to this admission case'),back);
  assert.equal(f.paths().filter(path=>path===caseApi).length,1);
  assert.equal(f.paths().filter(path=>path===detail).length,1);
  const chooseYear=extract(await f.academics(restored.query),'View classes');
  assert.deepEqual(chooseYear.query,{year:year.id,placement:direct.query.placement});
  const schoolYear=await f.academics(chooseYear.query);
  assert.match(schoolYear,/Recorded class for this year/);
  assert.deepEqual(extract(schoolYear,'Back to this admission case'),back);
  const reopened=await f.admission(back.query);
  assert.ok(reopened.includes(stageTime(24)));
  assert.ok(!reopened.includes(stageTime(23)));
  assert.deepEqual(f.calls.filter(({path})=>path===caseApi+'/history').map(({query})=>query),[
    {limit:'25',after:revisionAfter},{limit:'25',after:revisionAfter},
  ]);
  assert.ok(f.calls.every(({method})=>method==='GET'));
});

test('stale, duplicate, wrong-student or no-longer-authorized origin cannot transfer to a student record',async()=>{
  const source=fixture({permissions:admissionGrants});
  const valid=extract(await source.admission(),'Continue to class placement').query.placement;
  await source.academics({placement:valid,year:year.id,class:classroom.id});
  const targeted=source.prepared.at(-1)?.placement;
  assert.ok(targeted);
  const expired=await expiredEntry('eduverse-academic-placement-entry',{
    school:school.id,student:student.id,binding:hashed,admissionReturn:{caseId:admission.id},
  });
  const another=fixture({permissions:admissionGrants,enrolledStudentId:other.id});
  const wrongStudent=extract(await another.admission(),'Continue to class placement').query.placement;
  for(const [f,query] of [
    [fixture({permissions:admissionGrants}),{placement:['garbage',valid]}],
    [fixture({permissions:admissionGrants}),{placement:wrongStudent}],
    [fixture({permissions:admissionGrants}),{placement:targeted}],
    [fixture({permissions:admissionGrants}),{placement:expired}],
    [fixture({permissions:admissionGrants,token:'synthetic-other-session'}),{placement:valid}],
    [fixture({permissions:admissionGrants.filter(grant=>grant!=='admissions.read')}),{placement:valid}],
    [fixture({permissions:admissionGrants}),{placement:'ordinary-invalid-input'}],
  ] as const){
    const ordinary=await f.student(query as Query);
    assert.match(ordinary,/Synthetic enrolled learner/);
    assert.doesNotMatch(ordinary,/Back to this admission case/);
    const generic=extract(ordinary,'Place this student');
    assert.notEqual(generic.query.placement,valid);
    assert.notEqual(generic.query.placement,wrongStudent);
    assert.doesNotMatch(await f.academics(generic.query),/Back to this admission case/);
  }
  const noPlacement=fixture({permissions:['admissions.read','students.read']});
  const readOnly=await noPlacement.student({placement:valid});
  assert.doesNotMatch(readOnly,/Back to this admission case|Place this student/);
  const originalCase=await noPlacement.admission();
  assert.deepEqual(extract(originalCase,'S-ENROLLED'),{path:profile,query:{}});
});


test('dated attendance jumps only to the exact newly placed student once their verified roster page is visible',async()=>{
  const f=fixture({permissions:[...admissionGrants,'attendance.read'],existingPlacements:[placed()],attendancePagingTarget:true});
  const placement=extract(await f.admission(),'Continue to class placement');
  const selected=await f.academics({...placement.query,...attendanceScope});
  const joined=fromClass(selected);
  assert.ok(joined.query.fromPlacement);
  const chooseDate=await f.attendance(joined.query);
  assert.doesNotMatch(chooseDate,/student from placement|S-ENROLLED/);
  const first=await f.attendance({...joined.query,date:attendanceDay});
  assert.match(first,/The student from placement is not on this roster page/);
  assert.doesNotMatch(first,/id="student-from-placement"|Jump to student from placement|S-ENROLLED/);
  const next=extract(first,'Next roster page');
  assert.equal(next.query.fromPlacement,joined.query.fromPlacement);
  const found=await f.attendance(next.query);
  assert.ok(found.includes('href="#student-from-placement">Jump to student from placement'));
  const row=found.match(/<li id="student-from-placement" tabindex="-1">([\s\S]*?)<[/]li>/)?.[1];
  assert.ok(row);
  assert.match(row,/Synthetic enrolled learner/);
  assert.match(row,/S-ENROLLED/);
  assert.match(row,/Present/);
  assert.doesNotMatch(found,/not on this roster page/);
  assert.deepEqual(backToClass(found),{path:academics,query:{...attendanceScope,placement:placement.query.placement}});
  const reads=f.calls.filter(({path})=>path.endsWith('/attendance/'+attendanceDay+'/roster'));
  assert.equal(reads.length,2);
  assert.deepEqual(reads.map(({query})=>query),[{after:'',limit:'25'},{after:attendanceRows[23].studentNumber,limit:'25'}]);
  assert.ok(f.calls.every(({method})=>method==='GET'));
});


test('dated placement attendance opens only the exact authorized recorded correction without a preparatory read',async()=>{
  const grants=[...admissionGrants,'attendance.read',correctionGrant];
  const place=await exactPlacement();
  const f=fixture({permissions:grants,existingPlacements:[placed()],attendancePagingTarget:true,correctionHandoff:{}});
  const source=fromClass(await f.academics({...attendanceScope,placement:place}));
  const first=await f.attendance({...source.query,date:attendanceDay});
  assert.doesNotMatch(first,/Open correction for this recorded mark/);
  const next=extract(first,'Next roster page');
  f.calls.length=0;
  const found=await f.attendance(next.query);
  const exact=extract(found,'Open correction for this recorded mark');
  assert.deepEqual(exact,{path:attendance+'/corrections',query:{...attendanceScope,date:attendanceDay,
    markAfter:id(1),student:student.id}});
  assert.deepEqual(f.paths(),[member,years,classes,classes+'/'+classroom.id+'/attendance/'+attendanceDay+'/roster',correctionsApi+'/capabilities']);
  f.calls.length=0;
  const review=await f.corrections(exact.query);
  assert.match(review,RegExp('data-synthetic-correction="'+student.id+'" data-revision="2"'));
  assert.match(review,/Synthetic enrolled learner · Recorded as Late · Revision 2/);
  assert.doesNotMatch(review,/Synthetic other learner|data-revision="6"/);
  assert.deepEqual(f.paths(),[member,correctionsApi+'/capabilities',correctionsApi,sourceMarksApi]);
  assert.deepEqual(f.calls.at(-1)?.query,{limit:'21',after:id(1)});
  assert.ok(f.calls.every(({method,body})=>method==='GET'&&body===undefined));
  for(const source of ['neighbor','denied'] as const){
    const unavailable=fixture({permissions:grants,correctionHandoff:{source}});
    await assert.rejects(unavailable.corrections(exact.query),denied);
    assert.ok(unavailable.calls.every(({method})=>method==='GET'));
  }
  for(const [permissions,canRequest] of [
    [grants.filter(g=>g!==correctionGrant).concat('attendance.corrections.decide'),true],
    [grants,false],
  ] as const){
    const reader=fixture({permissions,existingPlacements:[placed()],attendancePagingTarget:true,correctionHandoff:{canRequest}});
    const dated=await reader.attendance(next.query);
    assert.doesNotMatch(dated,/Open correction for this recorded mark/);
    assert.match(dated,/Attendance corrections/);
  }
  const noHandoff=await f.attendance({year:year.id,class:classroom.id,date:attendanceDay,after:attendanceRows[23].studentNumber});
  assert.doesNotMatch(noHandoff,/Open correction for this recorded mark/);
});

const placedAttendanceRow={studentId:student.id,studentNumber:student.studentNumber,displayName:student.displayName,
  status:'PRESENT',revision:1};
for(const [reason,failure] of [
  ['503',503],['timeout',new DOMException('Synthetic private timeout','TimeoutError')],
  ['queued empty roster',Response.json([],{status:202})],
  ['partial exact learner',Response.json([placedAttendanceRow],{status:206})],
  ['range-marked exact learner',Response.json([placedAttendanceRow],{headers:{'Content-Range':'items 0-0/2'}})],
  ['wrong-media exact learner',Response.json([placedAttendanceRow],{headers:{'Content-Type':'text/plain'}})],
] as const){
  test('an unverified roster read ('+reason+') keeps the admitted learner’s selected date, roster page and verified class return',async()=>{
    let decoded=false;
    if(failure instanceof Response){
      const parse=failure.json.bind(failure);
      failure.json=async()=>{decoded=true;return parse();};
    }
    const after=attendanceRows[23].studentNumber;
    const rosterApi=classes+'/'+classroom.id+'/attendance/'+attendanceDay+'/roster';
    const expectedReads=[member,years,classes,rosterApi];
    const f=fixture({permissions:[...admissionGrants,'attendance.read'],existingPlacements:[placed()],
      attendancePagingTarget:true,attendanceRosterFailures:[failure]});
    const placement=extract(await f.admission(),'Continue to class placement');
    const joined=fromClass(await f.academics({...placement.query,...attendanceScope}));
    const query={...joined.query,date:attendanceDay,after};
    const before=f.calls.length;
    const unavailable=await f.attendance(query);
    assert.match(unavailable,/Attendance roster could not be verified/);
    assert.equal(decoded,false);
    assert.doesNotMatch(unavailable,/Synthetic private|Synthetic enrolled learner|S-ENROLLED|Jump to student from placement|Batch attendance|Attendance corrections|No students are listed|Mark attendance for/);
    assert.deepEqual(extract(unavailable,'Reload attendance'),{path:attendance,query});
    assert.deepEqual(backToClass(unavailable),{path:academics,query:{...attendanceScope,placement:placement.query.placement}});
    assert.deepEqual(f.paths().slice(before),expectedReads);
    assert.deepEqual(f.calls.at(-1)?.query,{after,limit:'25'});

    const retry=extract(unavailable,'Reload attendance');
    const recovered=await f.attendance(retry.query);
    assert.match(recovered,/Attendance for <time[^>]+>2026-11-27/);
    assert.match(recovered,/id="student-from-placement"[\s\S]*?S-ENROLLED/);
    assert.doesNotMatch(recovered,/Attendance roster could not be verified/);
    assert.deepEqual(f.paths().slice(before),[...expectedReads,...expectedReads]);
    assert.deepEqual(f.calls.at(-1)?.query,{after,limit:'25'});
    assert.ok(f.calls.every(({method,body})=>method==='GET'&&body===undefined));
  });
}

test('temporary roster recovery requires the verified placement return and does not handle denials',async()=>{
  const source=fixture({permissions:[...admissionGrants,'attendance.read'],existingPlacements:[placed()]});
  const placement=extract(await source.admission(),'Continue to class placement');
  const joined=fromClass(await source.academics({...placement.query,...attendanceScope}));
  const query={...joined.query,date:attendanceDay,after:attendanceRows[23].studentNumber};
  const rosterApi=classes+'/'+classroom.id+'/attendance/'+attendanceDay+'/roster';
  for(const failure of [401,403,404,429,new TypeError('Unexpected synthetic error')]){
    const f=fixture({permissions:[...admissionGrants,'attendance.read'],attendanceRosterFailures:[failure]});
    await assert.rejects(f.attendance(query),failure instanceof Error?failure:
      failure===429?{status:429}:denied);
    assert.deepEqual(f.paths(),[member,years,classes,rosterApi]);
  }
  for(const [entry,session] of [[query,'synthetic-new-session'],[{...query,fromPlacement:'invalid-return'},originalToken],
    [{...query,fromPlacement:undefined},originalToken]] as const){
    const inaccessible=fixture({permissions:[...admissionGrants,'attendance.read'],token:session,attendanceRosterFailures:[503]});
    await assert.rejects(inaccessible.attendance(entry),{status:503});
    assert.deepEqual(inaccessible.paths(),[member,years,classes,rosterApi]);
  }
});

test('an authorized ordinary roster or another class never gets the placement identity shortcut',async()=>{
  const f=fixture({existingPlacements:[placed()],classOptions:[classroom,assignedElsewhere],attendancePagingTarget:true});
  const placement=await exactPlacement();
  const valid=fromClass(await f.academics({...attendanceScope,placement})).query.fromPlacement;
  assert.ok(valid);
  const after=attendanceRows[23].studentNumber;
  for(const query of [
    {...attendanceScope,date:attendanceDay,after},
    {year:year.id,class:assignedElsewhere.id,date:attendanceDay,after,fromPlacement:valid},
  ]){
    const page=await f.attendance(query);
    assert.match(page,/Synthetic enrolled learner/);
    assert.doesNotMatch(page,/student-from-placement|Jump to student from placement|not on this roster page/);
  }
});


test('in class setup either pager can move or reset independently while preserving the other visible page',async()=>{
  const f=fixture({academicPaging:true});
  const scope={year:year.id,class:classroom.id};
  const cursor={after:'ROSTER-024',studentAfter:'OPTION-024'};
  const page=await f.academics({...scope,...cursor});
  assert.match(page,/ROSTER-025/);
  assert.match(page,/OPTION-025/);
  for(const [label,query,visibleRoster,visibleCandidate] of [
    ['Next roster page',{...scope,after:'ROSTER-048',studentAfter:'OPTION-024'},'ROSTER-049','OPTION-025'],
    ['First roster page',{...scope,studentAfter:'OPTION-024'},'ROSTER-001','OPTION-025'],
    ['Next student options',{...scope,after:'ROSTER-024',studentAfter:'OPTION-048'},'ROSTER-025','OPTION-049'],
    ['First student options',{...scope,after:'ROSTER-024'},'ROSTER-025','OPTION-001'],
  ] as const){
    const link=extract(page,label);
    const rosterAfter=link.query.after??'', candidateAfter=link.query.studentAfter??'';
    assert.deepEqual(link,{path:academics,query});
    const before=f.calls.length;
    const next=await f.academics(link.query);
    assert.ok(next.includes(visibleRoster));
    assert.ok(next.includes(visibleCandidate));
    assert.deepEqual(f.calls.slice(before).filter(({path})=>path===roster||path===students),[
      {path:roster,query:{after:rosterAfter,limit:'25'},method:'GET',body:undefined},
      {path:students,query:{after:candidateAfter,limit:'25'},method:'GET',body:undefined},
    ]);
  }
  assert.ok(f.calls.every(({method})=>method==='GET'));
  assert.deepEqual(f.revalidated,[]);
});

test('class setup never relays candidate paging to a read-only registrar or exact enrolled placement',async()=>{
  const scope={year:year.id,class:classroom.id};
  const cursors={after:'ROSTER-024',studentAfter:'OPTION-024'};
  const readOnly=fixture({academicPaging:true,permissions:['academics.read','students.read']});
  const page=await readOnly.academics({...scope,...cursors});
  assert.deepEqual(extract(page,'Next roster page'),{path:academics,query:{...scope,after:'ROSTER-048'}});
  assert.deepEqual(extract(page,'First roster page'),{path:academics,query:scope});
  assert.doesNotMatch(page,/Placement candidate pages|studentAfter=/);
  assert.ok(!readOnly.paths().includes(students));
  const placement=await exactPlacement(),exact=fixture({academicPaging:true});
  await assert.rejects(exact.academics({...scope,placement,...cursors}),denied);
  assert.deepEqual(exact.calls,[]);
  const selected=await exact.academics({...scope,placement,after:cursors.after});
  assert.deepEqual(extract(selected,'Next roster page'),{path:academics,query:{...scope,placement,after:'ROSTER-048'}});
  assert.doesNotMatch(selected,/Placement candidate pages|studentAfter=/);
  assert.ok(!exact.paths().includes(students));
});

const provenanceGrants=[...admissionGrants,'placement_provenance.read'];

function selectPlacementEvidence(html:string,name:string){
  const row=Array.from(html.matchAll(/<tr>.*?<[/]tr>/g)).find(([markup])=>markup.includes(name))?.[0];
  assert.ok(row);
  return extract(row,'View placement provenance');
}

test('only the admitted learner’s exact recorded placement evidence returns to the originating case and cursor',async()=>{
  const f=fixture({permissions:provenanceGrants,existingPlacements:[placed()],provenanceRoster:true});
  const caseListAfter=id(91),revisionAfter='0',casePath=directory+'/admissions/'+admission.id;
  const origin=extract(await f.admission({caseListAfter,revisionAfter}),'Continue to class placement');
  const scope={year:year.id,class:classroom.id};
  const classView=await f.academics({...origin.query,...scope});
  for(const learner of [other,student]){
    const selected=selectPlacementEvidence(classView,learner.displayName);
    assert.deepEqual(Object.keys(selected.query),['selection']);
    assert.ok(!selected.query.selection.includes(origin.query.placement));
    assert.ok(!selected.query.selection.includes(admission.id));
    const reads=f.calls.length;
    const evidence=await f.provenance(selected.query);
    assert.match(evidence,/Recorded evidence/);
    assert.deepEqual(extract(evidence,'Back to selected class'),{path:academics,query:scope});
    assert.doesNotMatch(evidence,/placement=|Synthetic enrolled learner|S-ENROLLED/);
    assert.deepEqual(f.calls.slice(reads).map(({path})=>path),[member,provenanceApi(learner.id)]);
    if(learner===other)assert.doesNotMatch(evidence,/Back to this admission case/);
    else{
      const back=extract(evidence,'Back to this admission case');
      assert.deepEqual(back,{path:casePath,query:{caseListAfter,revisionAfter}});
      assert.match(await f.admission(back.query),/Synthetic admitted applicant/);
      const revoked=fixture({permissions:provenanceGrants.filter(key=>key!=='admissions.read'),provenanceRoster:true});
      assert.doesNotMatch(await revoked.provenance(selected.query),/Back to this admission case/);
      assert.deepEqual(revoked.paths(),[member,provenanceApi(student.id)]);
      await assert.rejects(revoked.admission(back.query),denied);
      assert.ok(!revoked.paths().includes(caseApi));
      const missingProvenance=fixture({permissions:admissionGrants,provenanceRoster:true});
      await assert.rejects(missingProvenance.provenance(selected.query),denied);
      assert.deepEqual(missingProvenance.paths(),[member]);
      const otherSession=fixture({permissions:provenanceGrants,provenanceRoster:true,token:'different synthetic registrar'});
      await assert.rejects(otherSession.provenance(selected.query),denied);
      assert.deepEqual(otherSession.paths(),[member]);
    }
  }
  assert.ok(f.calls.every(({method})=>method==='GET'));
});

test('a generic, unplaced or different-class academic entry never attaches an admission origin to provenance',async()=>{
  const permissions=provenanceGrants;
  const mint=fixture({permissions});
  const admissionEntry=extract(await mint.admission(),'Continue to class placement').query;
  const privateEntry=extract(await mint.student(),'Place this student').query;
  for(const [entry,existingPlacements] of [
    [{},[placed()]], [privateEntry,[placed()]], [admissionEntry,[]], [admissionEntry,[placed(assignedElsewhere)]],
  ] as const){
    const f=fixture({permissions,existingPlacements:[...existingPlacements],provenanceRoster:true,classOptions:[classroom,assignedElsewhere]});
    const classView=await f.academics({...entry,year:year.id,class:classroom.id});
    const item=selectPlacementEvidence(classView,student.displayName);
    assert.doesNotMatch(await f.provenance(item.query),/Back to this admission case/);
  }
});

const recentHistoryLabel='Jump to recent stage changes';

test('an exact long case can jump from old events to current stage history without losing the case-list cursor',async()=>{
  const caseListAfter=id(97),f=fixture({permissions:['admissions.read'],stageEventCount:61,caseRevision:60});
  const first=await f.admission({caseListAfter});
  assert.match(first,new RegExp(stageTime(0)));
  assert.ok(!first.includes(stageTime(60)));
  assert.deepEqual(extract(first,'Next history page').query,{caseListAfter,revisionAfter:'23'});
  const recent=extract(first,recentHistoryLabel);
  assert.deepEqual(recent,{path:directory+'/admissions/'+admission.id,query:{caseListAfter,revisionAfter:'36'}});
  const tail=await f.admission(recent.query);
  assert.ok(tail.includes(stageTime(37)));
  assert.ok(tail.includes(stageTime(60)));
  assert.ok(!tail.includes(stageTime(36)));
  assert.doesNotMatch(tail,/Next history page|Jump to recent stage changes/);
  assert.deepEqual(extract(tail,'First history page').query,{caseListAfter});
  assert.deepEqual(f.calls.filter(({path})=>path===caseApi+'/history').map(({query,method})=>({query,method})),[
    {query:{limit:'25',after:'-1'},method:'GET'}, {query:{limit:'25',after:'36'},method:'GET'},
  ]);
  assert.ok(f.calls.every(({method})=>method==='GET'));
});

test('short or out-of-range history and a race never offer a premature recent shortcut',async()=>{
  const grants=['admissions.read'],caseListAfter=id(97);
  const short=fixture({permissions:grants,stageEventCount:24,caseRevision:23});
  assert.doesNotMatch(await short.admission({caseListAfter}),/Jump to recent stage changes|Next history page/);
  const exactlyOneJump=fixture({permissions:grants,stageEventCount:48,caseRevision:47});
  const first=await exactlyOneJump.admission({caseListAfter});
  assert.doesNotMatch(first,/Jump to recent stage changes/);
  assert.deepEqual(extract(first,'Next history page').query,{caseListAfter,revisionAfter:'23'});

  const long=fixture({permissions:grants,stageEventCount:61,caseRevision:60});
  const beyond=await long.admission({caseListAfter,revisionAfter:'999'});
  assert.match(beyond,/There are no events on this page/);
  assert.doesNotMatch(beyond,/Jump to recent stage changes|Next history page/);
  assert.deepEqual(extract(beyond,'First history page').query,{caseListAfter});

  const raced=fixture({permissions:grants,stageEventCount:62,caseRevision:60});
  const racedTail=await raced.admission({caseListAfter,revisionAfter:'36'});
  assert.match(racedTail,/Case status could not be verified/);
  assert.doesNotMatch(racedTail,/Jump to recent stage changes|Stage history|Continue to class placement/);
  assert.deepEqual(extract(racedTail,'Reload this case').query,{caseListAfter,revisionAfter:'36'});
});

const malformedHistoryPages=[
  ['inclusive cursor', [5,6,7]],
  ['duplicate lookahead', [...Array.from({length:24},(_,index)=>6+index),29]],
  ['descending revisions', [6,8,7]],
] as const;

for(const [description,revisions] of malformedHistoryPages){
  test('case history rejects '+description+' and retries the exact page without any write',async()=>{
    const context={caseListAfter:id(97),revisionAfter:'5'};
    let malformed=true;
    const f=fixture({permissions:admissionGrants,stageEventCount:50,caseRevision:49,historyReply:()=>Response.json(
      malformed ? revisions.map(revision=>({
        revision,occurredAt:stageTime(revision),previousStage:'intake',nextStage:'review',
      })) : Array.from({length:25},(_,index)=>{
        const revision=6+index;
        return {revision,occurredAt:stageTime(revision),previousStage:revision%2===0?'review':'intake',
          nextStage:revision%2===0?'intake':'review'};
      }),
    )});
    const unavailable=await f.admission(context);
    assert.match(unavailable,/History page temporarily unavailable/);
    assert.match(unavailable,/role="alert"[^>]*>The selected page of stage history could not be checked. No changes were made./);
    assert.doesNotMatch(unavailable,/Synthetic admitted applicant|CASE-PLACEMENT|Current stage|Enrolled as|Continue to class placement|Stage history|Next history page|Jump to recent stage changes/);
    assert.ok(!unavailable.includes(stageTime(6)));
    const retry=extract(unavailable,'Retry this history page');
    assert.deepEqual(retry,{path:directory+'/admissions/'+admission.id,query:context});
    assert.deepEqual(extract(unavailable,'Admissions'),{path:directory+'/admissions',query:{after:context.caseListAfter}});

    malformed=false;
    const restored=await f.admission(retry.query);
    assert.match(restored,/Synthetic admitted applicant/);
    assert.match(restored,/Stage history/);
    assert.match(restored,/Continue to class placement/);
    const chronology=[6,9,12].map(revision=>restored.indexOf(stageTime(revision)));
    assert.ok(chronology[0]>=0&&chronology[0]<chronology[1]&&chronology[1]<chronology[2]);
    assert.deepEqual(f.calls.filter(({path})=>path===caseApi+'/history').map(({method,query})=>({method,query})),[
      {method:'GET',query:{limit:'25',after:'5'}}, {method:'GET',query:{limit:'25',after:'5'}},
    ]);
    assert.ok(f.calls.every(({method})=>method==='GET'));
    assert.deepEqual(f.revalidated,[]);
  });
}

test('exact placement evidence returns to the same year, class and roster page without candidate or decision state',async()=>{
  const f=fixture({permissions:provenanceGrants,academicPaging:true,provenanceRoster:true});
  const scope={year:year.id,class:classroom.id};
  const initial=await f.academics({...scope,studentAfter:'OPTION-024'});
  const paged=extract(initial,'Next roster page');
  const learner=pagedRoster[24];
  assert.doesNotMatch(initial,new RegExp(learner.displayName+'<'));
  assert.deepEqual(paged,{path:academics,query:{...scope,after:'ROSTER-024',studentAfter:'OPTION-024'}});
  const via=selectPlacementEvidence(await f.academics(paged.query),learner.displayName);
  assert.deepEqual(Object.keys(via.query),['selection']);
  assert.ok(!via.query.selection.includes('ROSTER-024'));
  const before=f.calls.length;
  const evidence=await f.provenance(via.query);
  assert.match(evidence,/Recorded evidence/);
  assert.deepEqual(f.calls.slice(before).map(({path,query,method})=>({path,query,method})),[
    {path:member,query:{},method:'GET'},{path:provenanceApi(learner.id),query:{},method:'GET'},
  ]);
  const back=extract(evidence,'Back to selected class');
  assert.deepEqual(back,{path:academics,query:{...scope,after:'ROSTER-024'}});
  const restored=await f.academics(back.query);
  assert.ok(selectPlacementEvidence(restored,learner.displayName));
  assert.deepEqual(f.calls.filter(({path})=>path===roster).map(({query})=>query.after),['','ROSTER-024','ROSTER-024']);
  assert.ok(f.calls.every(({method})=>method==='GET'));
});


test('admission history return cursor accepts only one canonical safe integer',async()=>{
  for(const revisionAfter of [['23'],['23','23'],'-1','023','9007199254740992']){
    const f=fixture({permissions:admissionGrants,stageEventCount:61,caseRevision:60});
    await assert.rejects(f.admission({revisionAfter}),denied);
    assert.deepEqual(f.paths(),[]);
  }
});


for(const [reason,placementStatus] of [
  ['accepted empty',()=>Response.json([],{status:202})],
  ['partial empty',()=>Response.json([],{status:206})],
  ['ranged existing row',()=>Response.json([placed()],{headers:{'Content-Range':'items 0-0/2'}})],
  ['partial non-JSON',()=>new Response('Private incomplete synthetic body',{status:206})],
] as const){
  test('admission-origin initial placement cannot rely on '+reason+' read',async()=>{
    const f=fixture({permissions:admissionGrants,placementStatus});
    const caseListAfter=id(84);
    const entry=extract(await f.admission({caseListAfter}),'Continue to class placement');
    const picker=await f.academics(entry.query);
    const yearEntry=extract(picker,'View classes');
    const selectedYear=await f.academics(yearEntry.query);
    assert.deepEqual(extract(selectedYear,'Check this academic year placement again'),yearEntry);
    assert.doesNotMatch(selectedYear,/Choose class for placement/);
    // A previously opened exact class still fails closed if navigated directly.
    const selectedClass=await f.academics({...yearEntry.query,class:classroom.id});
    assert.doesNotMatch(selectedClass,/data-kind="placement"|name="studentId"|Placement already recorded|Private incomplete/);
    assert.match(selectedClass,/Placement could not be verified/);
    assert.match(selectedYear,/The recorded class could not be verified for this year/);
    assert.doesNotMatch(selectedYear,/Recorded class for this year|Open recorded class attendance|Private incomplete/);
    assert.deepEqual(extract(selectedClass,'Back to this admission case'),{path:directory+'/admissions/'+admission.id,query:{caseListAfter}});
    assert.deepEqual(f.prepared,[]);
    assert.ok(f.calls.every(({method})=>method==='GET'));
    assert.equal(f.paths().filter(path=>path===placements).length,2);
    assert.ok(!f.paths().includes(apply));
  });
}

test('ordinary complete exact placement reads still distinguish an empty year and an existing class',async()=>{
  const placement=await exactPlacement(),query={year:year.id,class:classroom.id,placement};
  const empty=fixture({placementStatus:()=>Response.json([])});
  assert.match(await empty.academics(query),/data-kind="placement" data-exact="true"/);
  assert.equal(empty.prepared.length,1);
  const recorded=fixture({placementStatus:()=>Response.json([placed()])});
  assert.match(await recorded.academics(query),/Placement already recorded/);
  assert.deepEqual(recorded.prepared,[]);
  for(const f of [empty,recorded])assert.ok(f.calls.every(({method})=>method==='GET'));
});

test('an admitted learner can recheck an unavailable exact classroom without leaving its case and roster page',async()=>{
  const failures=[
    ()=>new Response('Private current placement failure',{status:502}),
    ()=>new Response('Private current placement failure',{status:503}),
    ()=>new Response('Private current placement failure',{status:504}),
    ()=>{throw new DOMException('Private current placement failure','TimeoutError');},
  ];
  const caseContext={revisionAfter:'1',caseListAfter:id(84)};
  for(const fail of failures){
    let unavailable=false;
    const f=fixture({permissions:[...admissionGrants,'attendance.read'],academicPaging:true,
      placementStatus:()=>unavailable?fail():Response.json([placed()])});
    const fromCase=extract(await f.admission(caseContext),'Continue to class placement');
    const exactYear=extract(await f.academics(fromCase.query),'View classes');
    const exactClass=extract(await f.academics(exactYear.query),'Open recorded class roster');
    const query={...exactClass.query,after:'ROSTER-024'};
    unavailable=true;
    const start=f.calls.length;
    const html=await f.academics(query);
    assert.match(html,/Placement temporarily unavailable/);
    assert.match(html,/role="alert">The current placement could not be checked/);
    assert.doesNotMatch(html,/Private current placement failure|data-kind="placement"|name="studentId"|Placement already recorded|Placing:|Class attendance|Class agenda|Class roster table/);
    assert.deepEqual(extract(html,'Check this classroom placement again'),{path:academics,query});
    assert.deepEqual(extract(html,'Back to this admission case'),{path:directory+'/admissions/'+admission.id,query:caseContext});
    assert.deepEqual(f.paths().slice(start),[member,detail,years,classes,placements]);
    assert.deepEqual(f.prepared,[]);

    unavailable=false;
    const again=await f.academics(extract(html,'Check this classroom placement again').query);
    assert.match(again,/Placement already recorded/);
    assert.match(again,/Synthetic roster learner 25/);
    assert.doesNotMatch(again,/Placement temporarily unavailable|data-kind="placement"/);
    assert.deepEqual(f.calls.at(-1),{path:roster,query:{after:'ROSTER-024',limit:'25'},method:'GET',body:undefined});
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
});

test('unavailable classroom recovery does not override denials, malformed data or an unverified handoff',async()=>{
  const f=fixture({permissions:admissionGrants});
  const handoff=extract(await f.admission(),'Continue to class placement');
  const trusted={...handoff.query,year:year.id,class:classroom.id};
  for(const placementStatus of [401,403,404]){
    const lost=fixture({permissions:admissionGrants,placementStatus});
    await assert.rejects(lost.academics(trusted),denied);
    assert.deepEqual(lost.paths(),[member,detail,years,classes,placements]);
  }
  const noPermission=fixture({permissions:['admissions.read','academics.read','students.read'],placementStatus:503});
  await assert.rejects(noPermission.academics(trusted),denied);
  assert.deepEqual(noPermission.paths(),[member]);
  const noAdmissionReturn=fixture({permissions:full,placementStatus:503});
  await assert.rejects(noAdmissionReturn.academics(trusted),{status:503});
  assert.deepEqual(noAdmissionReturn.paths(),[member,detail,years,classes,placements]);
  const otherClass=fixture({permissions:admissionGrants,placementStatus:503});
  await assert.rejects(otherClass.academics({...trusted,class:id(90)}),denied);
  assert.deepEqual(otherClass.paths(),[member,detail,years,classes]);
  for(const placementStatus of [500,()=>Response.json([{...placed(),classId:'invalid'}])]){
    const unexpected=fixture({permissions:admissionGrants,placementStatus});
    await assert.rejects(unexpected.academics(trusted));
    assert.deepEqual(unexpected.paths(),[member,detail,years,classes,placements]);
  }
});


for(const failure of [502,503,504,'timeout'] as const)
  test('first placement preserves the exact class and roster cursor after a roster outage: '+failure,async()=>{
    let unavailable=false;
    const f=fixture({permissions:[...admissionGrants,'attendance.read'],academicPaging:true,academicRosterReply:()=>{
      if(!unavailable)return;
      if(failure==='timeout')throw new DOMException('Private classroom roster failure','TimeoutError');
      return new Response('Private classroom roster failure',{status:failure});
    }});
    const context={caseListAfter:id(84),revisionAfter:'1'};
    const admissionLink=extract(await f.admission(context),'Continue to class placement');
    const yearLink=extract(await f.academics(admissionLink.query),'View classes');
    const classLink=extract(await f.academics(yearLink.query),'Choose class for placement');
    const query={...classLink.query,after:'ROSTER-024'};
    unavailable=true;
    const start=f.calls.length;
    const html=await f.academics(query);
    assert.match(html,/Could not check this class roster/);
    assert.doesNotMatch(html,/Private classroom roster failure|No students are listed|Class roster table|data-kind="placement"|Choose an existing academic year and class|Class attendance|Class agenda|Continue to guardian setup|Check report-card terms/);
    assert.deepEqual(extract(html,'Check this class roster again'),{path:academics,query});
    assert.deepEqual(extract(html,'Back to this admission case'),{path:directory+'/admissions/'+admission.id,query:context});
    const expected=[member,detail,years,classes,placements,roster];
    assert.deepEqual(f.paths().slice(start),expected);
    assert.deepEqual(f.prepared,[]);

    unavailable=false;
    const restored=await f.academics(extract(html,'Check this class roster again').query);
    assert.match(restored,/data-kind="placement" data-exact="true"/);
    assert.match(restored,/Synthetic roster learner 25/);
    assert.doesNotMatch(restored,/Could not check this class roster/);
    assert.deepEqual(f.paths().slice(start),[...expected,...expected]);
    assert.ok(f.calls.filter(call=>call.path===roster).every(call=>call.query.after==='ROSTER-024'&&call.query.limit==='25'));
    assert.equal(f.prepared.length,1);
    assert.ok(f.calls.every(({method,body})=>method==='GET'&&body===undefined));
  });

test('exact first placement roster recovery never converts denial or opens another placement path',async()=>{
  const source=fixture({permissions:admissionGrants});
  const origin=extract(await source.admission(),'Continue to class placement');
  const trusted={...origin.query,year:year.id,class:classroom.id};
  for(const failure of [401,403,404,500]){
    const f=fixture({permissions:admissionGrants,academicRosterReply:()=>new Response(null,{status:failure})});
    await assert.rejects(f.academics(trusted),failure===500?{status:500}:denied);
    assert.deepEqual(f.paths(),[member,detail,years,classes,placements,roster]);
    assert.deepEqual(f.prepared,[]);
  }
  for(const f of [
    fixture({permissions:admissionGrants,existingPlacements:[placed()],academicRosterReply:()=>new Response(null,{status:503})}),
    fixture({permissions:full,academicRosterReply:()=>new Response(null,{status:503})}),
  ]){
    await assert.rejects(f.academics(trusted),{status:503});
    assert.deepEqual(f.prepared,[]);
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
  const healthy=fixture({permissions:admissionGrants,academicRosterReply:()=>Response.json([])});
  const page=await healthy.academics(trusted);
  assert.match(page,/No students are listed on this page/);
  assert.match(page,/data-kind="placement" data-exact="true"/);
  assert.doesNotMatch(page,/Could not check this class roster/);
});

test('an incomplete reviewed placement reply cannot establish a saved placement or retry the write',async context=>{
  const pick=fixture({permissions:admissionGrants});
  const caseListAfter=id(88);
  const link=extract(await pick.admission({caseListAfter}),'Continue to class placement');
  const selection={...link.query,year:year.id,class:classroom.id};
  await pick.academics(selection);
  const review=pick.prepared.at(-1);
  assert.ok(review?.placement);
  const body={studentId:student.id,yearId:year.id,classId:classroom.id};
  const fields=new FormData();fields.set('studentId',student.id);
  for(const [name,envelope] of [
    ['queued receipt', {status:202}],
    ['partial receipt',{status:206}],
    ['partial receipt with range',{status:206,headers:{'Content-Range':'bytes 0-10/100'}}],
    ['range-marked 200 receipt',{status:200,headers:{'Content-Range':'bytes 0-10/100'}}],
  ] as const){
    await context.test(name,async()=>{
      const f=fixture({permissions:admissionGrants,writeStatus:Response.json(body,envelope),commitOnPut:true});
      const initial=f.renderPlacementForm(review);
      const pending=await initial.action({kind:'idle'},fields);
      assert.equal(pending.kind,'unconfirmed');
      assert.match(pending.message??'',/Check the existing placement/);
      assert.deepEqual(f.revalidated,[]);
      const locked=f.renderPlacementForm(review,pending);
      assert.ok(locked.prevented);
      assert.match(locked.html,/Check placement/);
      assert.equal(await initial.action(pending,fields),pending);
      const readback=await f.academics(selection);
      assert.match(readback,/Placement already recorded/);
      assert.doesNotMatch(readback,/data-kind="placement"/);
      assert.deepEqual(extract(readback,'Back to this admission case'),
        {path:directory+'/admissions/'+admission.id,query:{caseListAfter}});
      assert.deepEqual(f.calls.filter(({method})=>method==='PUT'),
        [{path:apply,query:{},method:'PUT',body:JSON.stringify({classId:classroom.id})}]);
    });
  }
  const complete=fixture({permissions:admissionGrants,writeStatus:Response.json(body)});
  assert.equal((await complete.submit(review)).kind,'success');
  assert.deepEqual(complete.revalidated,[academics]);
});


test('incomplete or temporarily unavailable case detail preserves exact case and cursor without running case-linked reads',async()=>{
  const context={caseListAfter:id(84),revisionAfter:'1'};
  const replies=[
    ()=>Response.json(admission,{status:202}),
    ()=>Response.json(admission,{status:206}),
    ()=>Response.json(admission,{headers:{'Content-Range':'items 0-0/1'}}),
    ...[502,503,504].map(status=>()=>new Response('Private upstream incident details',{status})),
    ()=>{throw new DOMException('Private upstream incident details','TimeoutError');},
  ];
  for(const response of replies){
    let unavailable=true;
    const f=fixture({permissions:admissionGrants,stageEventCount:4,
      caseReply:()=>unavailable?response():Response.json(admission)});
    const html=await f.admission(context);
    assert.match(html,/Admission case temporarily unavailable/);
    assert.match(html,/role="alert"[^>]*>The selected case could not be verified. No changes were made./);
    assert.doesNotMatch(html,/Synthetic admitted applicant|CASE-PLACEMENT|Private upstream|Current stage|Enrolled as|Continue to class placement|Stage history|Application form answers/);
    assert.deepEqual(f.paths(),[member,caseApi]);
    const retry=extract(html,'Check this admission case again');
    assert.deepEqual(retry,{path:directory+'/admissions/'+admission.id,query:context});
    assert.deepEqual(extract(html,'Admissions'),{path:directory+'/admissions',query:{after:context.caseListAfter}});
    unavailable=false;
    const recovered=await f.admission(retry.query);
    assert.match(recovered,/Synthetic admitted applicant/);
    assert.match(recovered,/Continue to class placement/);
    assert.ok(f.calls.some(call=>call.path===caseApi+'/history'&&call.query.after===context.revisionAfter));
    assert.ok(f.calls.every(call=>call.method==='GET'));
  }
});

test('the primary case retry never converts denials, rate limit or contradictory case identity into temporary recovery',async()=>{
  for(const status of [401,403,404,429]){
    const f=fixture({permissions:admissionGrants,caseStatus:status});
    await assert.rejects(f.admission({revisionAfter:'1'}));
    assert.deepEqual(f.paths(),[member,caseApi]);
  }
  const contradictory=fixture({permissions:admissionGrants,caseReply:()=>Response.json({...admission,id:id(346)})});
  await assert.rejects(contradictory.admission(),/Unexpected admission case/);
  assert.deepEqual(contradictory.paths(),[member,caseApi]);
});


const reportPreviewPath=directory+'/report-cards';
async function reportPlacementLink(f:ReturnType<typeof fixture>) {
  const selection=extract(await f.admission(),'Continue to class placement');
  const yearChoice=extract(await f.academics(selection.query),'View classes');
  return extract(await f.academics(yearChoice.query),'Check report-card terms for this placement');
}

test('admission placement opens its own report-term choices and verifies one exact read-only context',async()=>{
  const f=fixture({permissions:reportGrants,existingPlacements:[placed()],reportCohortReply:()=>Response.json([
    reportCohort(termIdOther,reportClassOther,year.id,'Other class term'),
    reportCohort(id(103),classroom.id,id(200),'Other year term'),
    reportCohort(),
  ])});
  const link=await reportPlacementLink(f);
  assert.equal(link.path,reportPreviewPath);
  assert.deepEqual(Object.keys(link.query),['reportPlacement']);
  for(const value of [student.id,classroom.id,year.id,admission.id])assert.ok(!link.query.reportPlacement.includes(value));
  const chooser=await f.reports(link.query);
  assert.match(chooser,/Choose a term for this placement/);
  assert.doesNotMatch(chooser,/Other class term|Other year term|Synthetic enrolled learner/);
  assert.ok(!f.paths().includes(reportContextPath));
  const choice=extract(chooser,'Check report context');
  assert.deepEqual(choice.query,{cohort:reportCohort().cursor,reportPlacement:link.query.reportPlacement});
  const before=f.calls.length;
  const verified=await f.reports(choice.query);
  assert.match(verified,/Verified report context/);
  assert.match(verified,/Synthetic enrolled learner/);
  assert.match(verified,/Fixture midyear/);
  assert.match(verified,/No draft was opened, saved, or published/);
  assert.doesNotMatch(verified,/<form|Open private report draft/);
  assert.deepEqual(f.calls.slice(before).map(({path,method})=>[path,method]),[
    [member,'GET'],[placements,'GET'],[reportCohortsPath,'GET'],[reportContextPath,'GET']]);
  assert.deepEqual(extract(verified,'Leave this check and open the regular class report roster'),
    {path:reportPreviewPath,query:{cohort:reportCohort().cursor}});
});

test('a verified admission term opens the same learner draft only after a deliberate scoped click',async()=>{
  let current=()=>Response.json(reportTarget);
  const f=fixture({permissions:reportGrants,existingPlacements:[placed()],reportContextReply:()=>current()});
  const start=await reportPlacementLink(f);
  const choice=extract(await f.reports(start.query),'Check report context');
  const beforePreview=f.calls.length;
  const html=await f.reports(choice.query);
  const handoff=extract(html,'Continue to the exact report draft');
  assert.deepEqual(handoff,{path:reportPreviewPath+'/'+year.id+'/'+term+'/'+student.id,query:start.query});
  assert.match(html,/<a[^>]*data-prefetch="off"[^>]*>Continue to the exact report draft/);
  assert.deepEqual(f.paths().slice(beforePreview),[member,placements,reportCohortsPath,reportContextPath]);
  assert.doesNotMatch(html,/<form|No private draft yet/);

  const beforeOpen=f.calls.length;
  const draft=await f.draft(handoff.query);
  assert.match(draft,/No private draft yet/);
  assert.match(draft,/Synthetic enrolled learner/);
  assert.deepEqual(f.paths().slice(beforeOpen),[member,reportContextPath,reportDraftPath,reportTemplatesPath]);

  current=()=>Response.json({}, {status:503});
  const beforeRetry=f.calls.length;
  const unavailable=await f.draft(handoff.query);
  assert.doesNotMatch(unavailable,/Synthetic enrolled learner|No private draft yet/);
  assert.deepEqual(extract(unavailable,'Retry this exact draft context'),handoff);
  assert.deepEqual(f.paths().slice(beforeRetry),[member,reportContextPath]);
  current=()=>Response.json({...reportTarget,classId:assignedElsewhere.id});
  const beforeDrift=f.calls.length;
  await assert.rejects(f.draft(handoff.query),denied);
  assert.deepEqual(f.paths().slice(beforeDrift),[member,reportContextPath]);
  assert.ok(f.calls.every(({method})=>method==='GET'));

  for(const [candidate, query, who, inYear] of [
    [fixture({permissions:reportGrants,token:'other synthetic account'}),handoff.query,student.id,year.id],
    [fixture({permissions:reportGrants.filter(grant=>grant!=='admissions.read')}),handoff.query,student.id,year.id],
    [fixture({permissions:reportGrants}),handoff.query,other.id,year.id],
    [fixture({permissions:reportGrants}),handoff.query,student.id,id(900)],
    [fixture({permissions:reportGrants}),{...handoff.query,version:'1'},student.id,year.id],
    [fixture({permissions:reportGrants}),{reportPlacement:[handoff.query.reportPlacement,handoff.query.reportPlacement]},student.id,year.id],
  ] as const) {
    await assert.rejects(candidate.draft(query as Query,who,inYear),denied);
    assert.deepEqual(candidate.paths(),[member]);
  }
});

test('a recorded class outside the capped directory can still open its exact read-only report context',async()=>{
  const listedElsewhere={...assignedElsewhere,label:'Earlier class'};
  const classOptions=[...Array.from({length:399},(_,index)=>({...classroom,id:id(1000+index),
    label:'Class '+String(index).padStart(3,'0')})),listedElsewhere];
  const recorded=fixture({permissions:reportGrants,classOptions,existingPlacements:[placed()]});
  const fromCase=extract(await recorded.admission(),'Continue to class placement');
  const yearChoice=extract(await recorded.academics(fromCase.query),'View classes');
  const beforeYear=recorded.calls.length;
  const yearPage=await recorded.academics(yearChoice.query);
  assert.match(yearPage,/The recorded class is not in the available class list/);
  assert.doesNotMatch(yearPage,/Open recorded class roster|Open recorded class attendance|data-kind="placement"/);
  assert.deepEqual(recorded.paths().slice(beforeYear),[member,detail,years,classes,placements]);
  const preview=extract(yearPage,'Check report-card terms for this placement');
  assert.equal(preview.path,reportPreviewPath);
  assert.deepEqual(Object.keys(preview.query),['reportPlacement']);
  const beforePreview=recorded.calls.length;
  const chooser=await recorded.reports(preview.query);
  const context=extract(chooser,'Check report context');
  assert.deepEqual(context.query,{cohort:reportCohort().cursor,reportPlacement:preview.query.reportPlacement});
  assert.deepEqual(recorded.paths().slice(beforePreview),[member,placements,reportCohortsPath]);
  const beforeContext=recorded.calls.length;
  const inspected=await recorded.reports(context.query);
  assert.match(inspected,/Verified report context/);
  assert.match(inspected,/No draft was opened, saved, or published/);
  assert.deepEqual(recorded.paths().slice(beforeContext),[member,placements,reportCohortsPath,reportContextPath]);
  assert.ok(recorded.calls.every(({method})=>method==='GET'));

  const otherSelected=await recorded.academics({...yearChoice.query,class:listedElsewhere.id});
  assert.doesNotMatch(otherSelected,/Check report-card terms for this placement/);
  for(const options of [
    {permissions:admissionGrants,existingPlacements:[placed()]},
    {permissions:reportGrants,existingPlacements:[placed()],placementStatus:206},
  ]){
    const unverified=fixture({...options,classOptions});
    const link=extract(await unverified.admission(),'Continue to class placement');
    assert.doesNotMatch(await unverified.academics({...link.query,year:year.id}),/Check report-card terms for this placement/);
    assert.ok(!unverified.paths().includes(reportCohortsPath));
  }
  const shifted=fixture({permissions:reportGrants,classOptions,existingPlacements:[placed(assignedElsewhere)]});
  await assert.rejects(shifted.reports(preview.query),denied);
  assert.deepEqual(shifted.paths(),[member,placements]);
});

test('report preview requires origin grants and exact school/session placement before term reads',async()=>{
  const base=fixture({permissions:reportGrants,existingPlacements:[placed()]});
  const link=await reportPlacementLink(base);
  const ordinary=await exactPlacement();
  await assert.rejects(base.reports({reportPlacement:ordinary}),denied);
  await assert.rejects(base.reports({...link.query,cohort:reportCohort().cursor,after:student.id}),denied);
  await assert.rejects(base.reports({reportPlacement:[link.query.reportPlacement]}),denied);
  await assert.rejects(base.reports({...link.query,student:other.id}),denied);
  const shifted=link.query.reportPlacement.split('.');
  shifted[3]=(shifted[3][0]==='A'?'B':'A')+shifted[3].slice(1);
  await assert.rejects(base.reports({reportPlacement:shifted.join('.')}),denied);
  const extraReportSchool=id(190);
  const cross=fixture({permissions:reportGrants,extraReportSchool,existingPlacements:[placed()]});
  await assert.rejects(cross.reports(link.query,extraReportSchool),denied);
  assert.deepEqual(cross.paths(),[member]);

  for(const options of [
    {token:'other-synthetic-session',permissions:reportGrants,existingPlacements:[placed()]},
    {permissions:[...admissionGrants,'reports.cards.approve'],existingPlacements:[placed()]},
    {permissions:reportGrants.filter((permission)=>permission!=='admissions.read'),existingPlacements:[placed()]},
    {permissions:reportGrants,existingPlacements:[placed(assignedElsewhere)]},
    {permissions:reportGrants,existingPlacements:[]},
    {permissions:reportGrants,existingPlacements:[placed()],placementStatus:206},
  ]) {
    const f=fixture(options);
    await assert.rejects(f.reports(link.query),denied);
    assert.ok(!f.paths().includes(reportCohortsPath));
  }
  const nonAdmission=await base.academics({year:year.id,placement:ordinary});
  assert.doesNotMatch(nonAdmission,/Check report-card terms for this placement/);
  const wrongClass=fixture({permissions:reportGrants,existingPlacements:[placed()],classOptions:[classroom,assignedElsewhere]});
  const fromCase=extract(await wrongClass.admission(),'Continue to class placement');
  assert.doesNotMatch(await wrongClass.academics({...fromCase.query,year:year.id,class:assignedElsewhere.id}),
    /Check report-card terms for this placement/);
});

test('tampered term, partial cohort and wrong or inaccessible native context cannot open the report preview',async()=>{
  const original=fixture({permissions:reportGrants,existingPlacements:[placed()]});
  const link=await reportPlacementLink(original);
  const choice={...link.query,cohort:reportCohort().cursor};
  await assert.rejects(original.reports({...choice,cohort:reportCohort(termIdOther).cursor}),denied);
  assert.ok(!original.paths().includes(reportContextPath));
  for(const reportCohortReply of [
    ()=>Response.json([reportCohort()],{status:206}),
    ()=>Response.json([reportCohort()],{headers:{'Content-Range':'items 0-0/2'}}),
    ()=>Response.json([reportCohort(),reportCohort()]),
  ]) {
    const f=fixture({permissions:reportGrants,existingPlacements:[placed()],reportCohortReply});
    await assert.rejects(f.reports(choice),denied);
    assert.ok(!f.paths().includes(reportContextPath));
  }
  for(const reportContextReply of [
    ()=>Response.json({...reportTarget,classId:assignedElsewhere.id}),
    ()=>Response.json(reportTarget,{status:202}),
    ()=>Response.json(reportTarget,{headers:{'Content-Range':'bytes 0-7/100'}}),
    ()=>new Response(null,{status:403}),
    ()=>new Response(null,{status:404}),
  ]) {
    const f=fixture({permissions:reportGrants,existingPlacements:[placed()],reportContextReply});
    await assert.rejects(f.reports(choice),denied);
    assert.equal(f.paths().filter((path)=>path===reportContextPath).length,1);
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
});

test('placement term filtering keeps ordinary pagination without scanning or using the lookahead as a choice',async()=>{
  const unrelated=Array.from({length:24},(_,i)=>reportCohort(id(i+10),reportClassOther));
  const f=fixture({permissions:reportGrants,existingPlacements:[placed()],reportCohortReply:(query)=>Response.json(
    query.has('after') ? [reportCohort()] : [...unrelated,reportCohort()])});
  const link=await reportPlacementLink(f);
  const first=await f.reports(link.query);
  assert.match(first,/No terms for this placement are shown on this page/);
  assert.doesNotMatch(first,/Check report context/);
  assert.equal(f.paths().filter((path)=>path===reportCohortsPath).length,1);
  const next=extract(first,'Next page');
  assert.deepEqual(next.query,{cohortAfter:unrelated.at(-1)?.cursor,reportPlacement:link.query.reportPlacement});
  assert.match(await f.reports(next.query),/Check report context/);
  assert.equal(f.paths().filter((path)=>path===reportCohortsPath).length,2);
  assert.ok(!f.paths().includes(reportContextPath));
});

test('only verified placement can retry this exact report term and term page after an upstream outage',async()=>{
  const cursor=reportCohort(id(90)).cursor,cohort=reportCohort().cursor;
  for(const [phase,failure] of [
    ['list',()=>new Response(null,{status:502})],
    ['list',()=>new Response(null,{status:503})],
    ['context',()=>new Response(null,{status:504})],
    ['context',()=>{throw new DOMException('Private synthetic report failure','TimeoutError');}],
  ] as const){
    let unavailable=true;
    const f=fixture({permissions:reportGrants,existingPlacements:[placed()],
      reportCohortReply:()=>unavailable&&phase==='list'?failure():Response.json([reportCohort()]),
      reportContextReply:()=>unavailable&&phase==='context'?failure():Response.json(reportTarget)});
    const from=await reportPlacementLink(f),selection={...from.query,cohortAfter:cursor,cohort};
    const before=f.calls.length;
    const html=await f.reports(selection);
    assert.match(html,/Report placement check temporarily unavailable/);
    assert.doesNotMatch(html,/Synthetic enrolled learner|Fixture midyear|Section A|Private synthetic report failure|<form|Open private report draft|Verified report context|regular class report roster/);
    assert.deepEqual(f.calls.slice(before).map(({path,method})=>[path,method]),[
      [member,'GET'],[placements,'GET'],[reportCohortsPath,'GET'],...(phase==='context'?[[reportContextPath,'GET']]:[])]);
    assert.deepEqual(f.calls.slice(before).find(call=>call.path===reportCohortsPath)?.query,{limit:'25',after:cursor});
    const retry=extract(html,'Retry this report placement check');
    assert.deepEqual(retry,{path:reportPreviewPath,query:selection});
    unavailable=false;
    const resumed=f.calls.length,restored=await f.reports(retry.query);
    assert.match(restored,/Verified report context/);
    assert.match(restored,/Synthetic enrolled learner/);
    assert.doesNotMatch(restored,/<form|Open private report draft/);
    assert.deepEqual(f.calls.slice(resumed).map(({path,method})=>[path,method]),[
      [member,'GET'],[placements,'GET'],[reportCohortsPath,'GET'],[reportContextPath,'GET']]);
  }
});

test('the exact report-placement retry never opens on wrong placement or definitive report authority denial',async()=>{
  const base=fixture({permissions:reportGrants,existingPlacements:[placed()]});
  const link=await reportPlacementLink(base),selection={...link.query,cohort:reportCohort().cursor};
  const wrongClass=fixture({permissions:reportGrants,existingPlacements:[placed(assignedElsewhere)],
    reportCohortReply:()=>assert.fail('Another current classroom must not reach this report check')});
  await assert.rejects(wrongClass.reports(selection),denied);
  assert.deepEqual(wrongClass.paths(),[member,placements]);
  for(const phase of ['list','context'] as const){
    for(const status of [403,404]){
      const f=fixture({permissions:reportGrants,existingPlacements:[placed()],
        reportCohortReply:()=>phase==='list'?new Response(null,{status}):Response.json([reportCohort()]),
        reportContextReply:()=>new Response(null,{status})});
      await assert.rejects(f.reports(selection),denied);
      assert.deepEqual(f.paths(),[member,placements,reportCohortsPath,...(phase==='context'?[reportContextPath]:[])]);
    }
  }
});

test('a sealed admission year is rechecked before any class choice when current placement could not be verified',async()=>{
  const caseContext={revisionAfter:'1',caseListAfter:id(84)};
  const responses=[
    ()=>Response.json([],{status:202}),
    ()=>Response.json([],{status:206}),
    ()=>Response.json([placed()],{headers:{'Content-Range':'items 0-0/2'}}),
    ...[502,503,504].map(status=>()=>new Response('Private upstream placement details',{status})),
    ()=>{throw new DOMException('Private placement timeout','TimeoutError');},
  ];
  for(const [i,fail] of responses.entries()){
    let verified=false;
    const recorded=i%2===0;
    const f=fixture({permissions:[...admissionGrants,'attendance.read'],classOptions:[classroom,assignedElsewhere],
      placementStatus:()=>verified?Response.json(recorded?[placed(assignedElsewhere)]:[]):fail()});
    const entry=extract(await f.admission(caseContext),'Continue to class placement');
    const yearEntry=extract(await f.academics(entry.query),'View classes');
    const start=f.calls.length;
    const unverified=await f.academics(yearEntry.query);
    assert.match(unverified,/The recorded class could not be verified for this year/);
    assert.doesNotMatch(unverified,/Choose class for placement|Placing:|Choose an existing academic year and class|Class agenda|Open recorded class|Class roster|data-kind="placement"|Private upstream|Private placement/);
    const retry=extract(unverified,'Check this academic year placement again');
    assert.deepEqual(retry,yearEntry);
    assert.deepEqual(extract(unverified,'Back to this admission case'),{path:directory+'/admissions/'+admission.id,query:caseContext});
    assert.deepEqual(f.paths().slice(start),[member,detail,years,classes,placements]);
    assert.deepEqual(f.prepared,[]);
    verified=true;
    const resumed=await f.academics(retry.query);
    assert.doesNotMatch(resumed,/Check this academic year placement again/);
    if(recorded){
      assert.deepEqual(extract(resumed,'Open recorded class roster'),{path:academics,
        query:{year:year.id,class:assignedElsewhere.id,placement:entry.query.placement}});
      assert.doesNotMatch(resumed,/Choose class for placement|data-kind="placement"/);
    }else{
      assert.deepEqual(extract(resumed,'Choose class for placement'),{path:academics,
        query:{year:year.id,class:classroom.id,placement:entry.query.placement}});
    }
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
});

test('an incomplete classroom placement read can be rechecked without losing the admitted learner or opening a write',async()=>{
  const caseContext={revisionAfter:'1',caseListAfter:id(84)};
  const incomplete=[
    ()=>Response.json([],{status:202}),
    ()=>Response.json([placed()],{status:206}),
    ()=>Response.json([],{headers:{'Content-Range':'items 0-0/2'}}),
  ];
  for(const [i,broken] of incomplete.entries()){
    let verified=true;
    const alreadyPlaced=i%2===1;
    const f=fixture({permissions:[...admissionGrants,'attendance.read'],academicPaging:true,
      placementStatus:()=>verified?Response.json(alreadyPlaced?[placed()]:[]):broken()});
    const fromCase=extract(await f.admission(caseContext),'Continue to class placement');
    const yearEntry=extract(await f.academics(fromCase.query),'View classes');
    const classEntry=extract(await f.academics(yearEntry.query),alreadyPlaced?'Open recorded class roster':'Choose class for placement');
    const exact={...classEntry.query,after:'ROSTER-024'};
    verified=false;
    const before=f.calls.length;
    const unavailable=await f.academics(exact);
    assert.match(unavailable,/Placement could not be verified/);
    assert.doesNotMatch(unavailable,/data-kind="placement"|name="studentId"|Placement already recorded|Placing:|Class attendance|Class agenda|Class roster table/);
    const retry=extract(unavailable,'Check this classroom placement again');
    assert.deepEqual(retry,{path:academics,query:exact});
    assert.deepEqual(extract(unavailable,'Back to this admission case'),{path:directory+'/admissions/'+admission.id,query:caseContext});
    assert.deepEqual(f.paths().slice(before),[member,detail,years,classes,placements]);
    assert.deepEqual(f.prepared,[]);
    verified=true;
    const recovered=await f.academics(retry.query);
    assert.match(recovered,/Synthetic roster learner 25/);
    assert.doesNotMatch(recovered,/Placement could not be verified|Placement temporarily unavailable/);
    if(alreadyPlaced){
      assert.match(recovered,/Placement already recorded/);
      assert.doesNotMatch(recovered,/data-kind="placement"/);
      assert.deepEqual(f.prepared,[]);
    }else{
      assert.match(recovered,/data-kind="placement" data-exact="true"/);
      assert.doesNotMatch(recovered,/Placement already recorded/);
      assert.equal(f.prepared.length,1);
    }
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
});

test('a temporary initial report placement reproof offers only the same exact read-only retry',async()=>{
  const cursor=reportCohort(id(90)).cursor,cohort=reportCohort().cursor;
  const failures=[
    ()=>new Response(null,{status:502}),
    ()=>new Response(null,{status:503}),
    ()=>new Response(null,{status:504}),
    ()=>{throw new DOMException('Private synthetic placement outage','TimeoutError');},
  ];
  for(const fail of failures){
    let placementReply=()=>Response.json([placed()]);
    const f=fixture({permissions:reportGrants,placementStatus:()=>placementReply(),
      reportCohortReply:()=>Response.json([reportCohort()])});
    const from=await reportPlacementLink(f);
    const selection={...from.query,cohortAfter:cursor,cohort};
    const before=f.calls.length;
    placementReply=fail;
    const unavailable=await f.reports(selection);
    assert.match(unavailable,/Report placement check temporarily unavailable/);
    assert.doesNotMatch(unavailable,/Synthetic enrolled learner|Fixture midyear|Private synthetic placement outage|Verified report context|<form|Open private report draft/);
    assert.deepEqual(f.calls.slice(before).map(({path,method})=>[path,method]),[[member,'GET'],[placements,'GET']]);
    const retry=extract(unavailable,'Retry this report placement check');
    assert.deepEqual(retry,{path:reportPreviewPath,query:selection});
    const beforeRetry=f.calls.length;
    placementReply=()=>Response.json([placed()]);
    const restored=await f.reports(retry.query);
    assert.match(restored,/Verified report context/);
    assert.match(restored,/Synthetic enrolled learner/);
    assert.doesNotMatch(restored,/<form|Open private report draft/);
    assert.deepEqual(f.calls.slice(beforeRetry).map(({path})=>path),[member,placements,reportCohortsPath,reportContextPath]);
    assert.ok(f.calls.every(({method,body})=>method==='GET'&&body===undefined));
    assert.deepEqual(f.revalidated,[]);

    for(const reply of [
      ()=>new Response(null,{status:401}), ()=>new Response(null,{status:403}), ()=>new Response(null,{status:404}),
      ()=>Response.json([]), ()=>Response.json([placed(assignedElsewhere)]), ()=>Response.json([placed()],{status:206}),
    ]){
      placementReply=reply;
      const start=f.calls.length;
      await assert.rejects(f.reports(retry.query),denied);
      assert.deepEqual(f.calls.slice(start).map(({path,method})=>[path,method]),[[member,'GET'],[placements,'GET']]);
    }
  }
});


test('admission readers can review the exact enrolled learner’s recorded placements and return to the same case context',async()=>{
  const permissions=['admissions.read','academics.read','students.read'];
  const context={caseListAfter:id(12),revisionAfter:'1'};
  const recordedRow={...placed(),yearLabel:year.label,startsOn:year.startsOn,endsOn:year.endsOn};
  const f=fixture({permissions,placementStatus:()=>Response.json([recordedRow])});
  const admitted=await f.admission(context);
  assert.doesNotMatch(admitted,/Continue to class placement|Confirm placement/);
  const history=extract(admitted,'Review recorded class placements');
  assert.equal(history.path,profile+'/placements');
  assert.deepEqual(Object.keys(history.query),['admission']);
  assert.ok(!history.query.admission.includes(admission.id));
  assert.ok(!history.query.admission.includes(context.caseListAfter));

  const before=f.calls.length;
  const view=await f.recordedPlacements(history.query);
  assert.match(view,/Academic year 2026/);
  assert.doesNotMatch(view,/Confirm placement|Place a student/);
  assert.deepEqual(extract(view,'Back to this admission case'),{path:directory+'/admissions/'+admission.id,query:context});
  assert.deepEqual(f.paths().slice(before),[member,detail,placements,caseApi+'/enrollment']);
  const manager=fixture({permissions:admissionGrants});
  await assert.rejects(manager.academics({placement:history.query.admission}),denied);
  assert.deepEqual(manager.paths(),[member]);
  assert.ok(f.calls.every(({method})=>method==='GET'));
  assert.deepEqual(f.revalidated,[]);

  const managed=await fixture({permissions:admissionGrants}).admission(context);
  assert.match(managed,/Continue to class placement/);
  assert.doesNotMatch(managed,/Review recorded class placements/);
  const noAcademicRead=await fixture({permissions:['admissions.read','students.read']}).admission(context);
  assert.doesNotMatch(noAcademicRead,/Review recorded class placements/);
  const unverifiedEnrollment=await fixture({permissions,enrollmentStatus:206}).admission(context);
  assert.doesNotMatch(unverifiedEnrollment,/Review recorded class placements/);
});

test('an invalid, denied or unrelated admission origin does not change the ordinary exact recorded placement read',async()=>{
  const permissions=['admissions.read','academics.read','students.read'];
  const row={...placed(),yearLabel:year.label,startsOn:year.startsOn,endsOn:year.endsOn};
  const source=fixture({permissions,placementStatus:()=>Response.json([row])});
  const selected=extract(await source.admission(),'Review recorded class placements').query;
  const separated=[
    {fixture:fixture({permissions,token:'another synthetic session',placementStatus:()=>Response.json([row])}),query:selected,reads:[]},
    {fixture:fixture({permissions:['academics.read','students.read'],placementStatus:()=>Response.json([row])}),query:selected,reads:[]},
    {fixture:fixture({permissions,placementStatus:()=>Response.json([row])}),query:{admission:await source.historyOrigin(other.id,admission.id)},reads:[]},
    {fixture:fixture({permissions,placementStatus:()=>Response.json([row])}),query:{admission:await source.historyOrigin(student.id,id(99))},reads:[unrelatedCaseApi+'/enrollment']},
    {fixture:fixture({permissions,enrollmentStatus:403,placementStatus:()=>Response.json([row])}),query:selected,reads:[caseApi+'/enrollment']},
    {fixture:fixture({permissions,enrolledStudentId:other.id,placementStatus:()=>Response.json([row])}),query:selected,reads:[caseApi+'/enrollment']},
  ];
  for(const {fixture:f,query,reads} of separated){
    const html=await f.recordedPlacements(query);
    assert.match(html,/Academic year 2026/);
    assert.doesNotMatch(html,/Back to this admission case|Confirm placement|Synthetic other learner/);
    assert.deepEqual(f.paths(),[member,detail,placements,...reads]);
    assert.ok(f.calls.every(({method})=>method==='GET'));
  }
  const deniedHistory=fixture({permissions,placementStatus:403});
  await assert.rejects(deniedHistory.recordedPlacements(selected),denied);
  assert.deepEqual(deniedHistory.paths(),[member,detail,placements]);

  const partial=fixture({permissions,placementStatus:()=>Response.json([row],{status:206})});
  const html=await partial.recordedPlacements(selected);
  assert.doesNotMatch(html,/Back to this admission case|Academic year 2026|Confirm placement/);
  assert.deepEqual(extract(html,'Retry this placement history'),{path:profile+'/placements',query:selected});
  assert.deepEqual(partial.paths(),[member,detail,placements]);
});

test('the verified same-class admission readback offers deliberate guardian continuation without guardian or enrollment reads',async()=>{
  const grants=[...full,'admissions.read','students.guardians.manage'];
  const caseListAfter=id(88);
  const f=fixture({permissions:grants,classOptions:[classroom,assignedElsewhere],existingPlacements:[placed()]});
  const entry=extract(await f.admission({caseListAfter}),'Continue to class placement').query.placement;
  f.calls.length=0;
  const html=await f.academics({year:year.id,class:classroom.id,placement:entry});
  assert.match(html,/Placement already recorded/);
  const next=extract(html,'Continue to guardian setup');
  assert.equal(next.path,directory+'/admissions/'+admission.id+'/guardian-access');
  assert.deepEqual(Object.keys(next.query),['recordedPlacement']);
  for(const value of [student.id,classroom.id,year.id,caseListAfter,entry])assert.ok(!next.query.recordedPlacement.includes(value));
  assert.deepEqual(extract(html,'Back to this admission case'),
    {path:directory+'/admissions/'+admission.id,query:{caseListAfter}});
  assert.ok(f.calls.every(({method,path})=>method==='GET'&&!/guardians|admission-cases/.test(path)));
  assert.deepEqual(f.paths().filter(path=>path.endsWith('/placements')),[placements]);
});

test('the placement guardian entry is absent for unverified, wrong-class, unselected or unauthorized readback',async()=>{
  const grants=[...full,'admissions.read','students.guardians.manage'];
  const source=fixture({permissions:grants});
  const placement=extract(await source.admission(),'Continue to class placement').query.placement;
  for(const [f,query] of [
    [fixture({permissions:grants,placementStatus:206}),{year:year.id,class:classroom.id,placement}],
    [fixture({permissions:grants,classOptions:[classroom,assignedElsewhere],existingPlacements:[placed(assignedElsewhere)]}),
      {year:year.id,class:classroom.id,placement}],
    [fixture({permissions:grants,existingPlacements:[placed()]}),{year:year.id,placement}],
    [fixture({permissions:grants.filter(grant=>grant!=='students.guardians.manage'),existingPlacements:[placed()]}),
      {year:year.id,class:classroom.id,placement}],
    [fixture({permissions:grants,existingPlacements:[placed()]}),{year:year.id,class:classroom.id,placement:await exactPlacement()}],
  ] as const){
    assert.doesNotMatch(await f.academics(query),/Continue to guardian setup/);
    assert.ok(f.calls.every(({method,path})=>method==='GET'&&!/guardians|admission-cases/.test(path)));
  }
});
