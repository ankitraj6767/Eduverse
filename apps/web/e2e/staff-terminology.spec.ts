import {expect,test,type Page} from '@playwright/test';
const english='f3d30d67-d8cb-4995-a37c-1b2c6f8bed1a',fallback='bab49362-f891-440a-8e70-bc5acc124c61',
  off='cd7af69c-1f8b-4c1a-aa11-1b1fd42bb962',noGrant='f759c5f8-bed4-4603-9c13-3cc0befc8e24',
  localeChange='5dcacf2e-97c5-428b-91a2-a9f67b6f4e4d';
const year='6e86e327-dd64-4d67-93eb-49f2057bf087',classId='c8ced789-ec4f-443c-b1ec-413460579149';
const workspace=(school:string)=>'/workspace/'+school;
const settings=(school:string)=>workspace(school)+'/staff-terminology';
const schoolYear=(school:string)=>workspace(school)+'/academics?year='+year;
const stats='http://127.0.0.1:8024/health/staff-terminology';
type Trace={school:string;op:string;method:string;body?:object}[];
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function review(page:Page){
  await page.getByLabel('Class term').selectOption('YEAR_GROUP');
  await page.getByLabel('Section term').selectOption('DIVISION');
  await page.getByRole('button',{name:'Review exact terminology changes'}).click();
}
const form=(page:Page)=>page.getByRole('form',{name:'Save reviewed staff academic terminology'});
test('reviewed vocabulary updates only labels in private Academics and keeps fields and identifiers intact',async({page,request})=>{
  await signIn(page);
  await page.goto(workspace(english));
  await page.getByRole('link',{name:'Staff academic terminology',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Staff academic terminology'})).toBeVisible();
  await review(page);
  await expect(form(page)).toContainText('School locale en-IN · Terminology revision 0');
  await expect(form(page).getByRole('button',{name:'Save reviewed display terms'})).toBeDisabled();
  await form(page).getByRole('checkbox').check();
  await form(page).getByRole('button',{name:'Save reviewed display terms'}).click();
  await expect(form(page).getByRole('status')).toContainText('Academic records and public branding did not change');
  await page.getByRole('link',{name:'Open Academic setup'}).click();
  await page.getByRole('link',{name:'View year groups for Fictional 2090'}).click();
  await expect(page.getByRole('heading',{name:'Year groups',exact:true})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Year group and division list'})).toBeVisible();
  await expect(page.getByText('Division A',{exact:true})).toBeVisible();
  await expect(page.getByLabel('Year group name')).toHaveAttribute('name','label');
  await expect(page.getByLabel('Division',{exact:true})).toHaveAttribute('name','section');
  await expect(page.getByRole('link',{name:'Class agenda for Fictional Room 5 section A'})).toBeVisible();
  await page.goto(schoolYear(english)+'&class='+classId);
  await expect(page.getByRole('heading',{name:'Fictional Room 5 · A',exact:true})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Class roster',exact:true})).toBeVisible();
  const trace=await(await request.get(stats)).json() as Trace;
  expect(trace.filter(call=>call.school===english&&call.method==='PUT').map(call=>call.body)).toEqual([{
    expectedRevision:0,expectedSchoolLocale:'en-IN',classTerm:'YEAR_GROUP',sectionTerm:'DIVISION',
  }]);
});
test('unsupported locale, disabled module and denied grant retain built-ins; stale locale does not submit',async({page,request})=>{
  await signIn(page);
  expect((await page.goto(settings(fallback)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByText('Configured choices: Cohort and Group.',{exact:true})).toBeVisible();
  await expect(page.getByText('no translation is performed.',{exact:false})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Configure staff display terms'})).toHaveCount(0);
  for(const school of [fallback,off,noGrant]){
    await page.goto(schoolYear(school));
    await expect(page.getByRole('heading',{name:'Classes',exact:true})).toBeVisible();
    await expect(page.getByText('Section A',{exact:true})).toBeVisible();
  }
  for(const school of [off,noGrant])expect((await page.goto(settings(school)))?.status()).toBe(404);

  await page.goto(settings(localeChange));
  await review(page);
  await form(page).getByRole('checkbox').check();
  await form(page).getByRole('button',{name:'Save reviewed display terms'}).click();
  await expect(form(page).getByRole('alert')).toContainText('school locale or terminology revision changed');
  const trace=await(await request.get(stats)).json() as Trace;
  expect(trace.some(call=>call.school===noGrant&&call.op==='staff-terminology')).toBe(false);
  expect(trace.some(call=>call.school===localeChange&&call.method==='PUT')).toBe(false);
});
