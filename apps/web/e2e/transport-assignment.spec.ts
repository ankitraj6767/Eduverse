import {expect,test,type Page} from '@playwright/test';
const school='/workspace/f5f5b648-550e-4728-8615-af2c3095cc0e';
const noStudent='/workspace/c9ecb98d-e754-4888-aa54-97f58c73a7a6';
const ordinary='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const pupil='/students/514005f7-dc28-4b7d-a6d9-920b435696fd';
const notEligible='/students/9810b68e-ca37-484a-8da9-10fdcdc672c4';
const knownPupil='/students/f4140406-c255-4030-832e-9e09760a5dbc';
const route='ab1133d0-e61b-4a8e-b5e9-f2b04404eb14';
const foreignRoute='b48222cb-51d7-4c0e-8493-3e4212a7f692';
const base=school+pupil+'/transport';
const stats='http://127.0.0.1:8024/health/staff-transport-assignment';
test.describe.configure({timeout:120_000});
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('staff need both exact grants; ineligible student does not query route choices',async({page,request})=>{
  await login(page);
  const data=async()=>await(await request.get(stats)).json();
  const before=await data();
  expect((await page.goto(noStudent+pupil+'/transport'))?.status()).toBe(404);
  await page.goto(ordinary+knownPupil);
  await expect(page.getByRole('link',{name:'Transport assignment'})).toHaveCount(0);
  expect((await page.goto(ordinary+knownPupil+'/transport'))?.status()).toBe(404);
  await page.goto(school+notEligible+'/transport');
  await expect(page.getByText('A current academic placement is required',{exact:false})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Choose a published route'})).toHaveCount(0);
  expect(await data()).toEqual(before);
});
test('assignment-only operator previews one student and published stop, rejects stale replacement, and revokes exact id idempotently',async({page,context,request})=>{
  await login(page);
  await page.setViewportSize({width:320,height:820});
  expect((await page.goto(school+'/transport-routes'))?.status()).toBe(404);
  await page.goto(school+pupil);
  await page.getByRole('link',{name:'Transport assignment'}).click();
  await expect(page.getByRole('heading',{name:'Student transport assignment',level:1})).toBeVisible();
  const events=async()=>(await(await request.get(stats)).json()) as {event:string;record?:string}[];
  const baseline=(await events()).filter((item)=>item.event==='stops').length;
  const invalid=await context.newPage();
  expect((await invalid.goto(base+'?route='+foreignRoute))?.status()).toBe(404);
  expect((await events()).filter((item)=>item.event==='stops')).toHaveLength(baseline);
  await invalid.close();
  await page.getByRole('link',{name:'Select route Fictional assignment route'}).click();
  const form=page.getByRole('form',{name:'Review exact stop assignment'});
  await expect(form.getByRole('button',{name:'Assign reviewed stop'})).toBeDisabled();
  await form.getByLabel('Select ordered stop').selectOption({label:'1. Fictional east gate'});
  await expect(form.getByText('07:15',{exact:true})).toBeVisible();
  await expect(form.getByText('Fictional Student A',{exact:false})).toBeVisible();
  await form.getByLabel('I confirm this exact student, published route, and stop.').check();
  await form.getByLabel('Select ordered stop').selectOption({label:'2. Fictional south gate'});
  await expect(form.getByRole('button',{name:'Assign reviewed stop'})).toBeDisabled();
  await expect(form.getByText('16:00',{exact:true})).toBeVisible();
  const direct=await page.request.get(base+'?route='+route);
  expect(direct.ok()).toBeTruthy();
  expect(await direct.text()).not.toMatch(/never-show-another-student|PRIVATE-ASSIGNMENT-/);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
  const delayed=await context.newPage();
  expect((await delayed.goto(base+'?route='+route))?.headers()['cache-control']).toContain('no-store');
  const oldForm=delayed.getByRole('form',{name:'Review exact stop assignment'});
  await oldForm.getByLabel('Select ordered stop').selectOption({label:'1. Fictional east gate'});
  await oldForm.getByLabel('I confirm this exact student, published route, and stop.').check();

  await form.getByLabel('I confirm this exact student, published route, and stop.').check();
  await form.getByRole('button',{name:'Assign reviewed stop'}).click();
  const active=page.getByRole('region',{name:'Current assignment'});
  await expect(active.getByText('Stop: Fictional south gate',{exact:true})).toBeVisible();
  await expect(active.getByText('Asia/Kolkata',{exact:true})).toBeVisible();
  await oldForm.getByRole('button',{name:'Assign reviewed stop'}).click();
  await expect(oldForm.getByRole('alert')).toContainText('changed');
  expect((await events()).filter((item)=>item.event==='assigned')).toHaveLength(1);

  await delayed.goto(base);
  for(const tab of [page,delayed]) {
    await tab.getByText('Review revocation',{exact:true}).click();
    const revoke=tab.getByRole('form',{name:'Revoke exact stop assignment'});
    await expect(revoke.getByRole('button',{name:'Revoke reviewed assignment'})).toBeDisabled();
    await revoke.getByLabel('I confirm revocation of this exact student’s stop assignment.').check();
  }
  for(const tab of [page,delayed]) {
    await tab.getByRole('button',{name:'Revoke reviewed assignment'}).click();
    await expect(tab.getByText('No active transport assignment for this student.')).toBeVisible();
  }
  const assigned=(await events()).filter((item)=>item.event==='assigned');
  expect((await events()).filter((item)=>item.event==='revoked')).toEqual([{event:'revoked',record:assigned[0].record}]);
  expect((await events()).filter((item)=>item.event==='revoke-replayed')).toEqual([{event:'revoke-replayed',record:assigned[0].record}]);
  await delayed.close();
});
