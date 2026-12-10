import {expect,test,type Page} from '@playwright/test';

const teacher='/workspace/8554818c-eb0d-41af-8c34-e89ed704ac82';
const reader='/workspace/c39b7dea-600e-4094-93e4-1be402f6bba9';
const disabled='/workspace/e348dc0f-d58f-4d73-9b43-d4631545e7ac';
const base='/learning-courses';
const year='2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f';
const cls='cc7179b4-2e10-4c28-ac76-543144c29a27';
const other='a941b6f2-b08c-4f00-8cf7-ee0903108564';
const foreign='28d2a03d-af73-4a76-b82f-85286f7f6d23';
const stats='http://127.0.0.1:8024/health/staff-learning';
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
function scope(school:string, id=cls) {return school+base+'?'+new URLSearchParams({year,class:id});}
test('learning is school-gated and an assigned reader receives published content without any authoring controls',async({page})=>{
  await login(page);
  await page.goto(disabled);
  await expect(page.getByRole('link',{name:'Class learning courses'})).toHaveCount(0);
  expect((await page.goto(disabled+base))?.status()).toBe(404);
  expect((await page.goto(scope(teacher,foreign)))?.status()).toBe(404);
  await page.goto(scope(reader));
  await expect(page.getByText('You may view published courses only.')).toBeVisible();
  await expect(page.getByRole('form',{name:'Create course draft'})).toHaveCount(0);
  await page.getByRole('link',{name:'Fixture published science'}).click();
  await expect(page.getByText('A private published reading.')).toBeVisible();
  await expect(page.getByRole('form',{name:'Review course archival'})).toHaveCount(0);
});
test('assigned teacher adds plain-text lessons, must reconfirm changed revision, then publishes and archives exactly',async({page,context,request})=>{
  await login(page);
  await page.setViewportSize({width:320,height:820});
  await page.goto(teacher);
  await page.getByRole('link',{name:'Class learning courses'}).click();
  await expect(page.getByRole('heading',{name:'Select an assigned class'})).toBeVisible();
  await page.getByRole('link',{name:'Open courses for Write Class section A, Fixture Year'}).click();
  await page.getByLabel('Course subject').selectOption({label:'Fixture Science (SCI)'});
  await page.getByLabel('Course title').fill('Fictional course draft');
  await page.getByLabel('Plain-text summary').fill('Fixture course summary');
  await page.getByRole('button',{name:'Save private course draft'}).click();
  await page.getByRole('link',{name:'Open created course draft'}).click();
  await expect(page.getByRole('heading',{name:'Fictional course draft',level:1})).toBeVisible();
  const exact=page.url();
  const id=new URL(exact).pathname.split('/').at(-1);
  await expect(page.getByRole('button',{name:'Publish course',exact:true})).toHaveCount(0);
  await expect(page.getByText('No lessons yet.',{exact:false})).toBeVisible();
  await page.getByLabel('Lesson title').fill('First lesson');
  await page.getByLabel('Lesson text').fill('<em>Only plain-text reading</em>\nSecond line.');
  await page.getByRole('button',{name:'Append lesson'}).click();
  await expect(page.getByRole('heading',{name:'1. First lesson'})).toBeVisible();
  await expect(page.getByText('<em>Only plain-text reading</em>',{exact:false})).toBeVisible();
  await expect(page.locator('em',{hasText:'Only plain-text reading'})).toHaveCount(0);
  expect(await page.content()).not.toContain('never-expose-learning-staff');
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
  const publish=page.getByRole('form',{name:'Review course publication'});
  await expect(publish.getByText('Write Class · Section A · Fixture Year',{exact:false})).toBeVisible();
  await expect(publish.getByRole('button',{name:'Publish course',exact:true})).toBeDisabled();
  await publish.getByLabel('I reviewed this exact course, lesson order, and class.').check();

  const stale=await context.newPage();
  const pageLoad=await stale.goto(exact);
  expect(pageLoad?.status()).toBe(200);
  expect(pageLoad?.headers()['cache-control']).toContain('no-store');
  const prior=stale.getByRole('form',{name:'Review course publication'});
  await prior.getByLabel('I reviewed this exact course, lesson order, and class.').check();
  await page.getByLabel('Lesson title').fill('Second lesson');
  await page.getByLabel('Lesson text').fill('An additional reviewed lesson.');
  await page.getByRole('button',{name:'Append lesson'}).click();
  await expect(page.getByRole('heading',{name:'2. Second lesson'})).toBeVisible();
  await expect(publish.getByRole('button',{name:'Publish course',exact:true})).toBeDisabled();
  await prior.getByRole('button',{name:'Publish course',exact:true}).click();
  await expect(prior.getByRole('alert')).toContainText('course changed');
  expect((await (await request.get(stats)).json()).mutations.filter(({courseId}:{courseId:string})=>courseId===id)).toHaveLength(0);
  expect((await stale.goto(exact.replace(cls,other)))?.status()).toBe(404);
  await stale.close();
  await publish.getByLabel('I reviewed this exact course, lesson order, and class.').check();
  await publish.getByRole('button',{name:'Publish course',exact:true}).click();
  await expect(page.getByText('Published · lessons frozen')).toBeVisible();
  await expect(page.getByRole('form',{name:'Add a plain-text lesson'})).toHaveCount(0);
  const archive=page.getByRole('form',{name:'Review course archival'});
  await expect(archive.getByRole('button',{name:'Archive course permanently'})).toBeDisabled();
  await archive.getByLabel('I reviewed this exact course and class. Archive it permanently.').check();
  await archive.getByRole('button',{name:'Archive course permanently'}).click();
  await expect(page.getByText('Archived permanently',{exact:false})).toBeVisible();
  await expect(archive).toHaveCount(0);
  const result=await (await request.get(stats)).json();
  expect(result.broadInstructorReads).toEqual([]);
  expect(result.mutations.filter(({courseId}:{courseId:string})=>courseId===id).map(({state,expectedRevision}:{state:string;expectedRevision:number})=>[state,expectedRevision]))
    .toEqual([['PUBLISHED',2],['ARCHIVED',3]]);
});

