import {expect,test,type Page} from '@playwright/test';
const full='0dc243d2-27a9-465a-92c9-1e93b127c3c8',reader='a6dd20cf-b777-4f06-a781-e2470467f49b',
  manager='5c84c89f-4d74-4f40-9efb-2c13898ce320',configure='5857ef4c-f4bd-400b-a6d2-6c5c1b8bd821',off='dd11d02f-9423-4e75-bdc8-a21b1a5c3a63';
const ticket='b4c7274b-5dea-4239-a878-d646570955dd',other='dcc87656-d5fa-4f7d-873c-7c7d9022795d';
const space=(school:string)=>'/workspace/'+school;
const help=(school:string)=>space(school)+'/helpdesk';
const queue=(school:string,id?:string)=>help(school)+'/queue'+(id?'/'+id:'');
const stats='http://127.0.0.1:8024/health/staff-helpdesk';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('read+manage exact queue exposes no content until opened and protects self claim and own resolution by revision',async({page,context,request})=>{
  await signIn(page);
  await page.goto(space(off));
  await expect(page.getByRole('link',{name:'Staff helpdesk',exact:true})).toHaveCount(0);
  expect((await page.goto(help(off)))?.status()).toBe(404);
  await page.goto(space(full));
  await page.getByRole('link',{name:'Staff helpdesk',exact:true}).click();
  await page.getByRole('link',{name:'Open private queue'}).click();
  await expect(page.getByText('Fixture ticket body',{exact:false})).toHaveCount(0);
  await page.getByRole('combobox',{name:/Ticket state/}).selectOption('OPEN');
  await page.getByRole('button',{name:'Apply state filter'}).click();
  await expect(page.getByRole('link',{name:'Fictional already assigned ticket'})).toHaveCount(0);
  await page.getByRole('link',{name:'Fictional synthetic ticket'}).click();
  await expect(page.getByText('<b>Fixture ticket body remains literal.</b>',{exact:true})).toBeVisible();
  await expect(page.getByRole('region',{name:'Exact ticket details'}).locator('b')).toHaveCount(0);

  const current=page.getByRole('form',{name:'Claim reviewed ticket'});
  await expect(current.getByRole('button',{name:'Claim reviewed ticket'})).toBeDisabled();
  const old=await context.newPage();
  await old.goto(queue(full,ticket));
  const stale=old.getByRole('form',{name:'Claim reviewed ticket'});
  for(const form of [current,stale])await form.getByRole('checkbox').check();
  await current.getByRole('button',{name:'Claim reviewed ticket'}).click();
  await expect(page.getByText('In progress · Assigned to you',{exact:false})).toBeVisible();
  await stale.getByRole('button',{name:'Claim reviewed ticket'}).click();
  await expect(stale.getByRole('alert')).toContainText('exact record or revision changed');
  await old.close();

  const resolve=page.getByRole('form',{name:'Resolve reviewed ticket'});
  await resolve.getByLabel('In-app resolution note').fill('Synthetic resolution.\nNo external messages.');
  await resolve.getByRole('checkbox').check();
  await resolve.getByRole('button',{name:'Resolve reviewed ticket'}).click();
  await expect(page.getByRole('heading',{name:'In-app resolution'})).toBeVisible();
  await expect(resolve).toHaveCount(0);
  await page.goto(queue(full,other));
  await expect(page.getByRole('form',{name:'Resolve reviewed ticket'})).toHaveCount(0);
  await page.goto(queue(reader,ticket));
  await expect(page.getByText('Fixture ticket body',{exact:false})).toBeVisible();
  await expect(page.getByRole('form',{name:'Claim reviewed ticket'})).toHaveCount(0);
  const changes=(await(await request.get(stats)).json()).filter(({tenant,method}:{tenant:string;method:string})=>tenant===full&&method==='PUT');
  expect(changes.map(({operation}:{operation:string})=>operation)).toEqual(['claim','resolution']);
});
test('uncertain reviewed resolution permits exact saved readback and never resends',async({page,request})=>{
  const id='f6775203-436b-4f06-9802-7636cffc99ee';
  const note='Fictional reviewed resolution recovered without resending.';
  async function exactTrace(){
    const trace=await request.get(stats);
    expect(trace.ok()).toBe(true);
    const calls=await trace.json() as Array<{tenant:string;resource:string;id:string|null;operation:string|null;method:string}>;
    return calls.filter(call=>call.tenant===full&&call.resource==='queue'&&call.id===id);
  }

  await signIn(page);
  expect((await page.goto(queue(full,id)))?.status()).toBe(200);
  const reviewed=page.getByRole('form',{name:'Resolve reviewed ticket'});
  await expect(reviewed.getByText('Reviewed revision: 4.',{exact:true})).toBeVisible();
  await reviewed.getByLabel('In-app resolution note').fill(note);
  await reviewed.getByRole('checkbox').check();
  const submit=reviewed.getByRole('button',{name:'Resolve reviewed ticket'});
  await expect(submit).toBeEnabled();
  await submit.click();

  await expect(reviewed.getByRole('alert')).toContainText('The change was not confirmed.');
  await expect(reviewed.getByText('Receipt:',{exact:true})).toHaveCount(0);
  await expect(submit).toBeDisabled();
  const check=reviewed.getByRole('link',{name:'Check whether this resolution was recorded'});
  await expect(check).toBeVisible();
  const path=await check.getAttribute('href');
  expect(path?.startsWith(queue(full,id)+'/resolution-check?review=')).toBe(true);
  expect(path).not.toContain(encodeURIComponent(note));

  const before=await exactTrace();
  expect(before.filter(call=>call.method==='PUT').map(call=>call.operation)).toEqual(['resolution']);
  expect(before.at(-1)).toMatchObject({method:'PUT',operation:'resolution'});
  await check.click();
  await expect(page.getByRole('heading',{name:'Check reviewed helpdesk resolution'})).toBeVisible();
  await expect(page.getByRole('status')).toContainText('The ticket is resolved at revision 5 and the saved note matches the one reviewed.');
  await expect(page.getByText('This check never sends the resolution again.',{exact:false})).toBeVisible();
  await expect(page.getByText(note,{exact:true})).toHaveCount(0);
  await expect(page.getByRole('form',{name:'Resolve reviewed ticket'})).toHaveCount(0);

  const after=await exactTrace();
  expect(after.slice(0,before.length)).toEqual(before);
  expect(after.slice(before.length).map(call=>[call.method,call.operation])).toEqual([['GET',null]]);
  expect(after.filter(call=>call.method==='PUT').map(call=>call.operation)).toEqual(['resolution']);
});
test('manage-only uses exact write receipts and makes no queue reads',async({page,request})=>{
  // Fixed, non-sensitive stage names identify the first incomplete step in the hosted logs.
  const step=(label:string,run:()=>Promise<void>)=>test.step(label,async()=>{
    console.info('[staff-helpdesk manage-only] start: '+label);
    await run();
    console.info('[staff-helpdesk manage-only] completed: '+label);
  });
  await step('sign in',async()=>{
    await signIn(page);
  });
  await step('deny queue and ticket reads',async()=>{
    expect((await page.goto(queue(manager)))?.status()).toBe(404);
    expect((await page.goto(queue(manager,ticket)))?.status()).toBe(404);
  });
  await step('open manage-only work page',async()=>{
    await page.goto(help(manager));
    await expect(page.getByRole('link',{name:'Open private queue'})).toHaveCount(0);
  });
  const action=page.getByRole('form',{name:'Act on a known ticket without reading its details'});
  await step('prepare claim',async()=>{
    await expect(action.getByLabel('Known ticket ID')).toBeEnabled();
    await action.getByLabel('Known ticket ID').fill(ticket);
    await action.getByLabel('Known revision').fill('0');
    await expect(action.getByRole('button',{name:'Claim reviewed ticket'})).toBeDisabled();
    await action.getByRole('checkbox').check();
  });
  await step('submit claim',async()=>{
    await action.getByRole('button',{name:'Claim reviewed ticket'}).click();
  });
  await step('verify claim receipt',async()=>{
    await expect(action.getByText('In progress · Revision 1',{exact:false})).toBeVisible();
  });
  await step('refresh manage-only work',async()=>{
    await action.getByRole('link',{name:'Refresh helpdesk work'}).click();
  });
  await step('prepare resolution',async()=>{
    // The refreshed document keeps controls disabled until React can retain
    // the exact review input. Select the mode before entering reviewed fields.
    await expect(action.getByLabel('Ticket action')).toBeEnabled();
    await expect(action.getByLabel('Known ticket ID')).toHaveValue('');
    await action.getByLabel('Ticket action').selectOption('resolution');
    await expect(action.getByLabel('In-app resolution note')).toBeVisible();
    await action.getByLabel('Known ticket ID').fill(ticket);
    await action.getByLabel('Known revision').fill('1');
    await action.getByLabel('In-app resolution note').fill('Fictional manage-only note');
    await expect(action.getByText('Review: Resolve ticket '+ticket+' at revision 1.',{exact:true})).toBeVisible();
    await action.getByRole('checkbox').check();
    await expect(action.getByRole('button',{name:'Resolve reviewed ticket'})).toBeEnabled();
  });
  await step('submit resolution',async()=>{
    await action.getByRole('button',{name:'Resolve reviewed ticket'}).click();
  });
  await step('verify resolution receipt and privacy',async()=>{
    await expect(action.getByText('Resolved · Revision 2',{exact:false})).toBeVisible();
    await expect(action.getByLabel('In-app resolution note')).toHaveValue('');
    await expect(page.getByText('Fixture ticket body',{exact:false})).toHaveCount(0);
  });
  await step('verify fixture queue-call trace',async()=>{
    const calls=(await(await request.get(stats)).json()).filter(({tenant,resource}:{tenant:string;resource:string})=>tenant===manager&&resource==='queue');
    expect(calls.map(({method,operation}:{method:string;operation:string})=>method+':'+operation)).toEqual(['PUT:claim','PUT:resolution']);
  });
});
test('configure-only can create enabled categories, review disables, and cannot load a queue',async({page})=>{
  await signIn(page);
  await page.goto(help(configure));
  await expect(page.getByRole('link',{name:'Open private queue'})).toHaveCount(0);
  expect((await page.goto(queue(configure)))?.status()).toBe(404);
  await page.goto(help(configure));
  await page.getByRole('link',{name:'Configure categories'}).click();
  const add=page.getByRole('form',{name:'Create helpdesk category'});
  await expect(add.getByLabel('Category code')).toBeEnabled();
  await add.getByLabel('Category code').fill('lab-help');
  await add.getByLabel('Category label').fill('Fictional Lab Help');
  const create=add.getByRole('button',{name:'Create reviewed category'});
  await expect(create).toBeDisabled();
  await add.getByRole('checkbox').check();
  await expect(create).toBeEnabled();
  await create.click();
  const category=page.getByRole('listitem').filter({hasText:'Fictional Lab Help'});
  await expect(category.getByText('LAB-HELP · Enabled')).toBeVisible();
  await category.getByText('Review category settings',{exact:true}).click();
  const form=category.getByRole('form',{name:'Edit category LAB-HELP'});
  const availability=form.getByLabel('Category availability');
  await expect(availability).toBeEnabled();
  await availability.selectOption('disabled');
  const save=form.getByRole('button',{name:'Save reviewed category'});
  await expect(save).toBeDisabled();
  await form.getByRole('checkbox').check();
  await expect(save).toBeEnabled();
  await save.click();
  await expect(category.getByText('LAB-HELP · Disabled')).toBeVisible();
});
