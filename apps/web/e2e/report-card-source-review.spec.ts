import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
const id=(n:number)=>'f92a0000-0000-4000-8000-'+String(n).padStart(12,'0');
const root='/workspace/'+id(1)+'/report-cards/'+id(2)+'/'+id(3)+'/'+id(4)+'/review';
const fixture='http://127.0.0.1:8024/health/report-card-source-review';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const events=async(request:APIRequestContext)=>(await(await request.get(fixture)).json()).events;
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}

test('current released version, never later draft or family values, drives closed exam and attendance markers',async({page,request})=>{
  await set(request,{mode:'newer',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:780});
    await page.goto(root);
    await expect(page.getByRole('heading',{name:'Draft version 4',exact:true})).toBeVisible();
    expect(await events(request)).toEqual([{resource:'review'}]);
    await page.getByRole('link',{name:'Review sources for released version 2',exact:true}).click();
    await expect(page.getByRole('heading',{name:'Released version 2',exact:true})).toBeVisible();
    await expect(page.getByText('A newer released source exists',{exact:true})).toBeVisible();
    await expect(page.getByText('Not checked',{exact:true})).toBeVisible();
    await expect(page.getByRole('button',{name:'Compare captured attendance'})).toHaveCount(0);
    await expect(page.getByText('DO NOT REPEAT SYNTHETIC LEARNER')).toHaveCount(0);
    await expect(page.getByText('DO NOT REPEAT DRAFT EXAM')).toHaveCount(0);
    await expect(page.getByText('76 out of 100')).toHaveCount(0);
    await expect(page.getByRole('button',{name:/Publish|Withdraw|Download|Release/})).toHaveCount(0);
    expect(await events(request)).toEqual([{resource:'review'},{resource:'sources',version:'2'}]);
    await set(request,{mode:'withdrawn'});
    expect((await page.reload())?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByText('A captured reference was withdrawn',{exact:true})).toBeVisible();
    await set(request,{mode:'unavailable'});
    await page.reload();
    await expect(page.getByText('Source review unavailable',{exact:true})).toBeVisible();
    await expect(page.getByText('Not checked',{exact:true})).toBeVisible();
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('old released pointer and independent missing grants fail closed, with no action for unreleased report',async({page,request})=>{
  await set(request,{mode:'newer',reset:true});await login(page);
  try{
    await page.goto(root);
    await page.getByRole('link',{name:'Review sources for released version 2',exact:true}).click();
    await expect(page.getByRole('heading',{name:'Released version 2',exact:true})).toBeVisible();
    const exact=page.url();
    await set(request,{advance:true});
    expect((await page.goto(exact))?.status()).toBe(404);
    expect((await events(request)).at(-1)).toEqual({resource:'sources',version:'2'});
    await page.goto(root);
    await expect(page.getByRole('link',{name:'Review sources for released version 3',exact:true})).toBeVisible();
    for(const mode of ['academic-read-only','draft-only']){
      const before=(await events(request)).filter((entry:{resource:string})=>entry.resource==='sources').length;
      await set(request,{mode});
      expect((await page.goto(exact))?.status()).toBe(404);
      expect((await events(request)).filter((entry:{resource:string})=>entry.resource==='sources').length).toBe(before);
      await page.goto(root);
      await expect(page.getByRole('link',{name:/Review sources for released version/})).toHaveCount(0);
    }
    await set(request,{mode:'no-release'});
    await page.goto(root);
    await expect(page.getByRole('link',{name:/Review sources for released version/})).toHaveCount(0);
  }finally{await set(request,{mode:'off',reset:true});}
});


test('attendance checks are deliberate, exact and distinct from passive review',async({page,request})=>{
  await set(request,{mode:'captured-match',reset:true});await login(page);
  try{
    await page.goto(root);
    await page.getByRole('link',{name:'Review sources for released version 2',exact:true}).click();
    await expect(page.getByText('Not checked',{exact:true})).toBeVisible();
    const passive=page.url();
    expect(await events(request)).toEqual([{resource:'review'},{resource:'sources',version:'2'}]);
    const button=page.getByRole('button',{name:'Compare captured attendance',exact:true});
    await button.click();
    await expect(page.getByText('Captured attendance rows match',{exact:true})).toBeVisible();
    expect(new URL(page.url()).searchParams.get('compareAttendance')).toBe('true');
    const exact=page.url();
    expect((await events(request)).at(-1)).toEqual({resource:'sources',version:'2',compareAttendance:true});
    for(const [mode,marker] of [['captured-differ','Captured attendance rows differ'],['comparison-unavailable','Attendance comparison unavailable'],['legacy-attendance','Not versioned']]){
      await page.getByRole('link',{name:'Back to source review without comparing'}).click();
      await expect(page.getByText('Not checked',{exact:true})).toBeVisible();
      expect((await events(request)).at(-1)).toEqual({resource:'sources',version:'2'});
      await set(request,{mode});
      await button.click();
      await expect(page.getByText(marker,{exact:true})).toBeVisible();
    }
    await set(request,{mode:'attendance-not-included'});
    await page.goto(passive);
    await expect(page.getByRole('heading',{name:'Attendance source review'})).toBeVisible();
    await expect(page.getByText('Not included',{exact:true})).toBeVisible();
    await expect(button).toHaveCount(0);
    await set(request,{mode:'newer'});
    const count=(await events(request)).length;
    expect((await page.goto(exact))?.status()).toBe(404);
    expect((await events(request)).length).toBe(count);
    await set(request,{mode:'captured-match',advance:true});
    expect((await page.goto(exact))?.status()).toBe(404);
    expect((await events(request)).at(-1)).toEqual({resource:'sources',version:'2',compareAttendance:true});
  }finally{await set(request,{mode:'off',reset:true});}
});

test('incomplete passive source response makes no exam claim and retries only the exact released version',async({page,request})=>{
  await set(request,{mode:'captured-match',reset:true});await login(page);
  try{
    await page.goto(root);
    await page.getByRole('link',{name:'Review sources for released version 2',exact:true}).click();
    await expect(page.getByText('A newer released source exists',{exact:true})).toBeVisible();
    const passive=page.url();
    const exactRead={resource:'sources',version:'2'};
    expect(await events(request)).toEqual([{resource:'review'},exactRead]);
    for(const mode of ['passive-pending','passive-partial']){
      await set(request,{mode});
      const before=(await events(request)).length;
      const response=await page.goto(passive);
      expect(response?.status()).toBe(200);
      expect(response?.headers()['cache-control']).toContain('no-store');
      await expect(page.getByRole('heading',{name:'Released report sources temporarily unavailable',exact:true})).toBeVisible();
      await expect(page.getByText('A newer released source exists',{exact:true})).toHaveCount(0);
      await expect(page.getByRole('heading',{name:'Exam source references',exact:true})).toHaveCount(0);
      await expect(page.getByRole('button',{name:'Compare captured attendance',exact:true})).toHaveCount(0);
      const retry=page.getByRole('link',{name:'Retry this released source review',exact:true});
      const href=await retry.getAttribute('href');
      expect(href).toBeTruthy();
      expect(new URL(href!,passive).href).toBe(passive);
      await expect(page.getByRole('link',{name:'Back to exact report review',exact:true})).toHaveAttribute('href',root);
      expect((await events(request)).slice(before)).toEqual([exactRead]);
    }

    await set(request,{mode:'captured-match'});
    await page.getByRole('link',{name:'Retry this released source review',exact:true}).click();
    await expect(page.getByText('A newer released source exists',{exact:true})).toBeVisible();
    await expect(page.getByText('Not checked',{exact:true})).toBeVisible();
    await expect(page.getByRole('button',{name:'Compare captured attendance',exact:true})).toBeVisible();
    expect(await events(request)).toEqual([{resource:'review'},exactRead,exactRead,exactRead,exactRead]);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('source inspection and explicit attendance comparison return to the same authorized cohort and roster page',async({page,request})=>{
  expect((await set(request,{mode:'captured-match-roster',reset:true})).ok()).toBeTruthy();
  try{
    await login(page);
    await page.goto('/workspace/'+id(1));
    await page.getByRole('link',{name:'Report card review',exact:true}).click();
    await page.getByRole('navigation',{name:'Report-card class and term pages'}).getByRole('link',{name:'Next page'}).click();
    await page.getByRole('link',{name:'View class roster: Synthetic report class, Section A, Synthetic report term, Synthetic report year', exact: true}).click();
    const learner=page.getByRole('link',{name:'Review report card for DO NOT REPEAT SYNTHETIC LEARNER',exact:true});
    await expect(learner).toHaveCount(0);
    await page.getByRole('navigation',{name:'Report-card roster pages'}).getByRole('link',{name:'Next page'}).click();
    await expect(learner).toBeVisible();
    const selectedRoster=new URL(page.url());
    for(const key of ['cohort','cohortAfter','after'])expect(selectedRoster.searchParams.has(key)).toBe(true);

    await learner.click();
    await expect(page.getByRole('heading',{name:'Review report card',exact:true})).toBeVisible();
    const selectedReview=new URL(page.url());
    expect(selectedReview.pathname).toBe(root);
    expect(selectedReview.searchParams.has('reviewRoster')).toBe(true);
    await page.getByRole('link',{name:'Review sources for released version 2',exact:true}).click();
    await expect(page.getByText('Not checked',{exact:true})).toBeVisible();
    const passive=new URL(page.url());
    expect(passive.searchParams.has('review')).toBe(true);
    expect(passive.searchParams.get('reviewRoster')===selectedReview.searchParams.get('reviewRoster')).toBe(true);
    expect(await events(request)).toEqual([{resource:'review'},{resource:'sources',version:'2'}]);

    await page.getByRole('button',{name:'Compare captured attendance',exact:true}).click();
    await expect(page.getByText('Captured attendance rows match',{exact:true})).toBeVisible();
    const compared=new URL(page.url());
    expect(compared.searchParams.get('compareAttendance')).toBe('true');
    expect(compared.searchParams.get('review')===passive.searchParams.get('review')).toBe(true);
    expect(compared.searchParams.get('reviewRoster')===passive.searchParams.get('reviewRoster')).toBe(true);
    await page.getByRole('link',{name:'Back to source review without comparing',exact:true}).click();
    await expect(page.getByText('Not checked',{exact:true})).toBeVisible();
    await expect(page).toHaveURL(passive.href);
    await page.getByRole('link',{name:'Back to exact report review',exact:true}).click();
    await expect(page).toHaveURL(selectedReview.href);
    await page.getByRole('link',{name:'Back to class report roster',exact:true}).click();
    await expect(page).toHaveURL(selectedRoster.href);
    await expect(learner).toBeVisible();
    await expect(page.getByRole('link',{name:'Review report card for Synthetic roster learner 1',exact:true})).toHaveCount(0);
    expect(await events(request)).toEqual([{resource:'review'},{resource:'sources',version:'2'},
      {resource:'sources',version:'2',compareAttendance:true},{resource:'sources',version:'2'},{resource:'review'}]);
  }finally{await set(request,{mode:'off',reset:true});}
});
