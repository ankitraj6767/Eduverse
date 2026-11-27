import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
const school='f88a0000-0000-4000-8000-000000000001';
const workspace='/workspace/'+school,settings=workspace+'/workspace-quick-links';
const fixture='http://127.0.0.1:8024/health/workspace-quick-links';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const state=async(request:APIRequestContext)=>await(await request.get(fixture)).json();
const writes=async(request:APIRequestContext)=>(await state(request)).events.filter((entry:{method:string})=>entry.method==='PUT');
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function review(page:Page){
  await page.getByRole('button',{name:'Review pin order',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Review the school-wide order'})).toBeVisible();
}
async function save(page:Page){
  const form=page.getByRole('form',{name:'Confirm school quick link order'});
  const button=form.getByRole('button',{name:'Save reviewed order'});
  await expect(button).toBeDisabled();
  await form.getByRole('checkbox',{name:'Confirm this school-wide order'}).check();
  await button.click();
}

test('only fixed same-school destinations permitted by native nav; malformed or denied falls back unchanged',async({page,request})=>{
  await set(request,{mode:'overbroad',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:780});
    await page.goto(workspace);
    const pinned=page.getByRole('navigation',{name:'Pinned school tools',exact:true});
    const native=page.getByRole('navigation',{name:'Workspace tools',exact:true});
    await expect(pinned.getByRole('link')).toHaveCount(1);
    await expect(pinned.getByRole('link',{name:'Academic setup'})).toHaveAttribute('href',workspace+'/academics');
    await expect(pinned.getByRole('link',{name:'Curriculum'})).toHaveCount(0);
    await expect(native.getByRole('link',{name:'Academic setup'})).toHaveAttribute('href',workspace+'/academics');
    await expect(native.getByRole('link',{name:'My school calendar'})).toBeVisible();
    await expect(page.getByRole('link',{name:'Workspace quick link settings'})).toHaveCount(0);
    const unchanged=await native.getByRole('link').evaluateAll((items)=>items.map((link)=>link.getAttribute('href')));
    expect((await page.goto(settings))?.status()).toBe(404);
    for(const mode of ['malformed','denied']){
      await set(request,{mode,reset:true});
      await page.goto(workspace);
      await expect(native).toBeVisible();
      const current=await native.getByRole('link').evaluateAll((items)=>items.map((link)=>link.getAttribute('href')));
      expect(current).toEqual(unchanged);
      await expect(pinned).toHaveCount(0);
      expect((await state(request)).events).toEqual([{resource:'effective',method:'GET'}]);
    }
  }finally{await set(request,{mode:'off',reset:true});}
});

test('configure-only reviewed order save and identical no-op never fetch effective pins; stale order is not resent',async({page,request})=>{
  await set(request,{mode:'configure',reset:true});await login(page);
  try{
    await page.goto(workspace);
    await expect(page.getByRole('navigation',{name:'Pinned school tools'})).toHaveCount(0);
    expect((await state(request)).events).toEqual([]);
    await page.getByRole('link',{name:'Workspace quick link settings',exact:true}).click();
    await expect(page.getByRole('heading',{name:'Workspace quick link settings',exact:true})).toBeVisible();
    await page.getByRole('button',{name:'Remove School calendar events',exact:true}).click();
    await page.getByRole('button',{name:'Move School exam calendar up',exact:true}).click();
    await review(page);
    await expect(page.getByRole('list',{name:'Reviewed order'}).getByRole('listitem')).toHaveText(['Curriculum','School exam calendar','Academic setup']);
    expect(await writes(request)).toEqual([]);
    await save(page);
    await expect(page.getByText('School quick link order saved.',{exact:false})).toBeVisible();
    let current=await state(request);
    expect(current.revision).toBe(2);
    expect(current.links).toEqual(['CURRICULUM','EXAM_CALENDAR','ACADEMIC_SETUP']);
    expect((await writes(request))[0].body).toEqual({expectedRevision:1,links:current.links});
    await page.getByRole('link',{name:'Reload saved configuration'}).click();
    await review(page);await save(page);
    await expect(page.getByText('The selected order was already saved. No change was needed.')).toBeVisible();
    expect((await state(request)).revision).toBe(2);
    await page.getByRole('link',{name:'Reload saved configuration'}).click();
    await review(page);
    await set(request,{external:true});
    await save(page);
    await expect(page.getByRole('main').getByRole('alert')).toContainText('The saved order changed');
    expect((await writes(request)).length).toBe(2);
    current=await state(request);
    expect(current.events.some((entry:{resource:string})=>entry.resource==='effective')).toBe(false);
  }finally{await set(request,{mode:'off',reset:true});}
});
