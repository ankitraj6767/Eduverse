import {expect,test,type APIRequestContext,type Page,type ElementHandle,type Response} from '@playwright/test';

const api='http://127.0.0.1:8024',origin='http://127.0.0.1:3024';
const health=api+'/health/reviewed-admission-form-draft';
const base='/workspace/ad220002-0000-4000-8000-000000000001/admissions/forms';
const reader='/workspace/ad220002-0000-4000-8000-000000000002/admissions/forms/reviewed';
const reviewed=base+'/reviewed',pipeline='ad220002-0000-4000-8000-000000000003';
const received='Exact closed form draft receipt and current private readback matched. Intake remains closed.';
type Mode='positive'|'hold-review'|'hold-confirm';
type Counts={posts:number;points:number;held:string|null;stored:boolean;unexpected:number;mode:string;releasedMs:number|null;holdTimedOut:boolean};
async function state(request:APIRequestContext):Promise<Counts>{
  const reply=await request.get(health);expect(reply.ok()).toBeTruthy();return reply.json();
}
async function control(request:APIRequestContext,data:object){
  const reply=await request.post(health,{data});expect(reply.ok()).toBeTruthy();
}
async function enter(page:Page,request:APIRequestContext,mode:Mode){
  await control(request,{mode});
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  await page.goto(base);
  await page.getByRole('link',{name:'Review a new closed form'}).click();
  await expect(page).toHaveURL(origin+reviewed);
  await expect(page.getByRole('heading',{name:'Review a new closed admission form'})).toBeVisible();
  await expect(page.getByRole('button',{name:'Review exact closed form'})).toBeEnabled();
  await page.getByLabel('Admissions pipeline',{exact:true}).selectOption(pipeline);
  await page.getByLabel('Form key',{exact:true}).fill('synthetic-'+mode);
  await page.getByLabel('Form title',{exact:true}).fill('Synthetic reviewed closed form');
  await page.getByLabel('Instructions (optional)',{exact:true}).fill('Select one intake cycle');
  await page.getByRole('button',{name:'Add question',exact:true}).click();
  await page.getByLabel('Question key',{exact:true}).fill('cycle');
  await page.getByLabel('Question wording',{exact:true}).fill('Choose a cycle');
  await page.getByLabel('Answer required',{exact:false}).check();
  await page.getByLabel('Option 1',{exact:true}).fill('Autumn');
  await page.getByLabel('Option 2',{exact:true}).fill('Spring');
}
async function review(page:Page){
  await page.getByRole('button',{name:'Review exact closed form'}).click();
  await expect(page.getByRole('heading',{name:'Reviewed exact private draft'})).toBeVisible();
  await expect(page.getByText('Title: Synthetic reviewed closed form',{exact:true})).toBeVisible();
  await expect(page.getByText('Choose a cycle (cycle, required)',{exact:false})).toBeVisible();
  await expect(page.getByRole('button',{name:'Create exact closed form once'})).toBeDisabled();
}
const actionResponse=(page:Page)=>page.waitForResponse(r=>r.request().method()==='POST'&&
  new URL(r.url()).pathname===reviewed&&r.request().headers()['next-action']!==undefined,{timeout:30_000});
