import {expect,test,type BrowserContext,type Page} from '@playwright/test';
const school='2f35157e-15f9-41fb-8bea-e7091c7f707d',off='67cd4bd1-8ce6-4fa6-9672-a7f812a8102c',
  learner='91748b40-e8ce-4c41-974b-bfcc798272f2',unplaced='2a867359-b53a-4750-b1e4-729c845d8659';
const issuer='http://127.0.0.1:8024',stats=issuer+'/health/staff-certificates';
const student=(tenant=school,studentId=learner)=>'/workspace/'+tenant+'/students/'+studentId;
const workflow=(tenant=school,studentId=learner)=>student(tenant,studentId)+'/certificates';
test.describe.configure({timeout:120_000});
async function signIn(context:BrowserContext,page:Page,actor:'drafter'|'reviewer'|'publisher'){
  await context.addCookies([{name:'fixture-certificate-staff',value:actor,url:issuer}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('default-off navigation and exact current placement controls never broaden access',async({page,context,request})=>{
  await signIn(context,page,'drafter');
  await page.goto(student(off));
  await expect(page.getByRole('link',{name:'Bonafide certificates'})).toHaveCount(0);
  expect((await page.goto(workflow(off)))?.status()).toBe(404);
  expect((await page.goto(workflow(school,'8e1be050-45f0-4021-897e-367af07696a4')))?.status()).toBe(404);
  await page.goto(student());
  await expect(page.getByRole('link',{name:'Bonafide certificates'})).toBeVisible();
  const events=(await(await request.get(stats)).json()).map(({event}:{event:string})=>event);
  expect(events).toEqual(['capabilities']);
  await page.getByRole('link',{name:'Bonafide certificates'}).click();
  await expect(page.getByRole('heading',{name:'Student certificate workflow'})).toBeVisible();
  const form=page.getByRole('form',{name:'Draft exact Bonafide certificate metadata'});
  await expect(form.getByRole('button',{name:'Create reviewed private draft'})).toBeDisabled();
  await expect(form.getByLabel('Current academic placement').locator('option')).toHaveCount(2);
  await page.goto(workflow(school,unplaced));
  await expect(page.getByText('No current academic-year placement is available',{exact:false})).toBeVisible();
  await expect(form).toHaveCount(0);
});
test('three distinct identities draft approve and release an exact revision; stale release and withdrawal stay private',async({page,context,browser,baseURL,request})=>{
  await signIn(context,page,'drafter');
  await page.goto(workflow());
  const draft=page.getByRole('form',{name:'Draft exact Bonafide certificate metadata'});
  await draft.getByLabel('Current academic placement').selectOption({label:'Fictional current year · Fictional certificate class · Section A'});
  await draft.getByLabel('Certificate reference').fill('  bona/f-001  ');
  await expect(draft.getByText('BONA/F-001',{exact:false})).toBeVisible();
  await draft.getByRole('checkbox').check();
  await draft.getByLabel('Certificate reference').fill('bona/f-001');
  await expect(draft.getByRole('button',{name:'Create reviewed private draft'})).toBeDisabled();
  await draft.getByRole('checkbox').check();
  await draft.getByRole('button',{name:'Create reviewed private draft'}).click();
  await draft.getByRole('link',{name:'Open the created draft'}).click();
  const exact=page.url();
  await expect(page.getByText('Private draft',{exact:false})).toBeVisible();
  await expect(page.getByRole('form',{name:'Approve private draft'})).toHaveCount(0);
  expect((await page.goto(exact.replace(learner,unplaced)))?.status()).toBe(404);
  await page.goto(exact);
  await expect(page.getByRole('heading',{name:'Reference BONA/F-001'})).toBeVisible();

  const reviewer=await browser.newContext({baseURL}),publisher=await browser.newContext({baseURL});
  const reviewTab=await reviewer.newPage(),publishTab=await publisher.newPage();
  await signIn(reviewer,reviewTab,'reviewer');
  await signIn(publisher,publishTab,'publisher');
  expect((await reviewTab.goto(exact))?.headers()['cache-control']).toContain('no-store');
  await expect(reviewTab.getByRole('form',{name:'Draft exact Bonafide certificate metadata'})).toHaveCount(0);
  const approval=reviewTab.getByRole('form',{name:'Approve private draft'});
  await expect(approval.getByRole('button',{name:'Approve private draft'})).toBeDisabled();
  await approval.getByRole('checkbox').check();
  await approval.getByRole('button',{name:'Approve private draft'}).click();
  await expect(reviewTab.getByText('Approved · still private',{exact:false})).toBeVisible();
  await expect(reviewTab.getByRole('form',{name:'Release reviewed metadata'})).toHaveCount(0);
  await page.goto(exact);
  await expect(page.getByRole('form',{name:'Release reviewed metadata'})).toHaveCount(0);

  const second=await publisher.newPage();
  for(const tab of [publishTab,second]){
    await tab.goto(exact);
    const release=tab.getByRole('form',{name:'Release reviewed metadata'});
    await expect(release.getByRole('button',{name:'Release reviewed metadata'})).toBeDisabled();
    await release.getByRole('checkbox').check();
  }
  await publishTab.getByRole('button',{name:'Release reviewed metadata'}).click();
  await expect(publishTab.getByText('Released in Eduverse',{exact:false})).toBeVisible();
  await second.getByRole('button',{name:'Release reviewed metadata'}).click();
  await expect(second.getByRole('main').getByRole('alert')).toContainText('review revision');
  const withdrawal=publishTab.getByRole('form',{name:'Withdraw reviewed metadata'});
  await withdrawal.getByRole('checkbox').check();
  await withdrawal.getByRole('button',{name:'Withdraw reviewed metadata'}).click();
  await expect(publishTab.getByText('This withdrawn record is final.')).toBeVisible();
  await expect(publishTab.getByRole('heading',{name:'Reference BONA/F-001'})).toBeVisible();
  await expect(publishTab.getByText('Fictional current year',{exact:true})).toBeVisible();
  await expect(publishTab.getByText('Issued 2026-11-27 (school local).')).toBeVisible();
  const changes=(await(await request.get(stats)).json()).filter(({event}:{event:string})=>['draft','approval','release','withdrawal'].includes(event));
  expect(changes.map(({event,actor,expectedRevision}:{event:string;actor:string;expectedRevision?:number})=>[event,actor,expectedRevision??null]))
    .toEqual([['draft','drafter',null],['approval','reviewer',0],['release','publisher',1],['withdrawal','publisher',2]]);
  expect(new Set(changes.map(({id}:{id:string})=>id)).size).toBe(1);
  await reviewer.close();
  await publisher.close();
});
