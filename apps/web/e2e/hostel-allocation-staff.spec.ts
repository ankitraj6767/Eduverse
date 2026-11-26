import {expect,test,type Page} from '@playwright/test';
const school='ae0730f0-d138-4c0e-aa3d-f95aa35c7891',noStudent='f6a44840-d619-4faf-a3d7-81c9b8601736',
  reader='f326a11c-a8ae-49bf-ae39-ef197e1c846a',disabled='56de762d-5804-4bc0-a790-1edc318a8d7b';
const learner='bb94445d-9ef6-41db-9f94-d06856669ae6',unplaced='bed09640-5637-4b95-aeea-cf9c3a0dcc7f',
  other='d4462995-1d82-456d-94de-825f69d1444e';
const exact=(campus=school,student=learner)=>'/workspace/'+campus+'/students/'+student;
const board=(campus=school,student=learner)=>exact(campus,student)+'/hostel';
const firstBed='Review bed Fictional Elm Hall · Fictional Room 1 · B-01';
const stats='http://127.0.0.1:8024/health/staff-hostel-allocations';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('only a known authorized student opens the optional boarding control; ineligible does not open bed list',async({page,request})=>{
  await signIn(page);
  await request.post(stats,{data:{reset:true}});
  for(const campus of [reader,disabled]){
    await page.goto(exact(campus));
    await expect(page.getByRole('link',{name:'Hostel allocation',exact:true})).toHaveCount(0);
    expect((await page.goto(board(campus)))?.status()).toBe(404);
  }
  expect((await page.goto(board(noStudent)))?.status()).toBe(404);
  expect((await page.goto(board(school,'24366b2b-dded-4199-9cae-092bc0e9a752')))?.status()).toBe(404);
  await page.goto(exact(school,unplaced));
  await page.getByRole('link',{name:'Hostel allocation',exact:true}).click();
  await expect(page.getByText('A current academic placement is required',{exact:false})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Available beds'})).toHaveCount(0);
  const events=(await(await request.get(stats)).json()) as {event:string;tenant:string}[];
  expect(events.filter(({event})=>event==='options')).toEqual([]);
  expect(events.find(({tenant})=>tenant===noStudent)).toBeUndefined();
});
test('review selects one available exact bed, stale selection stops mutation, and release replays only the exact allocation',async({page,context,request})=>{
  await signIn(page);
  await request.post(stats,{data:{reset:true}});
  expect((await page.goto(board()))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByText('Fictional Different Learner')).toHaveCount(0);
  await page.getByRole('link',{name:'Next page'}).click();
  await expect(page.getByRole('link',{name:'Review bed Fictional Elm Hall · Fictional Room 1 · B-23'})).toBeVisible();
  await page.getByRole('link',{name:'First page'}).click();
  await page.getByRole('link',{name:firstBed,exact:true}).click();
  const create=page.getByRole('form',{name:'Allocate exact hostel bed'});
  await expect(create.getByText('Fictional Boarding Learner (BOARD-001)',{exact:false})).toBeVisible();
  await expect(create.getByRole('button',{name:'Allocate reviewed bed'})).toBeDisabled();
  await create.getByRole('checkbox').check();
  await request.post(stats,{data:{unavailable:true}});
  await create.getByRole('button',{name:'Allocate reviewed bed'}).click();
  await expect(create.getByRole('alert')).toContainText('bed availability changed');
  expect((await(await request.get(stats)).json()).filter(({event}:{event:string})=>event==='allocated')).toEqual([]);
  await request.post(stats,{data:{unavailable:false}});
  await create.getByRole('link',{name:'Reload exact hostel allocation'}).click();
  await page.getByRole('link',{name:firstBed,exact:true}).click();
  await create.getByRole('checkbox').check();
  await create.getByRole('button',{name:'Allocate reviewed bed'}).click();
  await expect(page.getByText('Allocated 2026-11-26 (school local).')).toBeVisible();
  await expect(page.getByRole('heading',{name:'Available beds'})).toHaveCount(0);

  const unrelated=await context.newPage();
  await unrelated.goto(board(school,other));
  await expect(unrelated.getByRole('link',{name:firstBed,exact:true})).toHaveCount(0);
  await expect(unrelated.getByText('Fictional Boarding Learner')).toHaveCount(0);
  await unrelated.close();

  const prior=await context.newPage();
  await prior.goto(board());
  for(const tab of [page,prior]){
    await tab.getByText('Review release',{exact:true}).click();
    const release=tab.getByRole('form',{name:'Release exact hostel allocation'});
    await expect(release.getByRole('button',{name:'Release reviewed bed'})).toBeDisabled();
    await release.getByRole('checkbox').check();
  }
  await page.getByRole('button',{name:'Release reviewed bed'}).click();
  await expect(page.getByText('No active hostel allocation for this student.')).toBeVisible();
  await prior.getByRole('button',{name:'Release reviewed bed'}).click();
  await expect(prior.getByText('No active hostel allocation for this student.')).toBeVisible();
  const changes=(await(await request.get(stats)).json()).filter(({event}:{event:string})=>['allocated','released','replayed'].includes(event));
  expect(changes.map(({event}:{event:string})=>event)).toEqual(['allocated','released','replayed']);
  expect(new Set(changes.map(({id,student}:{id:string;student:string})=>id+student)).size).toBe(1);
});
