import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
test.use({actionTimeout:20_000});
test.use({timezoneId:'America/Los_Angeles'});
const school='f90a0000-0000-4000-8000-000000000001',workspace='/workspace/'+school;
const root=workspace+'/my-operational-follow-ups';
const fixture='http://127.0.0.1:8024/health/operational-follow-ups';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const state=async(request:APIRequestContext)=>await(await request.get(fixture)).json();
const writes=async(request:APIRequestContext)=>(await state(request)).events.filter((entry:{method:string})=>entry.method!=='GET');
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function prepare(page:Page,kind='CHECK_SHARED_EQUIPMENT'){
  await page.getByRole('link',{name:'New follow-up',exact:true}).click();
  await page.getByLabel('Kind',{exact:true}).selectOption(kind);
  await page.getByLabel('Priority',{exact:true}).selectOption('HIGH');
  const due=page.getByLabel('School due date',{exact:true});
  await expect(due).toHaveValue('');
  await expect(due).toHaveAttribute('min','2026-11-27');
  await expect(due).toHaveAttribute('max','2027-02-25');
  await due.fill('2026-12-04');
  await page.getByRole('button',{name:'Review follow-up',exact:true}).click();
}
async function add(page:Page){
  const form=page.getByRole('form',{name:'Confirm exact follow-up',exact:true});
  const submit=form.getByRole('button',{name:'Add reviewed follow-up',exact:true});
  await expect(submit).toBeDisabled();
  await form.getByRole('checkbox',{name:'Confirm this follow-up',exact:true}).check();
  await submit.click();
}
async function transition(page:Page,action:'mark complete'|'dismiss',button:'Mark complete in list'|'Dismiss follow-up'){
  await page.getByRole('button',{name:'Review '+action,exact:true}).click();
  const form=page.getByRole('form',{name:'Confirm exact follow-up change',exact:true});
  await form.getByRole('checkbox',{name:'Confirm this exact change',exact:true}).check();
  await form.getByRole('button',{name:button,exact:true}).click();
}

test('affirmative native entry, own bounded keyset list, and role denial preserves workspace',async({page,request})=>{
  await set(request,{mode:'paginated',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:760});
    await page.goto(workspace);
    expect((await state(request)).events).toEqual([]);
    const entry=page.getByRole('link',{name:'My operational follow-ups',exact:true});
    await expect(entry).toBeVisible();
    await entry.click();
    const section=page.getByRole('region',{name:'Open follow-ups'});
    await expect(section.getByRole('listitem')).toHaveCount(30);
    const next=page.getByRole('link',{name:'Next page',exact:true});
    expect(await next.getAttribute('href')).not.toContain('afterId');
    await next.click();
    await expect(section.getByRole('listitem')).toHaveCount(1);
    await expect(section.getByText('Check resource return',{exact:true})).toBeVisible();
    expect((await state(request)).events.at(-1)).toMatchObject({target:'list',afterDueOn:'2026-11-27',afterId:'f90a0000-0000-4000-8000-000000000039'});
    await set(request,{mode:'denied'});
    await page.goto(workspace);
    await expect(entry).toHaveCount(0);
    await expect(page.getByRole('navigation',{name:'Workspace tools'})).toBeVisible();
    expect((await page.goto(root))?.status()).toBe(404);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('reviewed closed-code creation, fresh zone gates, and distinct final complete/dismiss operations',async({page,request})=>{
  await set(request,{mode:'enabled',reset:true});await login(page);
  try{
    expect((await page.goto(root))?.headers()['cache-control']).toContain('no-store');
    await prepare(page);
    await expect(page.getByText('Reviewed school date: 2026-11-27 (Asia/Kolkata).')).toBeVisible();
    await set(request,{changeZone:true});
    await add(page);
    await expect(page.getByRole('main').getByRole('alert')).toContainText('date, timezone or item changed');
    expect(await writes(request)).toEqual([]);
    await page.getByRole('link',{name:'Reload my follow-ups',exact:true}).click();
    await prepare(page);await add(page);
    await expect(page.getByText('Follow-up added to your private list.')).toBeVisible();
    const posted=(await writes(request))[0].body;
    expect(posted).toMatchObject({kind:'CHECK_SHARED_EQUIPMENT',priority:'HIGH',dueOn:'2026-12-04',
      expectedSchoolDay:'2026-11-27',expectedTimezone:'Asia/Singapore'});
    expect(Object.keys(posted).sort()).toEqual(['dueOn','expectedSchoolDay','expectedTimezone','kind','operationId','priority']);
    await page.getByRole('link',{name:'Open exact follow-up',exact:true}).click();
    await transition(page,'mark complete','Mark complete in list');
    await expect(page.getByText('Marked complete in your list. This is not a record of completed physical work.')).toBeVisible();
    expect((await writes(request))[1].body).toEqual({expectedRevision:1,state:'COMPLETED'});
    await page.getByRole('link',{name:'Open exact follow-up',exact:true}).click();
    await expect(page.getByRole('button',{name:'Review dismiss',exact:true})).toHaveCount(0);

    await prepare(page,'REVIEW_SUPPLY_LEVEL');await add(page);
    await page.getByRole('link',{name:'Open exact follow-up',exact:true}).click();
    await transition(page,'dismiss','Dismiss follow-up');
    await expect(page.getByText('Dismissed from your open list.')).toBeVisible();
    expect((await writes(request))[3].body).toEqual({expectedRevision:1,state:'DISMISSED'});
  }finally{await set(request,{mode:'off',reset:true});}
});
