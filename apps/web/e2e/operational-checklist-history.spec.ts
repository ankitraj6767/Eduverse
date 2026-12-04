import { expect, test, type APIRequestContext } from '@playwright/test';

const school = 'a8f1c0aa-1000-4000-8000-000000000001';
const unlinkedSchool = 'a8f1c0aa-1000-4000-8000-000000000004';
const root = '/workspace/' + school + '/operational-checklists';
const dated = root + '/OPENING/2026-11-27';
const history = dated + '/history';
const trace = 'http://127.0.0.1:8024/health/operational-checklist-history';
type Call = { action:string; method:string; exact?:boolean; revision?:number; after?:number|null };
type State = {calls:Call[]; revision:number; mode:string};
async function state(request:APIRequestContext):Promise<State> {
  const observed=await request.get(trace);
  expect(observed.ok()).toBe(true);
  return observed.json();
}
async function control(request:APIRequestContext,operation:string):Promise<State> {
  const observed=await request.post(trace,{data:{operation}});
  expect(observed.ok()).toBe(true);
  return observed.json();
}
const cap = {action:'capability',method:'GET'};
const day = {action:'day',method:'GET'};
const changes = (revision:number, after:number|null) =>
  ({action:'history',method:'GET',exact:true,revision,after});

test('staff opens exact checklist history, rejects partial or stale proof and deliberately retries the same routine',async({
  page, context, request,
})=>{
  await control(request,'reset');
  try {
    await context.addCookies([{name:'fixture-checklist-history',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
    await page.goto(root);
    const today=page.getByRole('link',{name:'Open Opening for today',exact:true});
    await expect(today).toHaveAttribute('href',dated);
    await today.click();
    await expect(page.getByRole('region',{name:'Routine status',exact:true})).toContainText('Revision 14');
    await expect(page.getByRole('button',{name:/Review:/})).toHaveCount(0);
    const open=page.getByRole('link',{name:'View recorded item changes',exact:true});
    await expect(open).toHaveAttribute('href',history);
    expect((await state(request)).calls).toEqual([cap,{action:'templates',method:'GET'},cap,day]);

    await open.click();
    const verified=page.getByRole('region',{name:'Verified item changes',exact:true});
    const neutral=page.getByRole('region',{name:'Item history unavailable',exact:true});
    await expect(verified).toContainText('Compared through routine revision 14');
    await expect(verified.getByRole('listitem')).toHaveCount(12);
    await expect(verified.getByRole('listitem').first()).toHaveText('Revision 2 · Shared areas ready: Checked');
    await expect(verified.getByRole('listitem').nth(1)).toHaveText('Revision 3 · Shared areas ready: Check undone');
    const next=verified.getByRole('link',{name:'Next recorded changes',exact:true});
    const continuation=history+'?after=13&revision=14';
    await expect(next).toHaveAttribute('href',continuation);
    await next.click();
    await expect(verified.getByRole('listitem')).toHaveText(['Revision 14 · Shared areas ready: Checked']);
    await expect(next).toHaveCount(0);
    expect((await state(request)).calls.slice(-6)).toEqual([cap,day,changes(14,null),cap,day,changes(14,13)]);

    let before=(await control(request,'advance')).calls.length;
    const stale=await page.reload();
    expect(stale?.headers()['cache-control']).toContain('no-store');
    await expect(neutral.getByRole('alert')).toContainText('No history is shown');
    await expect(verified).toHaveCount(0);
    const retry=neutral.getByRole('link',{name:'Check this routine’s current item history',exact:true});
    await expect(retry).toHaveAttribute('href',history);
    expect((await state(request)).calls.slice(before)).toEqual([cap,day]);

    before=(await control(request,'cap-partial')).calls.length;
    await retry.click();
    await expect(neutral).toBeVisible();
    await expect(verified).toHaveCount(0);
    expect((await state(request)).calls.slice(before)).toEqual([cap]);

    before=(await control(request,'history-range')).calls.length;
    await page.reload();
    await expect(neutral).toBeVisible();
    await expect(verified).toHaveCount(0);
    await expect(page.getByText('No item changes were recorded', {exact:false})).toHaveCount(0);
    expect((await state(request)).calls.slice(before)).toEqual([cap,day,changes(15,null)]);

    before=(await control(request,'normal')).calls.length;
    await retry.click();
    await expect(verified).toContainText('Compared through routine revision 15');
    await expect(next).toHaveAttribute('href',history+'?after=13&revision=15');
    await next.click();
    await expect(verified.getByRole('listitem')).toHaveText([
      'Revision 14 · Shared areas ready: Checked',
      'Revision 15 · Shared areas ready: Check undone',
    ]);
    expect((await state(request)).calls.slice(before)).toEqual([cap,day,changes(15,null),cap,day,changes(15,13)]);

    before=(await state(request)).calls.length;
    expect((await page.goto(history.replace(school,unlinkedSchool)))?.status()).toBe(404);
    await expect(verified).toHaveCount(0);
    expect((await state(request)).calls.slice(before)).toEqual([]);

    before=(await control(request,'revoked')).calls.length;
    expect((await page.goto(history))?.status()).toBe(404);
    await expect(verified).toHaveCount(0);
    await expect(neutral).toHaveCount(0);
    const observed=await state(request);
    expect(observed.calls.slice(before)).toEqual([cap]);
    expect(observed.calls.every(call=>call.method==='GET')).toBe(true);
  } finally {
    const cleared=await control(request,'reset');
    expect(cleared).toEqual({mode:'normal',revision:14,calls:[]});
  }
});
