import {expect,test,type Page} from '@playwright/test';

const author='f741cc80-cf39-4fbb-a5d5-fd90df2c6500',publisher='62eebe08-918e-4240-bdab-faf7cdf9f9de',
  reader='d9d38886-3415-49bc-94ba-1263787a1e2e',publishOnly='37ee08a0-e3da-45d8-87b1-ded0ec528f5a',
  off='9da69572-bee8-44bf-a37b-dc8130ae92da';
const yearId='f49f67e7-b314-4f7f-9347-8797a95d4b7a',classId='77142b64-3ebf-4202-a417-fc4c5e00d9fa',termId='41663625-d43c-4505-88dd-7e70bfc70a21',
  subjectId='84a7c6f6-6774-41eb-a33f-0de9c92e1d21',snapshotId='e036b35f-b070-44ef-974c-ff774849110c';
const workspace=(school:string)=>'/workspace/'+school;
const pagePath=(school:string)=>workspace(school)+'/curriculum-objectives';
const exact=(school:string,subject=subjectId)=>pagePath(school)+'/'+yearId+'/'+termId+'/'+classId+'/'+subject;
const stats='http://127.0.0.1:8024/health/curriculum-objective';
type Trace={school:string;method:string;action?:string;body?:{expectedRevision?:number;snapshotId?:string;objectives?:string[]}}[];
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('selectors use authorized exact academic parents; drafting preserves order and does not read publication',async({page,request})=>{
  await signIn(page);
  await page.goto(workspace(off));
  await expect(page.getByRole('link',{name:'Curriculum objectives',exact:true})).toHaveCount(0);
  expect((await page.goto(exact(off)))?.status()).toBe(404);
  await page.goto(workspace(author));
  await page.getByRole('link',{name:'Curriculum objectives',exact:true}).click();
  await page.getByRole('combobox',{name:/^Academic year/}).selectOption(yearId);
  await page.getByRole('button',{name:'Load configured choices'}).click();
  await page.getByRole('combobox',{name:/^Configured term/}).selectOption(termId);
  await page.getByRole('combobox',{name:/^Configured class/}).selectOption(classId);
  await page.getByRole('combobox',{name:/^Catalog subject/}).selectOption(subjectId);
  await page.getByRole('button',{name:'Check this exact scope'}).click();
  await page.getByRole('link',{name:'Open this exact objectives workspace'}).click();
  await expect(page.getByRole('heading',{name:'Verified academic scope'})).toBeVisible();
  await expect(page.getByRole('region',{name:'Published objectives',exact:true})).toHaveCount(0);
  const editor=page.getByRole('region',{name:'Edit private curriculum objectives'});
  await editor.getByLabel('Objective 1 text').fill('https://example.test');
  await expect(editor.getByRole('button',{name:'Review exact objectives draft'})).toBeDisabled();
  await editor.getByLabel('Objective 1 text').fill('Explain a fictional choice.');
  await editor.getByRole('button',{name:'Move objective 1 down'}).click();
  await editor.getByRole('button',{name:'Review exact objectives draft'}).click();
  const form=editor.getByRole('form',{name:'Save reviewed objectives draft'});
  await expect(form.getByRole('listitem')).toHaveText(['Compare two fictional shapes.','Explain a fictional choice.']);
  await expect(form.getByRole('button',{name:'Save reviewed private objectives draft'})).toBeDisabled();
  await form.getByRole('checkbox').check();
  await form.getByRole('button',{name:'Save reviewed private objectives draft'}).click();
  await expect(form.getByRole('status')).toContainText('Published objectives did not change');
  expect((await page.goto(exact(author,termId)))?.status()).toBe(404);
  const trace=await(await request.get(stats)).json() as Trace;
  expect(trace.some(call=>call.school===author&&call.action==='published')).toBe(false);
  expect(trace.filter(call=>call.school===author&&call.method==='PUT').map(call=>call.body))
    .toEqual([{expectedRevision:3,objectives:['Compare two fictional shapes.','Explain a fictional choice.']}]);
});
test('reader sees only published and publisher moves only the reviewed current snapshot',async({page,context,request})=>{
  await signIn(page);
  expect((await page.goto(exact(reader)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('region',{name:'Saved private draft'})).toHaveCount(0);
  await expect(page.getByText('Compare two fictional calculations.',{exact:true})).toBeVisible();
  await page.goto(exact(publisher));
  const stale=await context.newPage();await stale.goto(exact(publisher));
  const publish=(tab:Page)=>tab.getByRole('form',{name:'Publish reviewed objectives',exact:true});
  for(const tab of [page,stale]){
    await expect(publish(tab).getByRole('button',{name:'Publish reviewed objectives',exact:true})).toBeDisabled();
    await publish(tab).getByRole('checkbox').check();
  }
  await publish(page).getByRole('button',{name:'Publish reviewed objectives',exact:true}).click();
  await expect(publish(page).getByRole('status')).toContainText('authorized staff only');
  await publish(stale).getByRole('button',{name:'Publish reviewed objectives',exact:true}).click();
  await expect(publish(stale).getByRole('alert')).toContainText('revision');await stale.close();
  await publish(page).getByRole('link',{name:'Reload these exact objectives'}).click();
  const withdraw=page.getByRole('form',{name:'Withdraw reviewed objectives',exact:true});
  await withdraw.getByRole('checkbox').check();
  await withdraw.getByRole('button',{name:'Withdraw reviewed objectives',exact:true}).click();
  await expect(withdraw.getByRole('status')).toContainText('private draft remains unchanged');
  const trace=await(await request.get(stats)).json() as Trace;
  expect(trace.some(call=>call.school===reader&&call.action==='draft')).toBe(false);
  expect(trace.filter(call=>call.school===publisher&&call.method==='POST').map(call=>[call.action,call.body]))
    .toEqual([['publish',{expectedRevision:3,snapshotId}],['withdraw',{expectedRevision:4,snapshotId}]]);
});

test('publisher without published-read access may explicitly withdraw the divergent pointer, without displaying its contents',async({page,context,request})=>{
  await signIn(page);
  await page.goto(exact(publishOnly));
  const publishedId='991b4f33-91e5-4419-860a-e5f6bed6bedc';
  const form=(tab:Page)=>tab.getByRole('form',{name:'Review metadata-only publication withdrawal',exact:true});
  const action=(tab:Page)=>form(tab).getByRole('button',{name:'Withdraw current publication without viewing text',exact:true});
  await expect(page.getByRole('region',{name:'Published objectives',exact:true})).toHaveCount(0);
  await expect(page.getByText('Compare two fictional calculations.',{exact:true})).toHaveCount(0);
  await expect(page.getByRole('region',{name:'Saved private draft'}).getByText('Explain a fictional pattern in order.',{exact:true})).toBeVisible();
  await expect(form(page).getByText('Currently published snapshot '+publishedId+' · Workspace revision 3.')).toBeVisible();
  await expect(form(page)).not.toContainText(snapshotId);
  await expect(form(page)).not.toContainText('Explain a fictional pattern in order.');
  await expect(form(page)).toContainText('does not remove or publish the newer private draft');
  const stale=await context.newPage();await stale.goto(exact(publishOnly));
  for(const tab of [page,stale]){
    await expect(action(tab)).toBeDisabled();
    await form(tab).getByRole('checkbox').check();
  }
  await action(page).click();
  await expect(form(page).getByRole('status')).toContainText('private draft remains unchanged');
  await action(stale).click();
  await expect(form(stale).getByRole('alert')).toContainText('revision');await stale.close();
  await form(page).getByRole('link',{name:'Reload these exact objectives'}).click();
  await expect(form(page)).toHaveCount(0);
  await expect(page.getByRole('region',{name:'Saved private draft'}).getByText('Explain a fictional pattern in order.',{exact:true})).toBeVisible();
  const trace=await(await request.get(stats)).json() as Trace;
  expect(trace.some(call=>call.school===publishOnly&&call.action==='published')).toBe(false);
  expect(trace.filter(call=>call.school===publishOnly&&call.method==='POST').map(call=>[call.action,call.body]))
    .toEqual([['withdraw',{expectedRevision:3,snapshotId:publishedId}]]);
});
