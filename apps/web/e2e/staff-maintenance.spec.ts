import {expect,test,type Page} from '@playwright/test';
const full='1a7dbcd4-7b31-46a3-b8ed-c7c8ecf72543',reader='95f5cb78-eb75-4847-ac8d-b3dd97066680',manager='43c725f2-fe6e-48c4-a841-e3a8055ca086',
  reportOnly='cd1fc680-3df2-4939-bfcd-91c6605a8082',off='6ed7c6fe-a255-4349-88d0-7fb38609b3a0';
const category='46022a8c-f3f7-44e6-a846-430e5447e70a',facility='b4c7274b-5dea-4239-a878-d646570955dd',sibling='79a39c5b-263f-4326-9f31-0b9d90ee050e';
const report='11286635-08ba-45f0-8b7f-3c69369ec6c1',summary='<b>Fictional light is out.</b>';
const space=(school:string)=>'/workspace/'+school;
const home=(school:string)=>space(school)+'/facility-maintenance';
const room=(school:string,room=facility,id?:string)=>home(school)+'/'+category+'/'+room+(id?'/'+id:'');
const stats='http://127.0.0.1:8024/health/staff-facility-maintenance';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('exact maintenance queue is private, plain text, paged and separate from reporter grants',async({page,request})=>{
  await signIn(page);
  for(const school of [reportOnly,off]){
    await page.goto(space(school));
    await expect(page.getByRole('link',{name:'Staff facility maintenance',exact:true})).toHaveCount(0);
    expect((await page.goto(home(school)))?.status()).toBe(404);
  }
  await page.goto(space(reader));
  const open=page.getByRole('link',{name:'Staff facility maintenance',exact:true});
  await expect(open).toBeVisible();
  const initial=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===reader);
  expect(initial.map(({operation}:{operation:string})=>operation)).toEqual(['maintenance/capabilities']);
  await open.click();
  await page.getByLabel('Known category ID').fill(category);
  await page.getByLabel('Known facility ID').fill(facility);
  await page.getByRole('button',{name:'Open exact maintenance workspace'}).click();
  const list=page.getByRole('region',{name:'Exact physical issue queue'});
  await expect(list.getByRole('link',{name:summary,exact:true})).toBeVisible();
  await expect(list.locator('b')).toHaveCount(0);
  await page.getByRole('link',{name:'Next page',exact:true}).click();
  await expect(list.getByRole('link',{name:'Fictional fixture 22'})).toBeVisible();
  expect((await page.goto(room(reader,sibling,report)))?.status()).toBe(404);
  expect((await page.goto(room(reader,facility,report)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:summary,exact:true})).toBeVisible();
  await expect(page.getByRole('form',{name:'Review exact maintenance transition'})).toHaveCount(0);
});
test('guided legal transitions reprove exact current revision; manage-only sends one minimal result without reading',async({page,context,request})=>{
  await signIn(page);
  await page.goto(room(full,facility,report));
  const stale=await context.newPage();
  await stale.goto(room(full,facility,report));
  const form=(tab:Page)=>tab.getByRole('form',{name:'Review exact maintenance transition'});
  const next=(tab:Page)=>form(tab).getByRole('combobox',{name:/Next maintenance status/});
  for(const tab of [page,stale]){
    await expect(next(tab).getByRole('option',{name:'Resolved',exact:true})).toHaveCount(0);
    await next(tab).selectOption('TRIAGED');
    await expect(form(tab).getByRole('button',{name:'Save reviewed maintenance status'})).toBeDisabled();
    await form(tab).getByRole('checkbox').check();
  }
  await form(page).getByRole('button',{name:'Save reviewed maintenance status'}).click();
  await expect(page.getByText('Triaged · Revision 1',{exact:false})).toBeVisible();
  await form(stale).getByRole('button',{name:'Save reviewed maintenance status'}).click();
  await expect(form(stale).getByRole('alert')).toContainText('status or revision changed');
  await stale.close();
  for(const [state,label] of [['IN_PROGRESS','In progress · Revision 2'],['RESOLVED','Resolved · Revision 3']]){
    await next(page).selectOption(state);
    await form(page).getByRole('checkbox').check();
    await form(page).getByRole('button',{name:'Save reviewed maintenance status'}).click();
    await expect(page.getByText(label,{exact:false})).toBeVisible();
  }
  await expect(form(page)).toHaveCount(0);

  expect((await page.goto(room(manager,facility,report)))?.status()).toBe(404);
  await page.goto(room(manager));
  await expect(page.getByRole('region',{name:'Exact physical issue queue'})).toHaveCount(0);
  const manual=page.getByRole('form',{name:'Triage a known maintenance request'});
  await manual.getByLabel('Known request ID').fill(report);
  await manual.getByLabel('Known revision').fill('0');
  await manual.getByRole('combobox',{name:/Known current status/}).selectOption('OPEN');
  await manual.getByRole('combobox',{name:/Next maintenance status/}).selectOption('DECLINED');
  await manual.getByRole('checkbox').check();
  await manual.getByRole('button',{name:'Save reviewed maintenance status'}).click();
  await expect(manual.getByText('Receipt:',{exact:false})).toBeVisible();
  await expect(page.getByText(summary,{exact:true})).toHaveCount(0);
  const calls=(await(await request.get(stats)).json()) as {tenant:string;method:string;operation:string;body?:{state:string;expectedRevision:number}}[];
  expect(calls.filter(call=>call.tenant===manager&&call.operation!=='maintenance/capabilities').map(call=>call.method)).toEqual(['PUT']);
  expect(calls.filter(call=>call.tenant===full&&call.method==='PUT').map(call=>call.body))
    .toEqual([{state:'TRIAGED',expectedRevision:0},{state:'IN_PROGRESS',expectedRevision:1},{state:'RESOLVED',expectedRevision:2}]);
});