async function capture(page:Page,label:string){
  const control=page.getByRole('button',{name:label,exact:true});
  await expect(control).toBeEnabled();
  const captured=await control.elementHandle();expect(captured).not.toBeNull();
  expect(await captured!.evaluate(node=>node instanceof HTMLButtonElement&&node.isConnected&&!node.disabled)).toBe(true);
  return {control,captured:captured!};
}
async function concealAndRelease(page:Page,request:APIRequestContext,captured:ElementHandle<SVGElement|HTMLElement>){
  // The original control was captured before dispatch; React may detach it while
  // pending. Only a still-connected button is used for a stale click. This
  // synthetic event is not evidence of a browser-managed BFCache hit.
  let snapshot:{connected:boolean;concealed:boolean}|undefined;
  try{
    await page.evaluate(()=>window.dispatchEvent(new PageTransitionEvent('pagehide',{persisted:true})));
    snapshot=await captured.evaluate(node=>{
      const root=document.getElementById('content');
      const connected=node.isConnected;
      const concealed=!!root&&root.inert&&root.hidden&&root.style.display==='none';
      if(connected&&node instanceof HTMLButtonElement)node.click();
      return {connected,concealed};
    });
  }finally{await control(request,{release:true});}
  expect(snapshot?.concealed).toBe(true);
  // Both a detached original control and a concealed connected original are
  // acceptable; a detached element is not presented as a handler invocation.
  expect(typeof snapshot?.connected).toBe('boolean');
  const released=await state(request);expect(released.holdTimedOut).toBe(false);
  expect(released.releasedMs).not.toBeNull();expect(released.releasedMs!).toBeLessThan(6500);
}
async function drainedAndConcealed(page:Page,response:Response){
  expect(response.status()).toBe(200);
  expect(await response.finished()).toBeNull();
  expect((await response.body()).byteLength).toBeGreaterThan(0);
  await expect(page.locator('#content')).toBeHidden();
  expect(await page.locator('#content').evaluate(node=>node instanceof HTMLElement&&node.inert&&node.hidden&&node.style.display==='none')).toBe(true);
  await expect(page.locator('#checking-reviewed-admission-form')).toBeVisible();
  await expect(page.locator('#checking-reviewed-admission-form')).toContainText('do not resend');
  // Positive React state-clear witness: old input and proposal controls are
  // removed. The action body has drained, but this does not prove that every
  // application promise continuation has run.
  await expect(page.locator('#content input')).toHaveCount(0);
}
test.afterEach(async({request})=>{await control(request,{mode:'off'});});

test('configuration-only reviewed author creates one closed form and verifies only the returned private point',async({page,request})=>{
  await enter(page,request,'positive');
  expect((await state(request)).posts).toBe(0);
  await review(page);
  expect((await state(request)).posts).toBe(0);
  await page.getByLabel('Confirm this exact closed form once',{exact:false}).check();
  await page.getByRole('button',{name:'Create exact closed form once'}).click();
  await expect(page.getByText(received,{exact:true})).toBeVisible();
  await expect(page.getByRole('button',{name:'Create exact closed form once'})).toHaveCount(0);
  expect(await state(request)).toMatchObject({posts:1,points:1,stored:true,unexpected:0});
  expect((await page.goto(reader))?.status()).toBe(404);
  expect(await state(request)).toMatchObject({posts:1,points:1,stored:true,unexpected:0});
});

test('synthetic pagehide during held review conceals fields with no visible revival after drained response',async({page,request})=>{
  await enter(page,request,'hold-review');
  const original=await capture(page,'Review exact closed form'),reply=actionResponse(page);
  await original.control.click();
  await expect.poll(async()=> (await state(request)).held,{timeout:4500,intervals:[50,100,200]}).toBe('review');
  await concealAndRelease(page,request,original.captured);
  await drainedAndConcealed(page,await reply);
  await expect(page.getByRole('heading',{name:'Reviewed exact private draft'})).toHaveCount(0);
  expect(await state(request)).toMatchObject({posts:0,points:0,stored:false,unexpected:0});
});

test('synthetic pagehide during held confirmation conceals proposal with one POST after drained response',async({page,request})=>{
  await enter(page,request,'hold-confirm');
  await review(page);
  await page.getByLabel('Confirm this exact closed form once',{exact:false}).check();
  const original=await capture(page,'Create exact closed form once'),reply=actionResponse(page);
  await original.control.click();
  await expect.poll(async()=> (await state(request)).held,{timeout:4500,intervals:[50,100,200]}).toBe('confirmation');
  expect(await state(request)).toMatchObject({posts:1,points:0,stored:true,unexpected:0});
  await concealAndRelease(page,request,original.captured);
  await drainedAndConcealed(page,await reply);
  await expect.poll(async()=> (await state(request)).points).toBe(1);
  await expect(page.getByText(received,{exact:true})).toHaveCount(0);
  expect(await state(request)).toMatchObject({posts:1,points:1,stored:true,unexpected:0});
});
