import {expect,test,type Page} from '@playwright/test';
const dual='7945061a-1c24-4e9d-b2fb-8e623f738bdd',quizOnly='abeb036a-431a-4f7b-a2e3-ea83c44110a8',
  off='944658aa-83eb-44df-aa50-781e07d3876a',noGrant='73788afb-cbc8-4e30-9a26-6a771e626888';
const year='22ae9cbb-1cee-4ef1-9240-0f758cf19753',cls='0bb3d1a8-e11d-4eb1-803d-4139f9945562',
  course='ca72df99-0bfb-47b9-8884-59f3de37bb50',archived='ac62bf9b-c44f-4515-8e5c-22573c673c10',
  sibling='166cd0bc-0339-4a3a-97f3-17e932a0e1bf';
const root=(school:string,item:string)=>'/workspace/'+school+'/learning-courses/'+item;
const query=(classId=cls)=>'?year='+year+'&class='+classId;
const ticket=(school:string,item=course,classId=cls)=>root(school,item)+'/quizzes'+query(classId);
const stats='http://127.0.0.1:8024/health/staff-quiz-authoring';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('course entry uses only independent key-free capability; exact staff scope denies archived and sibling classes',async({page,request})=>{
  await signIn(page);
  for(const school of [off,noGrant]){
    await page.goto(root(school,course)+query());
    await expect(page.getByRole('link',{name:'Author course quizzes'})).toHaveCount(0);
    expect((await page.goto(ticket(school)))?.status()).toBe(404);
  }
  expect((await page.goto(ticket(dual,archived)))?.status()).toBe(404);
  expect((await page.goto(ticket(dual,course,sibling)))?.status()).toBe(404);
  expect((await page.goto(ticket(quizOnly)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:'Course quiz authoring'})).toBeVisible();
  await expect(page.getByRole('link',{name:'Back to course'})).toHaveCount(0);
  await page.goto(root(dual,course)+query());
  await expect(page.getByRole('link',{name:'Author course quizzes'})).toBeVisible();
  const initial=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===dual);
  expect(initial.map(({event}:{event:string})=>event)).toEqual(['capabilities']);
  await page.getByRole('link',{name:'Author course quizzes'}).click();
  await expect(page.getByRole('heading',{name:'Quizzes for this exact course'})).toBeVisible();
  await expect(page.getByText('Correct answer',{exact:false})).toHaveCount(0);
});
test('authorized teacher appends ordered choices, stale paper cannot publish, then exact reviewed paper freezes',async({page,context,request})=>{
  await signIn(page);
  await page.goto(ticket(dual));
  const create=page.getByRole('form',{name:'Create private quiz draft'});
  await create.getByLabel('Quiz title').fill('Fictional formative quiz');
  await create.getByRole('button',{name:'Create private draft'}).click();
  await create.getByRole('link',{name:'Open the created quiz draft'}).click();
  await expect(page.getByRole('heading',{name:'Fictional formative quiz',exact:true})).toBeVisible();
  await expect(page.getByRole('button',{name:'Publish and freeze quiz'})).toHaveCount(0);
  const append=page.getByRole('form',{name:'Append ordered quiz question'});
  const prompt=append.getByLabel('Question prompt');
  await expect(prompt).toBeEnabled();
  await prompt.fill('Which state <b>flows</b>?');
  await append.getByLabel('Choice 1',{exact:true}).fill('Solid');
  await append.getByLabel('Choice 2',{exact:true}).fill(' solid ');
  await append.getByRole('radio',{name:'Choice 2 is correct'}).check();
  await expect(append.getByText('Choices must be distinct',{exact:false})).toBeVisible();
  await expect(append.getByRole('button',{name:'Append question'})).toBeDisabled();
  await append.getByLabel('Choice 2',{exact:true}).fill('Liquid');
  await expect(append.getByRole('radio',{name:'Choice 2 is correct'})).not.toBeChecked();
  await append.getByRole('radio',{name:'Choice 2 is correct'}).check();
  await append.getByRole('button',{name:'Append question'}).click();
  const paper=page.getByRole('region',{name:'Ordered questions and staff answer key'});
  await expect(paper.getByRole('heading',{name:'1. Which state <b>flows</b>?'})).toBeVisible();
  await expect(paper.getByText('Liquid · Correct answer',{exact:true})).toBeVisible();
  await expect(paper.locator('b')).toHaveCount(0);

  const old=await context.newPage();
  await old.goto(page.url());
  const stale=old.getByRole('form',{name:'Review and publish exact quiz'});
  const staleConfirmation=stale.getByRole('checkbox');
  await expect(staleConfirmation).toBeEnabled();
  await staleConfirmation.check();
  await append.getByLabel('Question prompt').fill('What is brighter?');
  await append.getByLabel('Choice 1',{exact:true}).fill('Moon');
  await append.getByLabel('Choice 2',{exact:true}).fill('Sun');
  await append.getByRole('button',{name:'Add another choice'}).click();
  await append.getByLabel('Choice 3',{exact:true}).fill('Stone');
  await append.getByRole('radio',{name:'Choice 2 is correct'}).check();
  await append.getByRole('button',{name:'Append question'}).click();
  await expect(paper.getByRole('heading',{name:'2. What is brighter?'})).toBeVisible();
  await stale.getByRole('button',{name:'Publish and freeze quiz'}).click();
  await expect(stale.getByRole('alert')).toContainText('quiz or course changed');
  await old.close();

  const paperUrl=page.url();
  await page.getByRole('link',{name:'Preview questions without the answer key'}).click();
  const preview=page.getByRole('region',{name:'Preview questions'});
  const first=preview.getByRole('group',{name:'1. Which state <b>flows</b>?'});
  const second=preview.getByRole('group',{name:'2. What is brighter?'});
  await expect(first.getByRole('radio',{name:'Solid',exact:true})).toBeVisible();
  await first.getByRole('radio',{name:'Liquid',exact:true}).check();
  await second.getByRole('radio',{name:'Moon',exact:true}).check();
  await expect(first.getByRole('radio',{name:'Liquid',exact:true})).toBeChecked();
  await first.getByRole('radio',{name:'Solid',exact:true}).check();
  await expect(first.getByRole('radio',{name:'Liquid',exact:true})).not.toBeChecked();
  await expect(second.getByRole('radio',{name:'Moon',exact:true})).toBeChecked();
  await expect(preview.locator('form,input:checked[form],button')).toHaveCount(0);
  await expect(preview.locator('b')).toHaveCount(0);
  await expect(page.getByText('Correct answer',{exact:false})).toHaveCount(0);
  await expect(page.getByRole('button',{name:'Publish and freeze quiz'})).toHaveCount(0);
  expect(await page.content()).not.toContain('correctIndex');
  const rejected=new URL(page.url());
  rejected.searchParams.set('class',sibling);
  const denied=await context.newPage();
  expect((await denied.goto(rejected.href))?.status()).toBe(404);
  await expect(denied.getByRole('region',{name:'Preview questions'})).toHaveCount(0);
  await denied.close();
  await page.getByRole('link',{name:'Back to this staff quiz paper'}).click();
  await expect(page).toHaveURL(paperUrl);

  const publish=page.getByRole('form',{name:'Review and publish exact quiz'});
  await expect(publish.getByText('2 questions · Draft revision 2',{exact:false})).toBeVisible();
  await expect(publish.getByRole('button',{name:'Publish and freeze quiz'})).toBeDisabled();
  await publish.getByRole('checkbox').check();
  await publish.getByRole('button',{name:'Publish and freeze quiz'}).click();
  await expect(paper.getByText('Published · paper frozen',{exact:false})).toBeVisible();
  await expect(append).toHaveCount(0);
  await expect(publish).toHaveCount(0);
  const events=(await(await request.get(stats)).json()).filter(({event}:{event:string})=>['created','appended','published'].includes(event));
  expect(events.map(({event,expectedRevision}:{event:string;expectedRevision?:number})=>[event,expectedRevision??null]))
    .toEqual([['created',null],['appended',0],['appended',1],['published',2]]);
});
