import {expect,test,type Page} from '@playwright/test';
const full='cadb2eeb-4663-4f44-9d25-af497e1ffbf5',reader='3b08e61a-5f44-4bdf-ad76-2ab6b97e3cbe',
  denied='8dd5ca93-d09a-4994-ae18-84a56a463aa7',off='7efbe712-8f73-439d-b455-40f4b92fe2d7';
const year='298a166e-ce4c-49e6-8cfc-68bb545ee94d',nextYear='ebd034a7-3ca9-4bc2-9c49-34f0b08557e9',
  science='086b3fc8-1ff2-4e70-9d98-f5b1c2d2dc4b',art='4233086d-3d80-41b2-a7c8-15973149ff70',foreign='ff1c920e-d5ed-4cdd-b531-f3e0737e942b';
const workspace=(school:string)=>'/workspace/'+school;
const yearPage=(school:string,academicYear=year)=>workspace(school)+'/subject-groups/'+academicYear;
const exact=(school:string,group='ACTIVE_1')=>yearPage(school)+'/'+group;
const stats='http://127.0.0.1:8024/health/subject-group';
type Trace={school:string;yearId?:string;op?:string;code?:string;method:string;body?:object}[];
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('the exact Curriculum year links to paged group metadata without preloading members or adding access',async({page,request})=>{
  await signIn(page);
  const entry=(school:string)=>workspace(school)+'/curriculum?year='+year;
  await page.goto(entry(denied));
  await expect(page.getByRole('link',{name:'Subject groups for this academic year'})).toHaveCount(0);
  expect((await page.goto(yearPage(denied)))?.status()).toBe(404);
  expect((await page.goto(yearPage(off)))?.status()).toBe(404);
  await page.goto(entry(reader));
  const link=page.getByRole('link',{name:'Subject groups for this academic year'});
  await expect(link).toBeVisible();
  const before=await(await request.get(stats)).json() as Trace;
  expect(before.some(call=>call.school===reader&&call.op?.startsWith('subject-groups'))).toBe(false);
  await link.click();
  await expect(page.getByRole('heading',{name:'Groups for Fictional Academic Year 2090'})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Create a subject group'})).toHaveCount(0);
  await page.getByRole('link',{name:'Next page',exact:true}).click();
  await expect(page.getByRole('link',{name:'Fictional group 22'})).toBeVisible();
  await page.getByRole('link',{name:'First page',exact:true}).click();
  await page.getByRole('link',{name:'Science and design'}).click();
  const saved=page.getByRole('region',{name:'Science and design'});
  await expect(saved.getByRole('listitem')).toHaveText(['SCIENCE · Fictional science','ART · Fictional art']);
  await expect(page.getByRole('heading',{name:'Edit saved subject group'})).toHaveCount(0);
  await expect(page.getByRole('heading',{name:'Permanent retirement'})).toHaveCount(0);
  expect((await page.goto(yearPage(reader,nextYear)+'/ACTIVE_1'))?.status()).toBe(404);
  expect((await page.goto(exact(reader)))?.headers()['cache-control']).toContain('no-store');
});
test('new order, stale edit and permanent retirement use one exact reviewed school-year code',async({page,context,request})=>{
  await signIn(page);
  await page.goto(yearPage(full));
  const create=page.getByRole('region',{name:'Create a subject group'});
  await create.getByLabel('Group code').fill('lab_1');
  await create.getByLabel('Group label').fill('Fictional labs');
  const choice=create.getByLabel('Available same-year subject');
  await expect(choice.locator('option[value="'+foreign+'"]')).toHaveCount(0);
  await choice.selectOption(science);
  await create.getByRole('button',{name:'Add selected subject'}).click();
  await choice.selectOption(art);
  await create.getByRole('button',{name:'Add selected subject'}).click();
  await create.getByRole('button',{name:'Move subject 1 down'}).click();
  await create.getByRole('button',{name:'Review exact subject group'}).click();
  const save=(tab:Page)=>tab.getByRole('form',{name:'Save reviewed subject group',exact:true});
  await expect(save(page).getByRole('listitem')).toHaveText(['ART · Fictional art','SCIENCE · Fictional science']);
  await expect(save(page).getByRole('button',{name:'Save reviewed subject group'})).toBeDisabled();
  await save(page).getByRole('checkbox').check();
  await save(page).getByRole('button',{name:'Save reviewed subject group'}).click();
  await expect(save(page).getByRole('status')).toContainText('Reviewed subject group saved');
  await save(page).getByRole('link',{name:'Check the current subject group'}).click();
  const stale=await context.newPage();
  await stale.goto(exact(full,'LAB_1'));
  for(const tab of [page,stale]){
    const edit=tab.getByRole('region',{name:'Edit saved subject group'});
    await edit.getByLabel('Group label').fill('Fictional lab studies');
    await edit.getByRole('button',{name:'Review exact subject group'}).click();
    await save(tab).getByRole('checkbox').check();
  }
  await save(page).getByRole('button',{name:'Save reviewed subject group'}).click();
  await expect(save(page).getByRole('status')).toContainText('Reviewed subject group saved');
  await save(stale).getByRole('button',{name:'Save reviewed subject group'}).click();
  await expect(save(stale).getByRole('alert')).toContainText('revision');await stale.close();
  await save(page).getByRole('link',{name:'Check the current subject group'}).click();
  const retire=page.getByRole('form',{name:'Review permanent subject group retirement'});
  await expect(retire.getByRole('button',{name:'Retire this reviewed group permanently'})).toBeDisabled();
  await retire.getByRole('checkbox').check();
  await retire.getByRole('button',{name:'Retire this reviewed group permanently'}).click();
  await expect(retire.getByRole('status')).toContainText('cannot be reused');
  await retire.getByRole('link',{name:'Check the current subject group'}).click();
  await expect(page.getByRole('region',{name:'Fictional lab studies'}).getByRole('listitem'))
    .toHaveText(['ART · Fictional art','SCIENCE · Fictional science']);
  await expect(retire).toHaveCount(0);
  await expect(page.getByRole('heading',{name:'Edit saved subject group'})).toHaveCount(0);
  const rows=await(await request.get(stats)).json() as Trace;
  expect(rows.filter(row=>row.school===full&&row.method!=='GET').map(row=>[row.method,row.yearId,row.code,row.body])).toEqual([
    ['PUT',year,'LAB_1',{expectedRevision:0,label:'Fictional labs',subjectIds:[art,science]}],
    ['PUT',year,'LAB_1',{expectedRevision:1,label:'Fictional lab studies',subjectIds:[art,science]}],
    ['POST',year,'LAB_1',{expectedRevision:2}],
  ]);
});
