import {expect,test,type Page} from '@playwright/test';
const teacher='/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const reader='/workspace/c39b7dea-600e-4094-93e4-1be402f6bba9';
const wide='/workspace/e223dc50-d3c7-4e8c-bce4-845b8fe85922';
const disabled='/workspace/32daab0b-bc91-43d7-8f86-a34a64de5db3';
const base='/announcements';
const year='2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f',cls='cc7179b4-2e10-4c28-ac76-543144c29a27',
  wrong='a941b6f2-b08c-4f00-8cf7-ee0903108564',unknown='a8fd00c7-ec63-418e-867c-fbd00a42bb3c';
const scope='?'+new URLSearchParams({year,schoolClass:cls});
const stats='http://127.0.0.1:8024/health/staff-announcements';
test.describe.configure({timeout:120_000});
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('disabled modules hide entry, class authors lack school-wide writes, and reading is published only',async({page})=>{
  await login(page);
  await page.goto(disabled);
  await expect(page.getByRole('link',{name:'Staff announcements'})).toHaveCount(0);
  expect((await page.goto(disabled+base))?.status()).toBe(404);
  await page.goto(teacher+base);
  await expect(page.getByRole('link',{name:'Published school fixture'})).toBeVisible();
  await expect(page.getByRole('form',{name:'Create announcement draft'})).toHaveCount(0);
  expect((await page.goto(teacher+base+scope.replace(cls,unknown)))?.status()).toBe(404);
  await page.goto(reader+base+scope);
  await page.getByRole('link',{name:'Published class fixture'}).click();
  await expect(page.getByText('Only published class news.')).toBeVisible();
  await expect(page.getByRole('form',{name:'Review announcement withdrawal'})).toHaveCount(0);
  const readOnlyEdit=new URL(page.url());
  readOnlyEdit.searchParams.set('edit','draft');
  expect((await page.goto(readOnlyEdit.href))?.status()).toBe(404);
});
test('assigned teacher reviews exact draft edits, publishes without notification, and permanently withdraws',async({page,context,request})=>{
  await login(page);
  await page.setViewportSize({width:320,height:820});
  await page.goto(teacher);
  await page.getByRole('link',{name:'Staff announcements'}).click();
  await page.getByRole('link',{name:'Open announcements for Write Class section A, Fixture Year'}).click();
  const create=page.getByRole('form',{name:'Create announcement draft'});
  await expect(create.getByText('Write Class · Section A · Fixture Year',{exact:false})).toBeVisible();
  await expect(create.getByLabel('Announcement title')).toHaveAccessibleDescription('Maximum 160 characters.');
  await expect(create.getByLabel('Announcement title')).toHaveAttribute('maxlength','160');
  await expect(create.getByLabel('Announcement text')).toHaveAccessibleDescription('Maximum 8,000 characters. Use plain text.');
  await expect(create.getByLabel('Announcement text')).toHaveAttribute('maxlength','8000');
  await create.getByLabel('Announcement title').fill('Fictional class update');
  await create.getByLabel('Announcement text').fill('<em>Plain class text</em>\nSecond line.');
  await create.getByRole('button',{name:'Save private announcement draft'}).click();
  await page.getByRole('link',{name:'Open created announcement draft'}).click();
  await expect(page.getByRole('heading',{name:'Fictional class update',level:1})).toBeVisible();
  const exact=page.url();
  const id=new URL(exact).pathname.split('/').at(-1);
  await expect(page.getByText('<em>Plain class text</em>',{exact:false})).toBeVisible();
  await expect(page.locator('em',{hasText:'Plain class text'})).toHaveCount(0);
  expect(await page.content()).not.toContain('must-not-show-synthetic-announcement-staff');
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
  const publish=page.getByRole('form',{name:'Review announcement publication'});
  await expect(publish.getByRole('button',{name:'Publish in Eduverse'})).toBeDisabled();
  await publish.getByLabel('I reviewed this exact announcement and audience.').check();
  const old=await context.newPage();
  expect((await old.goto(exact))?.headers()['cache-control']).toContain('no-store');
  const stale=old.getByRole('form',{name:'Review announcement publication'});
  await stale.getByLabel('I reviewed this exact announcement and audience.').check();
  await page.getByRole('link',{name:'Edit private draft',exact:true}).click();
  expect(new URL(page.url()).searchParams.get('edit')).toBe('draft');
  await expect(publish).toHaveCount(0);
  const draftTitle=page.getByLabel('Draft title');
  await expect(draftTitle).toBeEditable();
  await draftTitle.fill('Will be discarded');
  await page.getByRole('link',{name:'Review saved draft (discards unsaved text)',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Fictional class update',level:1})).toBeVisible();
  await expect(publish.getByRole('button',{name:'Publish in Eduverse'})).toBeDisabled();
  await page.getByRole('link',{name:'Edit private draft',exact:true}).click();
  const draftText=page.getByLabel('Draft text');
  await expect(draftTitle).toBeEditable();
  await expect(draftText).toBeEditable();
  await expect(draftTitle).toHaveAccessibleDescription('Maximum 160 characters.');
  await expect(draftTitle).toHaveAttribute('maxlength','160');
  await expect(draftText).toHaveAccessibleDescription('Maximum 8,000 characters. Use plain text.');
  await expect(draftText).toHaveAttribute('maxlength','8000');
  await draftTitle.fill('Fictional class update revised');
  await draftText.fill('Text after revision.');
  await expect(publish).toHaveCount(0);

  let releaseSave=()=>{};
  const waitForSave=new Promise<void>((resolve)=>{releaseSave=resolve;});
  await page.route((url)=>url.pathname===new URL(exact).pathname,async route=>{
    if(route.request().method()==='POST'&&route.request().headers()['next-action'])await waitForSave;
    await route.continue();
  });
  try{
    await page.getByRole('button',{name:'Save announcement text'}).click();
    await expect(page.getByRole('button',{name:'Saving…',exact:true})).toBeDisabled();
    await expect(publish).toHaveCount(0);
    await expect(page.getByRole('link',{name:/Review saved draft/})).toHaveCount(0);
    const whileSaving=(await(await request.get(stats)).json()).filter((row:{id:string,event:string})=>row.id===id);
    expect(whileSaving.map((row:{event:string})=>row.event)).toEqual(['create']);
  }finally{releaseSave();}
  await expect(page.getByText('Draft text updated. The audience did not change.',{exact:true})).toBeVisible();
  await page.unrouteAll();
  await expect(publish).toHaveCount(0);
  await page.getByRole('link',{name:'Review saved draft',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Fictional class update revised',level:1})).toBeVisible();
  await expect(publish.getByRole('button',{name:'Publish in Eduverse'})).toBeDisabled();
  await stale.getByRole('button',{name:'Publish in Eduverse'}).click();
  await expect(stale.getByRole('alert')).toContainText('announcement changed');
  expect((await old.goto(exact.replace(cls,wrong)))?.status()).toBe(404);
  expect((await old.goto(exact.split('?')[0]))?.status()).toBe(404);
  await old.close();

  await publish.getByLabel('I reviewed this exact announcement and audience.').check();
  await publish.getByRole('button',{name:'Publish in Eduverse'}).click();
  await expect(page.getByRole('region',{name:'Exact announcement text'}).getByText('Status: Published in Eduverse',{exact:true})).toBeVisible();
  await expect(page.getByText('Edit private draft',{exact:true})).toHaveCount(0);
  const withdraw=page.getByRole('form',{name:'Review announcement withdrawal'});
  await expect(withdraw.getByRole('button',{name:'Withdraw announcement'})).toBeDisabled();
  await withdraw.getByLabel('I reviewed this exact announcement and audience.').check();
  await withdraw.getByRole('button',{name:'Withdraw announcement'}).click();
  await expect(page.getByText('Withdrawn permanently',{exact:false})).toBeVisible();
  await expect(withdraw).toHaveCount(0);
  const trail=(await(await request.get(stats)).json()).filter((row:{id:string})=>row.id===id);
  expect(trail.map(({event,year:actualYear,cls:actualClass}:{event:string;year:string;cls:string})=>[event,actualYear,actualClass]))
    .toEqual([['create',year,cls],['edit',year,cls],['PUBLISHED',year,cls],['WITHDRAWN',year,cls]]);
});
test('only explicit school-wide grants create a draft with a school-wide audience',async({page,request})=>{
  await login(page);
  await page.goto(wide+base);
  const create=page.getByRole('form',{name:'Create announcement draft'});
  await expect(create.getByText('School-wide',{exact:false})).toBeVisible();
  await create.getByLabel('Announcement title').fill('Fictional school notice');
  await create.getByLabel('Announcement text').fill('Synthetic general notice text.');
  await create.getByRole('button',{name:'Save private announcement draft'}).click();
  await page.getByRole('link',{name:'Open created announcement draft'}).click();
  await expect(page.getByRole('heading',{name:'Fictional school notice',level:1})).toBeVisible();
  const id=new URL(page.url()).pathname.split('/').at(-1);
  expect((await(await request.get(stats)).json()).filter((row:{id:string})=>row.id===id)).toEqual([{id,event:'create',year:null,cls:null}]);
});

test('incomplete publication stays unconfirmed until staff manually reads the same saved notice',async({page,request})=>{
  await login(page);
  await page.goto(teacher+base+scope);
  const create=page.getByRole('form',{name:'Create announcement draft'});
  const title='Synthetic one-time acknowledgment';
  await create.getByLabel('Announcement title').fill(title);
  await create.getByLabel('Announcement text').fill('This is in-app class news.');
  await create.getByRole('button',{name:'Save private announcement draft'}).click();
  await page.getByRole('link',{name:'Open created announcement draft'}).click();
  await expect(page.getByRole('heading',{name:title,level:1})).toBeVisible();
  const exact=new URL(page.url());
  const id=exact.pathname.split('/').at(-1);
  const listAfter='9a67e8e3-cd75-44fe-8a4b-d395c6f86a1b';
  exact.searchParams.set('listAfter',listAfter);
  await page.goto(exact.href);
  const reply=stats+'/'+id+'/incomplete-publication';
  expect(await(await request.post(reply)).json()).toEqual({attempts:0});
  const publish=page.getByRole('form',{name:'Review announcement publication'});
  await publish.getByLabel('I reviewed this exact announcement and audience.').check();
  await publish.getByRole('button',{name:'Publish in Eduverse'}).click();
  await expect(publish.getByRole('alert')).toHaveText('The change could not be confirmed. Reload the exact announcement before trying again.');
  await expect(publish.getByRole('button',{name:'Publish in Eduverse'})).toBeDisabled();
  await expect(page.getByText('Published in Eduverse only. No notification was sent.',{exact:true})).toHaveCount(0);
  expect(await(await request.get(reply)).json()).toEqual({attempts:1});

  const reload=publish.getByRole('link',{name:'Check this announcement again',exact:true});
  await expect(reload).toHaveAttribute('href',exact.pathname+exact.search);
  const [readback]=await Promise.all([
    page.waitForResponse(response=>response.url()===exact.href&&response.request().method()==='GET'&&response.request().isNavigationRequest()),
    reload.click(),
  ]);
  expect(readback.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('link',{name:'Back to announcements for this audience'}))
    .toHaveAttribute('href',teacher+base+scope+'&after='+listAfter);
  await expect(page.getByRole('region',{name:'Exact announcement text'}).getByText('Status: Published in Eduverse',{exact:true})).toBeVisible();
  await expect(publish).toHaveCount(0);
  await expect(page.getByRole('form',{name:'Review announcement withdrawal'}).getByRole('button',{name:'Withdraw announcement'})).toBeDisabled();
  expect(await(await request.get(reply)).json()).toEqual({attempts:1});
  const trail=(await(await request.get(stats)).json()).filter((row:{id:string})=>row.id===id);
  expect(trail).toEqual([{id,event:'create',year,cls},{id,event:'PUBLISHED',year,cls}]);
});

for(const mode of ['confirmed','unconfirmed'] as const){
  test('private draft '+mode+' from the next class page returns to that page',async({page,request})=>{
    const set=async(value:typeof mode|null)=>expect((await request.post(stats+'/draft-navigation',{
      headers:{'x-staff-draft-navigation-fixture':'1'},data:{mode:value},
    })).ok()).toBe(true);
    const changes=async():Promise<{id:string;event:string;year:string;cls:string}[]>=>await(await request.get(stats)).json();
    await login(page);
    await set(mode);
    try{
      await page.goto(teacher+base+scope);
      const next=page.getByRole('navigation',{name:'Announcement pages'}).getByRole('link',{name:'Next page'});
      const current=new URL((await next.getAttribute('href'))!,page.url());
      const after=current.searchParams.get('after')!;
      expect(after).toBe('00000000-0000-4000-8000-000000000024');
      await next.click();
      await expect(page.getByRole('link',{name:'Synthetic navigation notice 25'})).toBeVisible();
      await expect(page.getByRole('link',{name:'Synthetic navigation notice 24'})).toHaveCount(0);
      const before=(await changes()).length;
      const create=page.getByRole('form',{name:'Create announcement draft'});
      const title='Synthetic navigation '+mode;
      await create.getByLabel('Announcement title').fill(title);
      await create.getByLabel('Announcement text').fill('The draft stays private.');
      await create.getByRole('button',{name:'Save private announcement draft'}).click();
      const open=create.getByRole('link',{name:'Open created announcement draft'});
      if(mode==='confirmed'){
        await expect(open).toBeVisible();
        const exact=new URL((await open.getAttribute('href'))!,page.url());
        expect(exact.searchParams.get('listAfter')).toBe(after);
        await open.click();
        await expect(page.getByRole('heading',{name:title,level:1})).toBeVisible();
        await expect(page.getByRole('region',{name:'Exact announcement text'})
          .getByText(/^Status:\s*Private draft$/)).toBeVisible();
        const back=page.getByRole('link',{name:'Back to announcements for this audience'});
        await expect(back).toHaveAttribute('href',current.pathname+current.search);
        await back.click();
      }else{
        await expect(create.getByRole('alert')).toContainText('The change could not be confirmed');
        await expect(open).toHaveCount(0);
        const reload=create.getByRole('link',{name:/Reload .*discards unsaved text/});
        await expect(reload).toHaveAttribute('href',current.pathname+current.search);
        await reload.click();
      }
      await expect(page).toHaveURL(current.href);
      await expect(page.getByRole('link',{name:'Synthetic navigation notice 25'})).toBeVisible();
      const events=(await changes()).slice(before);
      expect(events).toEqual([{id:expect.any(String),event:'create',year,cls}]);
    }finally{await set(null);}
  });
}
