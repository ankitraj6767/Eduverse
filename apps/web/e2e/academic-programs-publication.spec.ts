import {expect,test,type Page} from '@playwright/test';

const school='/workspace/044cc0f1-3614-486a-9085-a8dd7f303002',review=school+'/academic-programs-publication';
const control='http://127.0.0.1:8024/health/academic-programs-publication';
async function signIn(page:Page,baseURL:string,name='fixture-programs-publisher'){
  await page.context().addCookies([{name,value:'enabled',url:baseURL,httpOnly:true,sameSite:'Lax'}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page).toHaveURL(baseURL+'/workspace');
  await expect(page.getByRole('link',{name:/Fictional Programs (Publisher|Editor) School/})).toBeVisible();
}
async function publish(page:Page){
  await page.getByRole('checkbox',{name:'I reviewed this draft and confirm making it public.'}).check();
  await page.getByRole('button',{name:'Publish reviewed draft'}).click();
}

test('publisher confirms exact reviewed revisions and can withdraw with private branding',async({page,baseURL,request})=>{
  expect((await request.post(control,{data:'baseline'})).ok()).toBeTruthy();
  await signIn(page,baseURL!);
  await page.getByRole('link',{name:/Fictional Programs Publisher School/}).click();
  await expect(page.getByRole('link',{name:'View private Academic Programs draft'})).toHaveCount(0);
  await page.getByRole('link',{name:'Review Academic Programs publication'}).click();
  await expect(page).toHaveURL(baseURL+review);
  await expect(page.getByText('Publication revision 2. Currently published draft revision 3.')).toBeVisible();
  await expect(page.getByRole('heading',{name:'Fictional review draft'})).toBeVisible();
  await page.getByRole('button',{name:'Publish reviewed draft'}).click();
  expect((await (await request.get(control)).json()).records.every((row:{method:string})=>row.method==='GET')).toBeTruthy();
  await publish(page);
  await expect(page.getByRole('status')).toContainText('The reviewed draft was published and the publication was confirmed.');
  expect((await (await request.get(control)).json()).records.slice(-3)).toEqual([
    {method:'GET'},{method:'PUT',action:'publish',body:{expectedPublicationRevision:2,expectedDraftRevision:5}},{method:'GET'}]);

  expect((await request.post(control,{data:'private-brand'})).ok()).toBeTruthy();
  await page.getByRole('link',{name:'Reload publication review'}).click();
  await expect(page.getByRole('button',{name:'Publish reviewed draft'})).toHaveCount(0);
  await page.getByRole('checkbox',{name:'I reviewed the current published revision and confirm withdrawing it.'}).check();
  await page.getByRole('button',{name:'Withdraw published revision'}).click();
  await expect(page.getByRole('status')).toContainText('The reviewed publication was withdrawn and the withdrawal was confirmed.');
  const withdrawn=await (await request.get(control)).json();
  expect(withdrawn.records.slice(-3)).toEqual([
    {method:'GET'},{method:'PUT',action:'withdraw',body:{expectedPublicationRevision:2,expectedDraftRevision:3}},{method:'GET'}]);
  expect(withdrawn.publishedDraftRevision).toBeNull();
});

test('stale draft prevents the write and an unverified readback never announces success',async({page,baseURL,request})=>{
  expect((await request.post(control,{data:'baseline'})).ok()).toBeTruthy();
  await signIn(page,baseURL!);
  await page.goto(review);
  await expect(page.getByRole('heading',{name:'Fictional review draft'})).toBeVisible();
  expect((await request.post(control,{data:'stale'})).ok()).toBeTruthy();
  await publish(page);
  await expect(page.getByRole('status')).toContainText('This action is no longer available as reviewed.');
  expect((await (await request.get(control)).json()).records.every((row:{method:string})=>row.method==='GET')).toBeTruthy();
  expect((await request.post(control,{data:'unknown-readback'})).ok()).toBeTruthy();
  await page.getByRole('link',{name:'Reload publication review'}).click();
  await publish(page);
  await expect(page.getByRole('status')).toContainText('The change could not be confirmed.');
  const trace=await (await request.get(control)).json();
  expect(trace.records.filter((row:{method:string})=>row.method==='PUT')).toHaveLength(1);
  expect(trace.records.at(-1)).toEqual({method:'GET'});
});

test('draft author cannot review publication on their own or another school',async({page,baseURL})=>{
  await signIn(page,baseURL!,'fixture-programs-editor');
  await page.getByRole('link',{name:/Fictional Programs Editor School/}).click();
  await expect(page.getByRole('link',{name:'Review Academic Programs publication'})).toHaveCount(0);
  expect((await page.goto(review))?.status()).toBe(404);
  expect((await page.goto('/workspace/044cc0f1-3614-486a-9085-a8dd7f303001/academic-programs-publication'))?.status()).toBe(404);
  await expect(page.getByRole('heading',{name:'Fictional review draft'})).toHaveCount(0);
});
