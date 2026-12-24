import {expect,test,type BrowserContext,type Page,type Request} from '@playwright/test';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';
const child='ac730000-0000-4000-8000-000000000005',classmate='ac730000-0000-4000-8000-000000000006';
const course='ac730000-0000-4000-8000-000000000008',quiz='ac730000-0000-4000-8000-000000000010';
const cedarCourse='Synthetic Cedar private quiz course',willowCourse='Synthetic Willow independent course';
const quizTitle='Synthetic Cedar published quiz',foreignQuiz='Synthetic Willow independent quiz';
const prompts=['Cedar synthetic question one?','Cedar synthetic question two?'] as const;
const choices=['Cedar choice one A','Cedar choice one B','Cedar choice two C','Cedar choice two D'] as const;
const privatePaper=[...prompts,...choices];
const sensitive=[cedarCourse,quizTitle,...privatePaper];
const phases=['context','login-guardian','login-learner','login-classmate','login-foreign','before-score','learner-paper',
  'review','wrong-scope','confirm','learner-saved','classmate-check','guardian-score','foreign-check','final'] as const;
function phase(value:typeof phases[number]){
 const scratch=process.env.TMPDIR;
 if(!scratch||!/^\/tmp\/eduverse-quiz-browser\.[A-Za-z0-9]+$/.test(scratch)||!phases.includes(value))
  throw new Error('Missing private quiz scratch');
 writeFileSync(join(scratch,'quiz-browser.phase'),value+'\n',{encoding:'ascii',mode:0o600});
}
const ownerPath=(school=cedar)=>'/workspace/'+school+'/my-learning';
const quizPath=(school=cedar)=>ownerPath(school)+'/quizzes';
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
 const result=await page.goto(path);expect(result?.status()).toBe(200);
 expect(result?.headers()['cache-control']).toContain('no-store');
}
async function denied(page:Page,path:string){
 const result=await page.goto(path);
 expect(result?.status()===404&&new URL(result.url()).origin===base).toBe(true);
 expect(result?.headers()['cache-control']).toContain('no-store');
 if(!result)throw new Error('Missing private denial');
 const raw=await result.text(),shown=await page.locator('body').innerText();
 expect(sensitive.some(v=>raw.includes(v)||shown.includes(v))).toBe(false);
 await expect(page.getByRole('form',{name:'Answer quiz questions'})).toHaveCount(0);
 await expect(page.getByRole('button',{name:'Submit quiz'})).toHaveCount(0);
}
async function noPaper(page:Page){
 const html=await page.content(),shown=await page.locator('body').innerText();
 expect(privatePaper.some(value=>html.includes(value)||shown.includes(value))).toBe(false);
 await expect(page.getByRole('radio')).toHaveCount(0);
 await expect(page.getByRole('form',{name:'Answer quiz questions'})).toHaveCount(0);
 await expect(page.getByRole('button',{name:'Submit quiz'})).toHaveCount(0);
}
async function opaqueLink(page:Page,name:string,school=cedar){
 const link=page.getByRole('link',{name,exact:true}),href=await link.getAttribute('href');
 if(!href)throw new Error('Missing exact quiz selection');
 const url=new URL(href,base);
 expect(url.origin===base&&url.pathname===quizPath(school)&&url.searchParams.has('selection')).toBe(true);
 expect([child,classmate,course,quiz].some(id=>href.includes(id))).toBe(false);
 await link.click();
 return url.pathname+url.search;
}
async function learnerPaper(page:Page,school=cedar,title=cedarCourse,assessment=quizTitle){
 await admitted(page,ownerPath(school)+'?view=self');
 await page.getByRole('link',{name:'Read course '+title,exact:true}).click();
 await opaqueLink(page,'Open course quizzes',school);
 await opaqueLink(page,'Open quiz '+assessment,school);
}
async function linkedList(page:Page){
 await admitted(page,ownerPath()+'?view=children');
 await expect(page.getByRole('heading',{name:'Choose a linked child',exact:true})).toBeVisible();
 await expect(page.getByRole('link',{name:'View courses for Synthetic quiz classmate',exact:true})).toHaveCount(0);
 await page.getByRole('link',{name:'View courses for Synthetic quiz learner',exact:true}).click();
 await page.getByRole('link',{name:'Read course '+cedarCourse,exact:true}).click();
 await opaqueLink(page,'View quiz scores');
 await expect(page.getByRole('heading',{name:'Quiz scores for Synthetic quiz learner'})).toBeVisible();
 await noPaper(page);
}
test('genuine learner quiz attempt exposes only the exact linked guardian score',async({browser})=>{
 if(process.env.EDUVERSE_QUIZ_SIGNED_BROWSER!=='1')throw new Error('Independent disposable quiz launcher required.');
 phase('context');
 const g=await browser.newContext({baseURL:base}),l=await browser.newContext({baseURL:base}),p=await browser.newContext({baseURL:base}),f=await browser.newContext({baseURL:base});
 try{
  const guardian=await g.newPage(),learner=await l.newPage(),peer=await p.newPage(),foreign=await f.newPage();
  phase('login-guardian');await login(guardian,g,'synthetic-registrar',password('EDUVERSE_SMOKE_PASSWORD'),'Cedar');
  phase('login-learner');await login(learner,l,'synthetic-platform-operator',password('EDUVERSE_SMOKE_OPERATOR_PASSWORD'),'Cedar');
  phase('login-classmate');await login(peer,p,'synthetic-new-member',password('EDUVERSE_SMOKE_INVITE_PASSWORD'),'Cedar');
  phase('login-foreign');await login(foreign,f,'synthetic-school-owner',password('EDUVERSE_SMOKE_OWNER_PASSWORD'),'Willow');
  phase('before-score');await linkedList(guardian);
  await expect(guardian.getByText('No published quiz scores have been recorded on this page.',{exact:true})).toBeVisible();
  await expect(guardian.getByRole('link',{name:'View score for '+quizTitle})).toHaveCount(0);
  phase('learner-paper');await learnerPaper(learner);
  const form=learner.getByRole('form',{name:'Answer quiz questions'});
  for(const prompt of prompts)await expect(form.getByText(prompt,{exact:false})).toBeVisible();
  await expect(form.getByRole('button',{name:'Review answers'})).toBeDisabled();
  expect((await learner.content()).includes('correctIndex')).toBe(false);
  await form.getByRole('radio',{name:choices[1],exact:true}).check();
  await form.getByRole('radio',{name:choices[3],exact:true}).check();
  await form.getByRole('button',{name:'Review answers',exact:true}).click();
  phase('review');await expect(learner.getByRole('heading',{name:'Review exact answers',exact:true})).toBeVisible();
  await expect(learner.getByText('Selected: '+choices[1],{exact:true})).toBeVisible();
  await expect(learner.getByText('Selected: '+choices[3],{exact:true})).toBeVisible();
  const review=new URL(learner.url()),submit=learner.getByRole('button',{name:'Submit quiz',exact:true});
  expect(review.origin===base&&review.pathname===quizPath()&&review.searchParams.has('selection')).toBe(true);
  await expect(submit).toBeDisabled();
  phase('wrong-scope');
  await denied(guardian,review.pathname+review.search);
  await denied(peer,review.pathname+review.search);
  await denied(foreign,review.pathname+review.search);
  await denied(guardian,ownerPath()+'?view=children&child='+classmate+'&course='+course);
  await denied(guardian,quizPath()+'?child='+child+'&quiz='+quiz);
  // Read-only guardian list remains empty before the deliberate confirmation.
  await linkedList(guardian);
  await expect(guardian.getByText('No published quiz scores have been recorded on this page.',{exact:true})).toBeVisible();
  phase('confirm');
  const confirm=learner.getByLabel('I confirm these exact answers and understand they cannot be changed after submission.');
  await confirm.check();
  await expect(submit).toBeEnabled();
  let sends=0;
  const observe=(q:Request)=>{const u=new URL(q.url());if(q.method()==='POST'&&u.origin===base&&u.pathname===review.pathname)sends++;};
  learner.on('request',observe);
  try{
   await submit.click();
   await expect(learner.getByRole('main').getByRole('status')).toContainText('Quiz submitted. Score: 1 out of 2.');
   await expect(submit).toHaveCount(0);
   expect(sends).toBe(1);
  }finally{learner.off('request',observe);}
  phase('learner-saved');await learner.reload();
  await expect(learner.getByRole('heading',{name:'Saved quiz result',exact:true})).toBeVisible();
  await expect(learner.getByText('Score: 1 out of 2.',{exact:true})).toBeVisible();
  await noPaper(learner);
  phase('classmate-check');await learnerPaper(peer);
  await expect(peer.getByRole('form',{name:'Answer quiz questions'})).toBeVisible();
  await expect(peer.getByText('Score: 1 out of 2.',{exact:true})).toHaveCount(0);
  await expect(peer.getByRole('button',{name:'Review answers'})).toBeDisabled();
  phase('guardian-score');await linkedList(guardian);
  const guardianScore=await opaqueLink(guardian,'View score for '+quizTitle);
  await expect(guardian.getByRole('heading',{name:quizTitle,exact:true})).toBeVisible();
  await expect(guardian.getByText('Score: 1 out of 2.',{exact:true})).toBeVisible();
  await noPaper(guardian);
  await denied(peer,guardianScore);await denied(learner,guardianScore);await denied(foreign,guardianScore);
  phase('foreign-check');
  await learnerPaper(foreign,willow,willowCourse,foreignQuiz);
  await expect(foreign.getByRole('form',{name:'Answer quiz questions'})).toBeVisible();
  await expect(foreign.getByText('Score: 1 out of 2.',{exact:true})).toHaveCount(0);
  expect(sensitive.some(value=>(foreign.url()).includes(value))).toBe(false);
  const foreignHtml=await foreign.content();expect(sensitive.some(value=>foreignHtml.includes(value))).toBe(false);
  // Same local course/quiz identifiers in Willow cannot resolve Cedar's review.
  await denied(foreign,review.pathname.replace(cedar,willow)+review.search);
  phase('final');
  await admitted(guardian,guardianScore);
  await expect(guardian.getByText('Score: 1 out of 2.',{exact:true})).toBeVisible();
  await noPaper(guardian);
 }finally{await Promise.all([g.close(),l.close(),p.close(),f.close()]);}
});
