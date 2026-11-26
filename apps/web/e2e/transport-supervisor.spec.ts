import {expect,test} from '@playwright/test';
const assigned='/workspace/5a7d6274-3f9c-4745-98b4-1dd80653a4ea';
const noGrant='/workspace/d3826176-32f9-41c7-b32b-578d208d9251';
const actual='/a6c71d66-d01b-4c02-b331-50dfb028786d';
const sibling='/c6bc2ad3-d390-4b67-8b32-22e66a175dad';
const foreign='/workspace/18fb5383-c059-4782-b33f-052a73d8f850';
const child='/students/514005f7-dc28-4b7d-a6d9-920b435696fd/transport';
const base='/transport-routes';
const stats='http://127.0.0.1:8024/health/transport-supervisor';
test.describe.configure({timeout:120_000});
test('route supervisor can view only the exact published grant until revoked, with no authoring or learner access',async({page,request})=>{
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  await page.goto(noGrant);
  await expect(page.getByRole('link',{name:'Staff transport routes'})).toHaveCount(0);
  expect((await page.goto(noGrant+base))?.status()).toBe(404);
  expect((await page.goto(foreign+base+actual))?.status()).toBe(404);
  expect((await page.goto(assigned+child))?.status()).toBe(404);

  await page.setViewportSize({width:320,height:820});
  await page.goto(assigned);
  await page.getByRole('link',{name:'Staff transport routes'}).click();
  await expect(page.getByText('Your account can view only published routes assigned to you.')).toBeVisible();
  await expect(page.getByRole('link',{name:'Published assigned route'})).toBeVisible();
  await expect(page.getByText('Same-school unrelated route')).toHaveCount(0);
  await expect(page.getByRole('form',{name:'Create route draft'})).toHaveCount(0);
  expect((await page.goto(assigned+base+sibling))?.status()).toBe(404);
  await page.goto(assigned+base);
  await page.getByRole('link',{name:'Published assigned route'}).click();
  await expect(page.getByRole('heading',{name:'1. Assigned stop fixture'})).toBeVisible();
  await expect(page.getByText('Read-only access to this assigned route.',{exact:false})).toBeVisible();
  await expect(page.getByRole('form',{name:'Review route archival'})).toHaveCount(0);
  await expect(page.getByText('Edit stop 1',{exact:true})).toHaveCount(0);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);

  const source=await page.goto(assigned+base+actual);
  expect(source?.headers()['cache-control']).toContain('no-store');
  try{
    expect((await request.post(stats,{data:{active:false}})).ok()).toBeTruthy();
    expect((await page.reload())?.status()).toBe(404);
    await expect(page.getByText('Assigned stop fixture',{exact:false})).toHaveCount(0);
    expect((await page.goto(assigned+base))?.status()).toBe(404);
    await page.goto(assigned);
    await expect(page.getByRole('link',{name:'Staff transport routes'})).toHaveCount(0);
  }finally{await request.post(stats,{data:{active:true}});}
});
