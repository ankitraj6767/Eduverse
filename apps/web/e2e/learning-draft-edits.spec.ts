import {expect,test} from '@playwright/test';

const teacher='/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const reader='/workspace/c39b7dea-600e-4094-93e4-1be402f6bba9';
const year='2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const cls='cc7179b4-2e10-4c28-ac76-543144c29a27';
const list=teacher+'/learning-courses?'+new URLSearchParams({year,class:cls});
const stats='http://127.0.0.1:8024/health/staff-learning';

test.describe.configure({timeout:120_000});
test('edits existing draft text at its exact revision, preserves order and stale unsaved text, and freezes on publication',async({page,context,request})=>{
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  await page.goto(list.replace(teacher,reader));
  await page.getByRole('link',{name:'Fixture published science'}).click();
  await expect(page.getByRole('heading',{name:'Fixture published science',level:1})).toBeVisible();
  await expect(page.getByText('Edit course details',{exact:true})).toHaveCount(0);
  await expect(page.getByText('Edit lesson 1',{exact:true})).toHaveCount(0);

  await page.goto(list);
  await page.getByLabel('Course subject').selectOption({label:'Fixture Science (SCI)'});
  await page.getByLabel('Course title').fill('Draft before editing');
  await page.getByLabel('Plain-text summary').fill('Original summary');
  await page.getByRole('button',{name:'Save private course draft'}).click();
  await page.getByRole('link',{name:'Open created course draft'}).click();
  await expect(page.getByRole('heading',{name:'Draft before editing',level:1})).toBeVisible();
  const exact=page.url();
  for(const [title,body] of [['First lesson before','First body before'],['Second lesson fixed','Second body fixed']]){
    await page.getByLabel('Lesson title',{exact:true}).fill(title);
    await page.getByLabel('Lesson text',{exact:true}).fill(body);
    await page.getByRole('button',{name:'Append lesson'}).click();
    await expect(page.getByRole('heading',{name:title,exact:false})).toBeVisible();
  }
  const courseForm=page.getByRole('form',{name:'Edit course details'});
  const lessonOne=page.getByRole('form',{name:'Edit lesson 1'});
  const lessonTwo=page.getByRole('form',{name:'Edit lesson 2'});
  const publish=page.getByRole('form',{name:'Review course publication'});
  await publish.getByLabel('I reviewed this exact course, lesson order, and class.').check();
  await page.getByText('Edit course details',{exact:true}).click();
  await page.getByText('Edit lesson 2',{exact:true}).click();
  await lessonTwo.getByLabel('Saved lesson text').fill('Unsaved second lesson held locally');
  await expect(courseForm.getByLabel('Draft title')).toHaveValue('Draft before editing');
  await courseForm.getByLabel('Draft title').fill('Draft after editing');
  await courseForm.getByLabel('Draft summary').fill('Edited summary\nPlain second line');
  await courseForm.getByRole('button',{name:'Save course details'}).click();
  await expect(page.getByRole('heading',{name:'Draft after editing',level:1})).toBeVisible();
  await expect(page.getByRole('paragraph').filter({hasText:'Edited summary Plain second line'})).toBeVisible();
  await expect(publish.getByRole('button',{name:'Publish course',exact:true})).toBeDisabled();
  await expect(lessonTwo.getByRole('alert')).toContainText('changed while you were editing');
  await expect(lessonTwo.getByLabel('Saved lesson text')).toHaveValue('Unsaved second lesson held locally');
  await expect(lessonTwo.getByRole('button',{name:'Save lesson 2'})).toBeDisabled();

  const stale=await context.newPage();
  await stale.goto(exact);
  await stale.getByText('Edit course details',{exact:true}).click();
  const staleForm=stale.getByRole('form',{name:'Edit course details'});
  await staleForm.getByLabel('Draft summary').fill('Do not overwrite newer revision');
  await page.getByText('Edit lesson 1',{exact:true}).click();
  await lessonOne.getByLabel('Saved lesson title').fill('First lesson after');
  await lessonOne.getByLabel('Saved lesson text').fill('<em>Keep as plain text</em>');
  await lessonOne.getByRole('button',{name:'Save lesson 1'}).click();
  await expect(page.getByRole('heading',{name:'1. First lesson after'})).toBeVisible();
  await expect(page.getByRole('heading',{name:'2. Second lesson fixed'})).toBeVisible();
  await expect(page.getByRole('paragraph').filter({hasText:'<em>Keep as plain text</em>'})).toBeVisible();
  await expect(page.locator('em',{hasText:'Keep as plain text'})).toHaveCount(0);
  await staleForm.getByRole('button',{name:'Save course details'}).click();
  await expect(staleForm.getByRole('alert')).toContainText('Your unsaved text is still here');
  await expect(staleForm.getByLabel('Draft summary')).toHaveValue('Do not overwrite newer revision');
  await expect(staleForm.getByRole('button',{name:'Save course details'})).toBeDisabled();
  await stale.close();

  await publish.getByLabel('I reviewed this exact course, lesson order, and class.').check();
  await publish.getByRole('button',{name:'Publish course',exact:true}).click();
  await expect(page.getByText('Published · lessons frozen')).toBeVisible();
  await expect(page.getByText('Edit course details',{exact:true})).toHaveCount(0);
  await expect(page.getByText('Edit lesson 1',{exact:true})).toHaveCount(0);
  const records=await (await request.get(stats)).json();
  const id=new URL(exact).pathname.split('/').at(-1);
  expect(records.edits.filter(({courseId}:{courseId:string})=>courseId===id)).toEqual([
    {courseId:id,kind:'metadata',expectedRevision:2},{courseId:id,kind:'lesson',position:1,expectedRevision:3},
  ]);
  expect(records.mutations.filter(({courseId}:{courseId:string})=>courseId===id)).toEqual([
    {courseId:id,state:'PUBLISHED',expectedRevision:4},
  ]);
});
