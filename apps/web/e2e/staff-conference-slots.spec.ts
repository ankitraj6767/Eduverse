import {expect,test,type Page} from '@playwright/test';
const staff='60507e0a-4c78-41d2-8388-d5d2df220ef4',manager='fbc68755-977f-4bfc-bd60-3b546d84e18d',off='00f4d742-935a-4cd5-8ce1-95e86a0ad05d';
const year='1e907289-e962-4aba-b29b-cbf1917ddf32',cls='6636a7d5-e532-46ec-9253-bcdfb37641ab',sibling='74a09ca3-c0d1-4766-a6ae-7700508147f6';
const school=(id:string)=>'/workspace/'+id;
const slots=(id:string,configured?:string)=>school(id)+'/conference-slots'+(configured?'?year='+year+'&class='+configured:'');
const stats='http://127.0.0.1:8024/health/staff-conferences';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('assigned staff can plan only their own exact class and cancel only a reviewed upcoming unreserved slot',async({page,request})=>{
  await signIn(page);
  await page.goto(school(off));
  await expect(page.getByRole('link',{name:'Class conference slots',exact:true})).toHaveCount(0);
  expect((await page.goto(slots(off,cls)))?.status()).toBe(404);
  await page.goto(school(staff));
  await page.getByRole('link',{name:'Class conference slots',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Choose an assigned class'})).toBeVisible();
  await expect(page.getByText('Fictional Sibling Class')).toHaveCount(0);
  expect((await page.goto(slots(staff,sibling)))?.status()).toBe(404);
  expect((await page.goto(slots(staff,cls)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByText('Review reservation release',{exact:true})).toHaveCount(0);
  const existing=page.getByRole('listitem').filter({hasText:'Synthetic reserved slot'});
  await expect(existing.getByText('America/New_York',{exact:false})).toBeVisible();
  await expect(existing.getByText('Review cancellation',{exact:true})).toHaveCount(0);
  const form=page.getByRole('form',{name:'Plan your own exact class conference slot'});
  const date=new Date(Date.now()+2*86_400_000).toISOString().slice(0,10);
  await form.getByLabel('Slot title').fill('Fictional self-planned slot');
  await form.getByLabel('Your facilitator display name').fill('Fictional educator');
  await form.getByLabel('School-local date').fill(date);
  await form.getByLabel('Start time at school').fill('11:00');
  await form.getByLabel('End time at school').fill('11:30');
  await form.getByLabel('Start UTC offset').fill('+06:00');
  await expect(form.getByText('These times do not make a valid',{exact:false})).toBeVisible();
  await expect(form.getByRole('button',{name:'Plan reviewed slot'})).toBeDisabled();
  await form.getByLabel('Start UTC offset').fill('+05:30');
  await form.getByRole('checkbox').check();
  await form.getByRole('button',{name:'Plan reviewed slot'}).click();
  await expect(form.getByRole('status')).toContainText('No invitation or notification');
  const planned=page.getByRole('listitem').filter({hasText:'Fictional self-planned slot'});
  await planned.getByText('Review cancellation',{exact:true}).click();
  const cancel=planned.getByRole('form',{name:'Cancel exact slot Fictional self-planned slot'});
  await expect(cancel.getByRole('button',{name:'Cancel reviewed slot'})).toBeDisabled();
  await cancel.getByRole('checkbox').check();
  await cancel.getByRole('button',{name:'Cancel reviewed slot'}).click();
  await expect(planned.getByText('Cancelled',{exact:true})).toBeVisible();
  const events=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===staff);
  expect(events.map(({event}:{event:string})=>event)).toEqual(['planned','cancel']);
  expect(events[0].body).toEqual({label:'Fictional self-planned slot',facilitatorLabel:'Fictional educator',
    startsAt:date+'T11:00:00+05:30',endsAt:date+'T11:30:00+05:30'});
});
test('manager release is separate, revision-safe and reopens exactly the reserved slot without a family identity',async({page,context,browser,request,baseURL})=>{
  await signIn(page);
  await page.goto(slots(manager));
  await page.getByRole('link',{name:'Select year Fictional school year'}).click();
  await page.getByRole('link',{name:/Open conference slots for Fictional Maple Class/}).click();
  await expect(page.getByText('Planning a slot here requires your own exact class assignment.',{exact:false})).toBeVisible();
  await expect(page.getByRole('form',{name:'Plan your own exact class conference slot'})).toHaveCount(0);
  const row=page.getByRole('listitem').filter({hasText:'Synthetic reserved slot'});
  await expect(row.getByText('Reserved',{exact:true})).toBeVisible();
  // Use the same signed browser session and exact route, but exercise the
  // server document before any React event handlers can be attached.
  const preHydration=await browser.newContext({baseURL,storageState:await context.storageState(),javaScriptEnabled:false});
  try{
    const html=await preHydration.newPage();
    await html.goto(page.url());
    await html.getByRole('listitem').filter({hasText:'Synthetic reserved slot'})
      .getByText('Review reservation release',{exact:true}).click();
    const serverRelease=html.getByRole('form',{name:'Release reservation on Synthetic reserved slot'});
    const serverConfirmation=serverRelease.getByRole('checkbox');
    await expect(serverConfirmation).toBeVisible();
    await expect(serverConfirmation).toBeDisabled();
    await expect(serverConfirmation).not.toBeChecked();
    await expect(serverRelease.getByRole('button',{name:'Release reviewed reservation'})).toBeDisabled();
  }finally{await preHydration.close();}
  await row.getByText('Review reservation release',{exact:true}).click();
  const release=row.getByRole('form',{name:'Release reservation on Synthetic reserved slot'});
  const confirmation=release.getByRole('checkbox');
  const submit=release.getByRole('button',{name:'Release reviewed reservation'});
  await expect(submit).toBeDisabled();
  await expect(confirmation).toBeEnabled();
  await confirmation.check();
  await request.post(stats,{data:{replacement:true}});
  await release.getByRole('button',{name:'Release reviewed reservation'}).click();
  await expect(release.getByRole('alert')).toContainText('slot or reservation changed');
  await release.getByRole('link',{name:'Reload exact class slots'}).click();
  await row.getByText('Review reservation release',{exact:true}).click();
  await expect(confirmation).toBeEnabled();
  await expect(confirmation).not.toBeChecked();
  await expect(submit).toBeDisabled();
  await confirmation.check();
  await expect(submit).toBeEnabled();
  await submit.click();
  await expect(row.getByText('Open and unreserved',{exact:true})).toBeVisible();
  await expect(row.getByText('Review reservation release',{exact:true})).toHaveCount(0);
  const events=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===manager);
  expect(events.map(({event}:{event:string})=>event)).toEqual(['release-reservation']);
  expect(events[0].body).toEqual({expectedRevision:4});
});
