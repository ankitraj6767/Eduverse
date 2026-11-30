import {expect,test,type Page} from '@playwright/test';
const guided='d27906c9-0b71-48d8-8897-c58e33f44da5',manual='057531d7-43ef-4ca1-9942-73c7d6b7fcf2',
  disabled='16f218be-b299-41e7-9ed9-ba1ba3a42a04',limited='bedbda10-5624-4e7e-b269-c1f0c3542494',noGrant='05a0b16b-28a9-45a4-8b67-d194bb591a8b';
const sourceYearId='dad77867-fa0a-4bbc-b6c9-f2077fc7f2ab',sourceClassId='ca0d2cc9-ff21-4c74-9a00-11d12cc660a8',
  targetYearId='07e86f85-7d1b-450f-9cb7-7f6d3b46ae66',targetClassId='1f138a85-fc1c-4682-a4c7-dd3cf0fcd731',
  known='c2014e67-d0ad-4fd2-8637-67cf918875cc',outside='979ced74-7d7d-4d92-81df-02ec160cb433';
const workspace=(school:string)=>'/workspace/'+school;
const home=(school:string)=>workspace(school)+'/academic-rollover-preview';
const chosen=(school:string)=>home(school)+'?'+new URLSearchParams({sourceYearId,sourceClassId,targetYearId,targetClassId});
const stats='http://127.0.0.1:8024/health/academic-rollover';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
function diagnostic(page:Page){return page.getByRole('form',{name:'Check one known learner against this preview'});}
function cohortReview(page:Page){return page.getByRole('form',{name:'Review exact cohort snapshot'});}
async function recheckCohort(page:Page){
  const form=cohortReview(page);
  const submit=form.getByRole('button',{name:'Recheck cohort for review'});
  await expect(submit).toBeDisabled();
  await form.getByRole('checkbox',{name:'Recheck the displayed cohort.'}).check();
  await submit.click();
}
type TraceRow={method:string;student?:string;expected?:string;school:string;op:string};
async function diagnose(page:Page,learner:string){
  const form=diagnostic(page);
  await form.getByLabel('Known learner ID').fill(learner);
  await expect(form.getByRole('button',{name:'Check exact eligibility only'})).toBeDisabled();
  await form.getByRole('checkbox').check();
  await form.getByRole('button',{name:'Check exact eligibility only'}).click();
}
test('authorized exact offered classes show aggregate counts only and one known diagnostic stays out of the URL',async({page,request})=>{
  await signIn(page);
  for(const school of [disabled,noGrant]){
    await page.goto(workspace(school));
    await expect(page.getByRole('link',{name:'Academic rollover preview',exact:true})).toHaveCount(0);
    expect((await page.goto(home(school)))?.status()).toBe(404);
  }
  await page.goto(workspace(guided));
  await page.getByRole('link',{name:'Academic rollover preview',exact:true}).click();
  await page.getByLabel('Source academic year').selectOption(sourceYearId);
  await page.getByLabel('Target academic year').selectOption(targetYearId);
  await page.getByRole('button',{name:'Load classes for these years'}).click();
  await page.getByLabel('Source class in 2090').selectOption(sourceClassId);
  await page.getByLabel('Target class in 2091').selectOption(targetClassId);
  await page.getByRole('button',{name:'Preview exact classes',exact:true}).click();
  const aggregate=page.getByRole('region',{name:'Exact class preview',exact:true});
  await expect(aggregate.getByText('Fictional <b>Source</b>',{exact:false})).toBeVisible();
  await expect(aggregate.locator('b')).toHaveCount(0);
  await expect(aggregate.locator('dd')).toHaveText(['6','2','1','1','1','1','0']);
  await expect(page.getByRole('button',{name:/promote|execute|export/i})).toHaveCount(0);
  await expect(cohortReview(page).getByRole('status')).toHaveCount(0);
  const before=await(await request.get(stats)).json() as TraceRow[];
  await recheckCohort(page);
  await expect(cohortReview(page).getByRole('status')).toContainText('Exceptions remain.');
  await expect(cohortReview(page).getByRole('button',{name:/approve|promote|execute/i})).toHaveCount(0);
  const after=await(await request.get(stats)).json() as TraceRow[];
  expect(after.slice(before.length).map(call=>[call.method,call.school,call.op,call.student??null])).toEqual([
    ['GET',guided,'academic-rollover/capabilities',null],
    ['GET',guided,'academic-years/'+sourceYearId+'/classes/'+sourceClassId+'/rollover-preview',null],
  ]);
  const urls:string[]=[];
  page.on('request',req=>urls.push(req.url()));
  await diagnose(page,known);
  await expect(diagnostic(page).getByRole('status')).toContainText('Matching target placement already exists');
  await expect(diagnostic(page).getByLabel('Known learner ID')).toHaveValue('');
  expect(page.url()).not.toContain(known);
  expect(urls.every(url=>!url.includes(known))).toBe(true);
  await diagnose(page,outside);
  await expect(diagnostic(page).getByRole('alert')).toContainText('No exact diagnostic');
  await expect(diagnostic(page).getByRole('status')).toHaveCount(0);
  expect((await page.goto(chosen(guided)))?.headers()['cache-control']).toContain('no-store');
  const trace=await(await request.get(stats)).json() as TraceRow[];
  expect(trace.some(call=>call.school===noGrant&&call.op==='academic-rollover/capabilities')).toBe(false);
  expect(trace.find(call=>call.student===known)?.expected).toBe('a'.repeat(64));
  expect(trace.every(call=>call.method==='GET')).toBe(true);
});
test('known scoped IDs do not add academic directory access, stale reason requires refresh and oversized cohort shows no partial data',async({page,request})=>{
  await signIn(page);
  await page.goto(home(manual));
  await expect(page.getByRole('form',{name:'Choose exact academic years'})).toHaveCount(0);
  await page.getByLabel('Known source year ID').fill(sourceYearId);
  await page.getByLabel('Known source class ID').fill(sourceClassId);
  await page.getByLabel('Known target year ID').fill(targetYearId);
  await page.getByLabel('Known target class ID').fill(targetClassId);
  await page.getByRole('button',{name:'Preview known classes'}).click();
  await diagnose(page,known);
  await expect(diagnostic(page).getByRole('alert')).toContainText('reviewed cohort preview changed');
  await expect(diagnostic(page).getByRole('status')).toHaveCount(0);
  await recheckCohort(page);
  await expect(cohortReview(page).getByRole('alert')).toContainText('The displayed preview changed');
  await expect(cohortReview(page).getByRole('status')).toHaveCount(0);
  await expect(cohortReview(page).getByRole('checkbox')).toBeDisabled();
  await expect(cohortReview(page).getByRole('link',{name:'Refresh this cohort preview'})).toHaveAttribute('href',chosen(manual));
  await diagnostic(page).getByRole('link',{name:'Refresh the exact aggregate preview'}).click();
  await expect(cohortReview(page).getByRole('alert')).toHaveCount(0);
  await recheckCohort(page);
  await expect(cohortReview(page).getByRole('status')).toContainText('Exceptions remain.');
  await diagnose(page,known);
  await expect(diagnostic(page).getByRole('status')).toContainText('Matching target placement already exists');
  await page.goto(chosen(limited));
  const oversizedPreview=page.getByRole('region',{name:'Preview unavailable',exact:true});
  await expect(oversizedPreview.getByRole('alert')).toContainText('No partial counts or learner diagnostics');
  await expect(page.getByRole('region',{name:'Exact class preview'})).toHaveCount(0);
  await expect(diagnostic(page)).toHaveCount(0);
  const trace=await(await request.get(stats)).json() as TraceRow[];
  expect(trace.some(call=>call.school===manual&&/academic-years$|\/classes$/.test(call.op))).toBe(false);
  expect(trace.filter(call=>call.school===manual&&call.student===known).map(call=>call.expected)).toEqual(['a'.repeat(64),'b'.repeat(64)]);
});
