import {expect,test,type Page} from '@playwright/test';

const author='91ec800e-8fc4-403d-a1ab-419ae7e259e8',publisher='033040c6-d176-43d6-a81a-e53393913ea1',
  sameActor='07045c4e-bed2-4a25-9fda-68cf4f4ff575',off='3d015111-28e2-4595-aaca-70a92dbe1d15',
  unrelated='fe219a6e-9092-404b-a9ce-5171806f9462';
const draftId='d8eb1b4a-cc0c-4553-996c-e9828985c14f';
const workspace=(school:string)=>'/workspace/'+school;
const cms=(school:string)=>workspace(school)+'/homepage-content';
const stats='http://127.0.0.1:8024/health/homepage-cms';
type Trace={school:string;method:string;operation?:string;body?:{expectedRevision:number;snapshotId?:string;blocks?:{kind:string}[]}}[];
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('private author previews ordered constrained blocks without links and saves a draft only',async({page,request})=>{
  await page.setViewportSize({width:1280,height:900});
  await signIn(page);
  for(const school of [off,unrelated]){
    await page.goto(workspace(school));
    await expect(page.getByRole('link',{name:'School homepage content',exact:true})).toHaveCount(0);
    expect((await page.goto(cms(school)))?.status()).toBe(404);
  }
  await page.goto(workspace(author));
  const link=page.getByRole('link',{name:'School homepage content',exact:true});
  await expect(link).toBeVisible();
  const initial=await(await request.get(stats)).json() as Trace;
  expect(initial.filter(call=>call.school===author).map(call=>call.operation)).toEqual(['capabilities']);
  await link.click();
  await expect(page.locator('meta[name="robots"]')).toHaveAttribute('content',/noindex.*nofollow/);
  await expect(page.getByRole('form',{name:'Publish reviewed homepage sections',exact:true})).toHaveCount(0);
  const editor=page.getByRole('region',{name:'Edit homepage draft'});
  await editor.getByRole('button',{name:'Add Frequently asked questions section'}).click();
  await editor.getByLabel('Frequently asked questions heading').fill('Fictional questions');
  await editor.getByLabel('Question 1').fill('Who can attend?');
  await editor.getByLabel('Answer 1').fill('https://example.org');
  await expect(editor.getByRole('button',{name:'Preview draft changes'})).toBeDisabled();
  await editor.getByLabel('Answer 1').fill('Ask the school office.');
  await editor.getByRole('button',{name:'Move Frequently asked questions up'}).click();
  await editor.getByRole('button',{name:'Preview draft changes'}).click();
  const reviewed=editor.getByRole('form',{name:'Save reviewed homepage draft'});
  await expect(reviewed.getByRole('heading')).toHaveText(['Fictional private draft school','Fictional questions','Fictional welcome']);
  await expect(reviewed.getByText('Live application links are not included in this private preview.')).toBeVisible();
  await expect(reviewed.getByRole('link')).toHaveCount(0);
  const preview=reviewed.getByRole('region',{name:'Homepage sections preview'});
  const about=preview.getByRole('region',{name:'Fictional private draft school'});
  const phone=reviewed.getByRole('button',{name:'Phone-width preview',exact:true});
  const columns=()=>about.evaluate(section=>getComputedStyle(section).gridTemplateColumns.split(' ').length);
  const original=await(await request.get(stats)).json() as Trace;
  await expect(phone).toHaveAttribute('aria-pressed','false');
  await expect.poll(columns).toBe(2);
  await phone.click();
  await expect(phone).toHaveAttribute('aria-pressed','true');
  await expect.poll(columns).toBe(1);
  expect(await preview.evaluate(region=>region.clientWidth)).toBeLessThanOrEqual(320);
  await expect(preview.getByRole('heading')).toHaveText(['Fictional private draft school','Fictional questions','Fictional welcome']);
  await expect(preview.getByRole('link')).toHaveCount(0);
  await phone.click();
  await expect.poll(columns).toBe(2);
  expect(await(await request.get(stats)).json()).toEqual(original);
  await expect(reviewed.getByRole('button',{name:'Save reviewed private draft'})).toBeDisabled();
  await reviewed.getByRole('checkbox').check();
  await reviewed.getByRole('button',{name:'Save reviewed private draft'}).click();
  await expect(reviewed.getByRole('status')).toContainText('not published');
  await expect(page.getByRole('region',{name:'Published snapshot preview'}).getByRole('heading',{name:'Fictional earlier public section'})).toBeVisible();
  const trace=await(await request.get(stats)).json() as Trace;
  const writes=trace.filter(call=>call.school===author&&call.method==='PUT');
  expect(writes.map(call=>call.operation)).toEqual(['draft']);
  expect(writes[0].body?.blocks?.map(block=>block.kind)).toEqual(['ABOUT','FAQ','ADMISSIONS']);
  // The other authorized school must retain its own private draft and
  // last published snapshot, and neither school needs a write to inspect it.
  const privateHeadings=(name:string)=>page.getByRole('region',{name,exact:true})
    .getByRole('region',{name:'Homepage sections preview',exact:true}).getByRole('heading');
  const observedWrites=trace.filter(call=>call.method!=='GET');
  expect(observedWrites).toEqual(writes);
  await page.goto(cms(sameActor));
  await expect(page.getByText('Workspace revision 3.',{exact:true})).toBeVisible();
  await expect(privateHeadings('Saved private draft')).toHaveText(['Fictional private draft school','Fictional welcome']);
  await expect(privateHeadings('Published snapshot preview')).toHaveText(['Fictional earlier public section']);
  await page.goto(cms(author));
  await expect(page.getByText('Workspace revision 4.',{exact:true})).toBeVisible();
  await expect(privateHeadings('Saved private draft')).toHaveText(['Fictional private draft school','Fictional questions','Fictional welcome']);
  await expect(privateHeadings('Published snapshot preview')).toHaveText(['Fictional earlier public section']);
  const refreshedTrace=await(await request.get(stats)).json() as Trace;
  expect(refreshedTrace.filter(call=>call.method!=='GET')).toEqual(observedWrites);
});
test('distinct publisher applies exact snapshot and revision, stale tabs cannot republish and withdrawal keeps the draft',async({page,context,request})=>{
  await signIn(page);
  await page.goto(cms(sameActor));
  await expect(page.getByRole('form',{name:'Publish reviewed homepage sections',exact:true})).toHaveCount(0);
  expect((await page.goto(cms(publisher)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('region',{name:'Edit homepage draft'})).toHaveCount(0);
  const stale=await context.newPage();
  await stale.goto(cms(publisher));
  const publish=(tab:Page)=>tab.getByRole('form',{name:'Publish reviewed homepage sections',exact:true});
  for(const tab of [page,stale]){
    await expect(publish(tab).getByRole('button',{name:'Publish reviewed homepage sections',exact:true})).toBeDisabled();
    await publish(tab).getByRole('checkbox').check();
  }
  await publish(page).getByRole('button',{name:'Publish reviewed homepage sections',exact:true}).click();
  await expect(publish(page).getByRole('status')).toContainText('sections published');
  await publish(stale).getByRole('button',{name:'Publish reviewed homepage sections',exact:true}).click();
  await expect(publish(stale).getByRole('alert')).toContainText('revision');
  await stale.close();
  await publish(page).getByRole('link',{name:'Reload exact homepage workspace'}).click();
  const published=page.getByRole('region',{name:'Published snapshot preview'});
  await expect(published.getByRole('heading',{name:'Fictional private draft school'})).toBeVisible();
  const withdraw=published.getByRole('form',{name:'Withdraw reviewed public sections',exact:true});
  await withdraw.getByRole('checkbox').check();
  await withdraw.getByRole('button',{name:'Withdraw reviewed public sections',exact:true}).click();
  await expect(withdraw.getByRole('status')).toContainText('withdrawn from the public school page');
  await withdraw.getByRole('link',{name:'Reload exact homepage workspace'}).click();
  await expect(published.getByText('There is no published custom snapshot.',{exact:false})).toBeVisible();
  await expect(page.getByRole('region',{name:'Saved private draft'}).getByRole('heading',{name:'Fictional private draft school'})).toBeVisible();
  const trace=await(await request.get(stats)).json() as Trace;
  expect(trace.filter(call=>call.school===publisher&&call.method==='PUT').map(call=>[call.operation,call.body]))
    .toEqual([['publish',{snapshotId:draftId,expectedRevision:3}],['withdraw',{snapshotId:draftId,expectedRevision:4}]]);
});
