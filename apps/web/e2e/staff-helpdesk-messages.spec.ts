import {expect,test,type Page} from '@playwright/test';
const full='0dc243d2-27a9-465a-92c9-1e93b127c3c8',reader='a6dd20cf-b777-4f06-a781-e2470467f49b',manager='5c84c89f-4d74-4f40-9efb-2c13898ce320';
const ticket='c31fec96-f7d4-4b52-9379-6d5a11e5ff2f',closed='10877dc0-3c12-4a33-a963-ba09a8f2da19';
const queue=(school:string,id=ticket)=>'/workspace/'+school+'/helpdesk/queue/'+id;
const notes=(school:string,id=ticket)=>queue(school,id)+'/messages';
const stats='http://127.0.0.1:8024/health/staff-helpdesk-messages';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('exact staff note history is no-prefetch, bounded and invisible to manage-only',async({page,request})=>{
  await signIn(page);
  expect((await page.goto(notes(manager)))?.status()).toBe(404);
  await page.goto(queue(reader));
  await expect(page.getByRole('link',{name:'View follow-up notes',exact:true})).toBeVisible();
  expect(await(await request.get(stats)).json()).toEqual([]);
  await page.getByRole('link',{name:'View follow-up notes',exact:true}).click();
  const history=page.getByRole('region',{name:'Note history'});
  await expect(history.getByRole('heading',{name:'Note 1 · Ticket creator'})).toBeVisible();
  await expect(history.getByText('<em>Fictional original note.</em>',{exact:true})).toBeVisible();
  await expect(history.locator('em')).toHaveCount(0);
  await expect(page.getByRole('form',{name:'Prepare private follow-up note'})).toHaveCount(0);
  expect((await page.goto(notes(reader)))?.headers()['cache-control']).toContain('no-store');
  await page.getByRole('link',{name:'Next page',exact:true}).click();
  await expect(history.getByRole('heading',{name:'Note 22 · Support'})).toBeVisible();
  await expect(history.getByRole('heading',{name:'Note 1 · Ticket creator'})).toHaveCount(0);
  expect((await page.goto(notes(reader)+'?after=1001'))?.status()).toBe(404);
  const calls=await(await request.get(stats)).json() as {tenant:string;method:string}[];
  expect(calls.every(call=>call.tenant===reader&&call.method==='GET')).toBeTruthy();
});
async function prepare(page:Page,body:string){
  const write=page.getByRole('form',{name:'Prepare private follow-up note'});
  await write.getByLabel('Private follow-up note').fill(body);
  await write.getByRole('button',{name:'Review follow-up note'}).click();
  const review=page.getByRole('form',{name:'Confirm exact private follow-up note'});
  await expect(review.getByRole('button',{name:'Post reviewed note'})).toBeDisabled();
  await review.getByRole('checkbox').check();
  return review;
}
test('lost response requires explicit retry of same note; no replays after ticket closure',async({page,request})=>{
  await signIn(page);
  await request.post(stats,{data:{mode:'lost'}});
  await page.goto(notes(full));
  const body='Fictional reviewed follow-up.';
  const review=await prepare(page,body);
  await review.getByRole('button',{name:'Post reviewed note'}).click();
  await expect(review.getByRole('alert')).toContainText('Retry this exact note once');
  const retry=review.getByRole('button',{name:'Retry this exact note'});
  await expect(retry).toBeDisabled();
  const writes=async(id:string)=>(await(await request.get(stats)).json()).filter(({ticket,method}:{ticket:string;method:string})=>ticket===id&&method==='POST');
  expect(await writes(ticket)).toHaveLength(1);
  await review.getByRole('checkbox').check();
  await retry.click();
  await expect(review.getByRole('status')).toContainText('No external message');
  const posts=await writes(ticket);
  expect(posts).toHaveLength(2);
  expect(posts[1].operationId).toBe(posts[0].operationId);
  expect(posts.map(({body}:{body:string})=>body)).toEqual([body,body]);
  await page.getByRole('link',{name:'Next page',exact:true}).click();
  await expect(page.getByText(body,{exact:true})).toHaveCount(1);

  await request.post(stats,{data:{mode:'closed'}});
  await page.goto(notes(full,closed));
  const final=await prepare(page,'Fictional note during closure.');
  await final.getByRole('button',{name:'Post reviewed note'}).click();
  const retryClosed=final.getByRole('button',{name:'Retry this exact note'});
  await expect(retryClosed).toBeDisabled();
  await final.getByRole('checkbox').check();
  await retryClosed.click();
  await expect(final.getByRole('alert')).toContainText('check whether your note is there');
  await expect(final.getByRole('button',{name:'Retry this exact note'})).toHaveCount(0);
  expect(await writes(closed)).toHaveLength(1);
  await final.getByRole('link',{name:'Reload exact ticket history'}).click();
  await expect(page.getByText('Ticket status: Resolved',{exact:false})).toBeVisible();
  await expect(page.getByRole('form',{name:'Prepare private follow-up note'})).toHaveCount(0);
  await request.post(stats,{data:{mode:'normal'}});
});
