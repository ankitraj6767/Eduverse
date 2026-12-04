import {expect,test} from '@playwright/test';

const school='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const home=school+'/my-conferences';
const exactChild='f4140406-c255-4030-832e-9e09760a5dbc';
const booking='fa3eec55-1f4d-48b6-b6e9-000000000099';
const observer='http://127.0.0.1:8024/health/member-conferences';
const requestShape={child:exactChild,list:'reservations',limit:1,after:'fa3eec55-1f4d-48b6-b6e9-000000000098'};

test('guardian independently reads one active reservation and no history is inferred after its removal',async({page,context,request})=>{
  await context.addCookies([{name:'fixture-family',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  expect((await request.post(observer,{data:{mode:'on',reset:true}})).ok()).toBe(true);
  try{
    await page.goto(home);
    await page.getByRole('link',{name:'View conferences for Synthetic Learner'}).click();
    await page.getByRole('link',{name:/Review reservation for Conference slot 01 starting/}).click();
    await page.getByLabel('I confirm this child and conference time.').check();
    await page.getByRole('button',{name:'Confirm reservation'}).click();
    const book=page.getByRole('form',{name:'Confirm conference reservation',exact:true});
    await expect(book.getByRole('status')).toContainText('Conference reserved.');
    expect((await request.post(observer,{data:{mode:'ongoing'}})).ok()).toBe(true);
    await page.getByRole('link',{name:'Back to conferences',exact:true}).click();
    const reservations=page.getByRole('region',{name:'My reservations',exact:true});
    const check=reservations.getByRole('link',{name:/Check active reservation for Conference slot 01/});
    const href=await check.getAttribute('href');
    expect(href).not.toContain(booking);
    expect(href).not.toContain(exactChild);
    await expect(reservations.getByRole('link',{name:/Review cancellation/})).toHaveCount(0);
    const before=await(await request.get(observer)).json();
    const [view]=await Promise.all([page.waitForResponse(res=>new URL(res.url()).pathname===home),check.click()]);
    expect(view.headers()['cache-control']).toContain('no-store');
    const status=page.getByRole('region',{name:'Check active conference reservation'});
    await expect(status.getByRole('heading',{name:'Conference slot 01',exact:true})).toBeVisible();
    await expect(status.getByRole('status')).toContainText('current active list for Synthetic Learner');
    await expect(status.getByText('This reservation cannot currently be cancelled here.',{exact:true})).toBeVisible();
    await expect(status.getByRole('button')).toHaveCount(0);
    expect(await page.content()).not.toContain(booking);
    expect(await page.content()).not.toContain('fixture-private-conference');
    const after=await(await request.get(observer)).json();
    expect(after.reads.slice(before.reads.length)).toEqual([requestShape]);
    expect(after.writes).toEqual(['book']);
    expect(after.transitions).toEqual(['book']);

    // A fixture reset only changes the toy source; the browser retains the original same-session ticket.
    expect((await request.post(observer,{data:{mode:'on',reset:true}})).ok()).toBe(true);
    await page.goto(href!);
    await expect(status.getByRole('status')).toHaveText('This reservation is not in your current active list. This check cannot tell whether it ended, was cancelled, or was attended.');
    await expect(status.getByRole('heading',{name:'Conference slot 01',exact:true})).toHaveCount(0);
    const absent=await(await request.get(observer)).json();
    expect(absent.reads).toEqual([requestShape]);
    expect(absent.writes).toEqual([]);
    await expect(status.getByRole('link',{name:'Back to this child’s conferences'})).toBeVisible();
  }finally{await request.post(observer,{data:{mode:null}});}
});