test('an incomplete acknowledgement of a saved course publication requires an exact read, never another publish',async({page,request})=>{
  await login(page);
  await page.goto(scope(teacher));
  const draft=page.getByRole('form',{name:'Create course draft'});
  const title='Synthetic publication acknowledgement';
  await draft.getByLabel('Course subject').selectOption({label:'Fixture Science (SCI)'});
  await draft.getByLabel('Course title').fill(title);
  await draft.getByLabel('Plain-text summary').fill('Reviewed synthetic summary.');
  await draft.getByRole('button',{name:'Save private course draft'}).click();
  await page.getByRole('link',{name:'Open created course draft'}).click();
  await expect(page.getByRole('heading',{name:title,level:1,exact:true})).toBeVisible();
  const exact=new URL(page.url());
  const id=exact.pathname.split('/').at(-1);
  expect(id).toMatch(/^[0-9a-f-]{36}$/);
  expect(Object.fromEntries(exact.searchParams)).toEqual({year,class:cls});
  const add=page.getByRole('form',{name:'Add a plain-text lesson'});
  await add.getByLabel('Lesson title').fill('Synthetic exact lesson');
  await add.getByLabel('Lesson text').fill('Original synthetic lesson text.');
  await add.getByRole('button',{name:'Append lesson'}).click();
  await expect(page.getByRole('heading',{name:'1. Synthetic exact lesson',exact:true})).toBeVisible();
  const hook=stats+'/'+id+'/incomplete-publication';
  const armed=await request.post(hook);
  expect(armed.status()).toBe(200);
  expect(await armed.json()).toEqual({attempts:0,emitted:false});

  const publish=page.getByRole('form',{name:'Review course publication'});
  await publish.getByLabel('I reviewed this exact course, lesson order, and class.').check();
  await publish.getByRole('button',{name:'Publish course',exact:true}).click();
  await expect(publish.getByRole('alert')).toContainText('The save could not be confirmed.');
  await expect(publish.getByRole('button',{name:'Publish course',exact:true})).toBeDisabled();
  await expect(page.getByText('Course published and lessons frozen.',{exact:true})).toHaveCount(0);
  expect(await(await request.get(hook)).json()).toEqual({attempts:1,emitted:true});
  const reload=publish.getByRole('link',{name:'Reload current course',exact:true});
  await expect(reload).toHaveAttribute('href',exact.pathname+exact.search);
  const [response]=await Promise.all([
    page.waitForResponse(reply=>reply.url()===exact.href&&reply.request().method()==='GET'&&reply.request().isNavigationRequest()),
    reload.click(),
  ]);
  expect(response.status()).toBe(200);
  expect(response.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:title,level:1,exact:true})).toBeVisible();
  await expect(page.getByText('Published · lessons frozen')).toBeVisible();
  await expect(page.getByText('Original synthetic lesson text.',{exact:true})).toBeVisible();
  await expect(publish).toHaveCount(0);
  await expect(page.getByRole('form',{name:'Review course archival'}).getByRole('button',{name:'Archive course permanently'})).toBeDisabled();
  expect(await(await request.get(hook)).json()).toEqual({attempts:1,emitted:true});
  const trace=await(await request.get(stats)).json();
  expect(trace.mutations.filter(({courseId}:{courseId:string})=>courseId===id))
    .toEqual([{courseId:id,state:'PUBLISHED',expectedRevision:1}]);
});
