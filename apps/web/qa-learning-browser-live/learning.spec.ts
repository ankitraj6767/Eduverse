import {expect,test,type BrowserContext,type Page,type Request} from '@playwright/test';
const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';
const year='ac710000-0000-4000-8000-000000000002',cls='ac710000-0000-4000-8000-000000000003';
const courseTitle='Synthetic private science course',summary='Synthetic course overview.';
const lessons=[{title:'First synthetic reading',body:'Literal first reading.'},{title:'Second synthetic reading',body:'Literal second reading.'}] as const;
const staff=(school=cedar)=>'/workspace/'+school+'/learning-courses';
const own=(school=cedar)=>'/workspace/'+school+'/my-learning';
const detail=(school:string,id:string)=>own(school)+'?view=self&course='+id;
const secrets=[courseTitle,summary,...lessons.flatMap(l=>[l.title,l.body])];
const uuid=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;
function password(name:string){
 const p=process.env[name];if(!p||!/^[a-f0-9]{40}$/.test(p))throw new Error('Missing disposable fixture password.');return p;
}
async function login(page:Page,context:BrowserContext,name:string,p:string,school:'Cedar'|'Willow'){
 await page.goto('/workspace');
 await page.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
 await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
 expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
 await page.locator('#username').fill(name);await page.locator('#password').fill(p);await page.locator('#kc-login').click();
 await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
 const cookies=(await context.cookies(base)).filter(c=>c.name==='eduverse-session');
 expect(cookies.length===1&&cookies[0]?.httpOnly===true).toBe(true);
 await expect(page.getByRole('link',{name:new RegExp(school+' School')})).toHaveCount(1);
 await expect(page.getByRole('link',{name:new RegExp((school==='Cedar'?'Willow':'Cedar')+' School')})).toHaveCount(0);
}
async function admitted(page:Page,path:string){
 const response=await page.goto(path);expect(response?.status()).toBe(200);
 expect(response?.headers()['cache-control']).toContain('no-store');
}
async function denied(page:Page,path:string){
 const result=await page.goto(path);
 expect(result?.status()===404&&new URL(result.url()).origin===base).toBe(true);
 expect(result?.headers()['cache-control']).toContain('no-store');
 if(!result)throw new Error('Missing private denial');
 const raw=await result.text(),shown=await page.locator('body').innerText();
 expect(secrets.some(v=>raw.includes(v)||shown.includes(v))).toBe(false);
 await expect(page.getByRole('button',{name:/^Mark .* complete$/})).toHaveCount(0);
}
async function firstNotMarked(page:Page,position:number){
 await page.getByRole('link',{name:'Check first lesson not marked complete',exact:true}).click();
 await expect(page.getByRole('heading',{name:'First lesson not marked complete'})).toBeVisible();
 await expect(page.getByText('Lesson '+position+': '+lessons[position-1].title,{exact:true})).toBeVisible();
}
test('genuine learning browser preserves own completion and archives only reviewed course',async({browser})=>{
 if(process.env.EDUVERSE_LEARNING_SIGNED_BROWSER!=='1')throw new Error('Independent disposable learning launcher required.');
 const a=await browser.newContext({baseURL:base}),l=await browser.newContext({baseURL:base}),p=await browser.newContext({baseURL:base}),f=await browser.newContext({baseURL:base});
 try{
  const author=await a.newPage(),learner=await l.newPage(),peer=await p.newPage(),foreign=await f.newPage();
  await login(author,a,'synthetic-registrar',password('EDUVERSE_SMOKE_PASSWORD'),'Cedar');
  await login(learner,l,'synthetic-platform-operator',password('EDUVERSE_SMOKE_OPERATOR_PASSWORD'),'Cedar');
  await login(peer,p,'synthetic-new-member',password('EDUVERSE_SMOKE_INVITE_PASSWORD'),'Cedar');
  await login(foreign,f,'synthetic-school-owner',password('EDUVERSE_SMOKE_OWNER_PASSWORD'),'Willow');
  await admitted(author,staff()+'?'+new URLSearchParams({year,class:cls}));
  const draft=author.getByRole('form',{name:'Create course draft'});
  await draft.getByLabel('Course subject').selectOption({label:'Synthetic science (SCI)'});
  await draft.getByLabel('Course title').fill(courseTitle);
  await draft.getByLabel('Plain-text summary').fill(summary);
  await draft.getByRole('button',{name:'Save private course draft'}).click();
  await author.getByRole('link',{name:'Open created course draft'}).click();
  await expect(author.getByRole('heading',{name:courseTitle,level:1,exact:true})).toBeVisible();
  const exact=new URL(author.url()),id=exact.pathname.split('/').at(-1)??'';
  expect(exact.origin===base&&exact.pathname===staff()+'/'+id&&uuid.test(id)).toBe(true);
  expect(Object.fromEntries(exact.searchParams)).toEqual({year,class:cls});
  const add=author.getByRole('form',{name:'Add a plain-text lesson'});
  for(const [i,lesson] of lessons.entries()){
   await add.getByLabel('Lesson title').fill(lesson.title);
   await add.getByLabel('Lesson text').fill(lesson.body);
   await add.getByRole('button',{name:'Append lesson'}).click();
   await expect(author.getByRole('heading',{name:(i+1)+'. '+lesson.title,exact:true})).toBeVisible();
  }
  await denied(learner,detail(cedar,id));await denied(peer,detail(cedar,id));
  await denied(learner,exact.pathname+exact.search);
  await denied(foreign,detail(cedar,id));await denied(foreign,detail(willow,id));
  const publish=author.getByRole('form',{name:'Review course publication'});
  await expect(publish.getByRole('button',{name:'Publish course',exact:true})).toBeDisabled();
  await publish.getByLabel('I reviewed this exact course, lesson order, and class.').check();
  await publish.getByRole('button',{name:'Publish course',exact:true}).click();
  await expect(author.getByText('Published · lessons frozen')).toBeVisible();
  await expect(add).toHaveCount(0);
  await admitted(learner,own()+'?view=self');
  await learner.getByRole('link',{name:'Read course '+courseTitle,exact:true}).click();
  await expect(learner.getByRole('heading',{name:courseTitle,exact:true})).toBeVisible();
  await expect(learner.getByText('0 of 2 lessons completed.',{exact:true})).toBeVisible();
  await admitted(peer,detail(cedar,id));
  await expect(peer.getByText('0 of 2 lessons completed.',{exact:true})).toBeVisible();
  await firstNotMarked(learner,1);
  const focus=learner.getByRole('link',{name:'Open this focused lesson',exact:true});
  const focusedHref=await focus.getAttribute('href');
  expect(focusedHref?.startsWith(own()+'/courses/'+id+'/lessons/')===true).toBe(true);
  await focus.click();
  await expect(learner.getByRole('article',{name:lessons[0].title})).toBeVisible();
  await expect(learner.getByText(lessons[0].body,{exact:true})).toBeVisible();
  await expect(learner.getByText(lessons[1].body,{exact:true})).toHaveCount(0);
  await expect(learner.getByRole('button',{name:/^Mark .* complete$/})).toHaveCount(0);
  await learner.getByRole('link',{name:'Review completion for this lesson',exact:true}).click();
  const review=new URL(learner.url());
  expect(review.origin===base&&review.pathname===focusedHref+'/completion').toBe(true);
  const mark=learner.getByRole('button',{name:'Mark '+lessons[0].title+' complete',exact:true});
  await expect(mark).toBeEnabled();
  let sends=0;
  const observe=(q:Request)=>{const u=new URL(q.url());if(q.method()==='POST'&&u.origin===base&&u.pathname===review.pathname)sends++;};
  learner.on('request',observe);
  try{
   await mark.click();
   await expect(learner.getByRole('status').filter({hasText:'Lesson completion saved.'})).toBeVisible();
   await expect(mark).toHaveCount(0);
   expect(sends).toBe(1);
  }finally{learner.off('request',observe);}
  await firstNotMarked(learner,2);
  await admitted(learner,detail(cedar,id));
  await expect(learner.getByText('1 of 2 lessons completed.',{exact:true})).toBeVisible();
  await admitted(peer,detail(cedar,id));
  await expect(peer.getByText('0 of 2 lessons completed.',{exact:true})).toBeVisible();
  await firstNotMarked(peer,1);
  await denied(foreign,detail(cedar,id));await denied(foreign,detail(willow,id));
  const archive=author.getByRole('form',{name:'Review course archival'});
  await expect(archive.getByRole('button',{name:'Archive course permanently'})).toBeDisabled();
  await archive.getByLabel('I reviewed this exact course and class. Archive it permanently.').check();
  await archive.getByRole('button',{name:'Archive course permanently'}).click();
  await expect(author.getByText('Archived permanently',{exact:false})).toBeVisible();
  await expect(archive).toHaveCount(0);
  for(const page of [learner,peer]){
   await denied(page,detail(cedar,id));
   await denied(page,own()+'/courses/'+id+'/continue');
   await denied(page,review.pathname);
   await admitted(page,own()+'?view=self');
   await expect(page.getByRole('link',{name:'Read course '+courseTitle,exact:true})).toHaveCount(0);
  }
 }finally{await Promise.all([a.close(),l.close(),p.close(),f.close()]);}
});