test('an active page-two maintenance request returns to the same exact queue after triage and reload',async({page,request})=>{
  await signIn(page);
  const queue=room(full),name='Fictional fixture 22';
  const id='f00030fe-02b7-4ed2-8d27-000000000022',detail=room(full,facility,id);
  const selectedWrites=async()=>{
    const reply=await request.get(stats);
    expect(reply.ok()).toBeTruthy();
    const entries=await reply.json() as {tenant:string;method:string;id?:string;body?:{state:string;expectedRevision:number}}[];
    return entries.filter(entry=>entry.tenant===full&&entry.method==='PUT'&&entry.id===id).map(entry=>entry.body);
  };
  expect(await selectedWrites()).toEqual([]);
  await page.goto(queue);
  const list=page.getByRole('region',{name:'Exact physical issue queue'});
  const next=list.getByRole('link',{name:'Next page',exact:true});
  const later=await next.getAttribute('href');
  expect(later).toMatch(/[?]after=[0-9a-f-]{36}$/);
  const cursor=new URL(later!,'http://127.0.0.1:3024').searchParams.get('after');
  expect(cursor).not.toBeNull();
  await next.click();
  const target=list.getByRole('link',{name,exact:true});
  const selected=detail+'?'+new URLSearchParams({queueAfter:cursor!});
  await expect(target).toHaveAttribute('href',selected);
  await target.click();
  const record=page.getByRole('region',{name:'Physical request details'});
  await expect(record.getByRole('heading',{name,exact:true})).toBeVisible();
  await expect(record.getByText('Equipment · Open · Revision 0')).toBeVisible();
  const form=page.getByRole('form',{name:'Review exact maintenance transition'});
  await form.getByRole('combobox',{name:/Next maintenance status/}).selectOption('TRIAGED');
  await form.getByRole('checkbox').check();
  await form.getByRole('button',{name:'Save reviewed maintenance status'}).click();
  await expect(record.getByText('Equipment · Triaged · Revision 1')).toBeVisible();
  expect(await selectedWrites()).toEqual([{state:'TRIAGED',expectedRevision:0}]);

  // The successful refresh can replace the form when its revision key changes.
  // Reload the live exact page explicitly rather than waiting for a transient form result.
  expect(new URL(page.url()).pathname+new URL(page.url()).search).toBe(selected);
  expect((await page.reload())?.headers()['cache-control']).toContain('no-store');
  await expect(record.getByText('Equipment · Triaged · Revision 1')).toBeVisible();
  const back=page.getByRole('link',{name:'Back to exact facility queue'});
  await expect(back).toHaveAttribute('href',later!);
  await back.click();
  expect(new URL(page.url()).pathname+new URL(page.url()).search).toBe(later);
  await expect(list.getByRole('link',{name,exact:true})).toBeVisible();
  await expect(list.getByRole('link',{name:summary,exact:true})).toHaveCount(0);

  for(const hint of ['queueAfter=not-a-cursor','queueAfter='+id,'queueAfter='+cursor+'&queueAfter='+cursor]){
    expect((await page.goto(detail+'?'+hint))?.status()).toBe(200);
    await expect(record.getByRole('heading',{name,exact:true})).toBeVisible();
    await expect(back).toHaveAttribute('href',queue);
  }
  expect(await selectedWrites()).toEqual([{state:'TRIAGED',expectedRevision:0}]);
});
