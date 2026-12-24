import {expect,test,type BrowserContext,type Page} from '@playwright/test';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001';
const year='ac710000-0000-4000-8000-000000000002',cls='ac710000-0000-4000-8000-000000000003';
const home=(school=cedar)=>'/workspace/'+school+'/my-conferences';
const staff=(school=cedar)=>'/workspace/'+school+'/conference-slots';
const primary='Synthetic first child',sibling='Synthetic sibling child',peerChild='Synthetic peer child';
const source='Synthetic original conference',target='Synthetic replacement conference',siblingSlot='Synthetic sibling conference';
const secrets=[primary,sibling,peerChild,source,target,siblingSlot];
// Private local sentinel accepts only fixed phase names; never writes assertion details.
const browserPhases=["context","login-teacher","login-guardian","login-peer","login-foreign","plan-source","plan-target","browse-teacher","browse-sibling","browse-primary","reserve-original","review-replacement","deny-peer-foreign","deny-sibling","confirm-reopen","confirm-initial-disabled","confirm-check","confirm-submit","confirm-result","confirm-ui-fresh","confirm-ui-observed","confirm-ui-uncertain","confirm-ui-stale","confirm-ui-unavailable","confirm-ui-none","historical-first","cancel-destination","historical-cancelled","final-scope"] as const;
type BrowserPhase=typeof browserPhases[number];
function phase(value:BrowserPhase){
 const scratch=process.env.TMPDIR;
 if(!scratch||!/^\/tmp\/eduverse-conference-browser\.[A-Za-z0-9]+$/.test(scratch)||!browserPhases.includes(value))throw new Error('Missing private conference scratch');
 writeFileSync(join(scratch,'conference-browser.phase'),value+'\n',{encoding:'ascii',mode:0o600});
}
// Failure-only, fixed existing UI outcomes. Never read or emit DOM text, URLs or error details.
async function confirmUiOutcome(page:Page):Promise<BrowserPhase>{
 const form=page.getByRole('form',{name:'Confirm exact conference reschedule'});
 const known=[
  ['confirm-ui-fresh','The recorded conference reschedule has been verified.'],
  ['confirm-ui-observed','Matching historical conference reschedule evidence was observed. This does not establish which submission created it.'],
  ['confirm-ui-uncertain','The reschedule could not be confirmed. It may already be recorded. Do not submit it again; check the exact recorded move.'],
  ['confirm-ui-stale','This exact review is no longer valid. No new reschedule was submitted from this review.'],
  ['confirm-ui-unavailable','The current linked child or conference review could not be verified. No new reschedule was submitted.'],
 ] as const;
 try{
  const visible:BrowserPhase[]=[];
  for(const [name,exact] of known){
   const item=form.getByText(exact,{exact:true});
   if(await item.count()===1&&await item.isVisible())visible.push(name);
  }
  return visible.length===1?visible[0]:'confirm-ui-none';
 }catch{return 'confirm-ui-none';}
}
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
 await expect(page.getByRole('button',{name:/^Confirm reschedule$/})).toHaveCount(0);
}
function href(path:string){const exact=new URL(path,base);if(exact.origin!==base)throw new Error('Unexpected navigation');return exact.pathname+exact.search;}
async function linkTo(page:Page,name:string|RegExp){const raw=await page.getByRole('link',{name}).getAttribute('href');if(!raw)throw new Error('Missing exact link');return href(raw);}
async function choose(page:Page,child:string){await admitted(page,home());await page.getByRole('link',{name:'View conferences for '+child,exact:true}).click();}
async function plan(page:Page,label:string,day:string,start:string,end:string){
 await admitted(page,staff()+'?'+new URLSearchParams({year,class:cls}));
 const form=page.getByRole('form',{name:'Plan your own exact class conference slot'});
 await form.getByLabel('Slot title').fill(label);
 await form.getByLabel('Your facilitator display name').fill('Synthetic assigned educator');
 await form.getByLabel('School-local date').fill(day);
 await form.getByLabel('Start time at school').fill(start);
 await form.getByLabel('End time at school').fill(end);
 await form.getByLabel('Start UTC offset').fill('+05:30');
 await form.getByRole('checkbox').check();
 await form.getByRole('button',{name:'Plan reviewed slot'}).click();
 await expect(form.getByRole('status')).toContainText('No invitation or notification');
}
test('genuine guardian browser atomically reschedules only the reviewed child and checks cancelled historical receipt',async({browser})=>{
 if(process.env.EDUVERSE_CONFERENCE_SIGNED_BROWSER!=='1')throw new Error('Independent disposable conference launcher required.');
 phase('context');
 const a=await browser.newContext({baseURL:base}),g=await browser.newContext({baseURL:base}),p=await browser.newContext({baseURL:base}),f=await browser.newContext({baseURL:base});
 try{
  const teacher=await a.newPage(),guardian=await g.newPage(),peer=await p.newPage(),foreign=await f.newPage();
  phase('login-teacher');
  await login(teacher,a,'synthetic-registrar',password('EDUVERSE_SMOKE_PASSWORD'),'Cedar');
  phase('login-guardian');
  await login(guardian,g,'synthetic-platform-operator',password('EDUVERSE_SMOKE_OPERATOR_PASSWORD'),'Cedar');
  phase('login-peer');
  await login(peer,p,'synthetic-new-member',password('EDUVERSE_SMOKE_INVITE_PASSWORD'),'Cedar');
  phase('login-foreign');
  await login(foreign,f,'synthetic-school-owner',password('EDUVERSE_SMOKE_OWNER_PASSWORD'),'Willow');
  phase('plan-source');
  const day=new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Kolkata',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date(Date.now()+2*86400000));
  expect(day).toMatch(/^\d{4}-\d{2}-\d{2}$/);
  await plan(teacher,source,day,'09:00','09:20');
  phase('plan-target');
  await plan(teacher,target,day,'10:00','10:20');
  phase('browse-teacher');
  await admitted(teacher,staff()+'?'+new URLSearchParams({year,class:cls}));
  await expect(teacher.getByRole('heading',{name:source,exact:true})).toBeVisible();
  await expect(teacher.getByRole('heading',{name:target,exact:true})).toBeVisible();
  await expect(teacher.getByText(siblingSlot,{exact:true})).toHaveCount(0);
  phase('browse-sibling');
  await choose(guardian,sibling);
  await expect(guardian.getByRole('region',{name:'My reservations'}).getByRole('heading',{name:siblingSlot})).toBeVisible();
  await expect(guardian.getByText(source,{exact:true})).toHaveCount(0);
  const siblingMove=await linkTo(guardian,/Review reschedule options for Synthetic sibling conference starting/);
  phase('browse-primary');
  await choose(guardian,primary);
  const available=guardian.getByRole('region',{name:'Available times'});
  await expect(available.getByRole('heading',{name:source})).toBeVisible();
  await expect(available.getByRole('heading',{name:target})).toBeVisible();
  await expect(guardian.getByText(siblingSlot,{exact:true})).toHaveCount(0);
  phase('reserve-original');
  await available.getByRole('link',{name:/Review reservation for Synthetic original conference starting/}).click();
  await guardian.getByLabel('I confirm this child and conference time.').check();
  await guardian.getByRole('button',{name:'Confirm reservation',exact:true}).click();
  await expect(guardian.getByRole('status')).toContainText('Conference reserved. No notification was sent.');
  await choose(guardian,primary);
  phase('review-replacement');
  await guardian.getByRole('link',{name:/Review reschedule options for Synthetic original conference starting/}).click();
  await expect(guardian.getByRole('heading',{name:'Choose a replacement time'})).toBeVisible();
  const replacement=guardian.getByRole('listitem').filter({hasText:target});
  await replacement.getByRole('link',{name:'Review replacement time'}).click();
  await expect(guardian.getByRole('heading',{name:'Review exact conference reschedule'})).toBeVisible();
  await expect(guardian.getByRole('region',{name:'Original reservation'})).toContainText(source);
  await expect(guardian.getByRole('region',{name:'Replacement time'})).toContainText(target);
  const reviewed=href(guardian.url());
  phase('deny-peer-foreign');
  await choose(peer,peerChild);
  await expect(peer.getByText(source,{exact:true})).toHaveCount(0);
  await denied(peer,reviewed);await denied(foreign,reviewed);
  phase('deny-sibling');
  const mixed=new URL(siblingMove,base),reviewUrl=new URL(reviewed,base);
  const choice=reviewUrl.searchParams.get('choice');
  if(!choice)throw new Error('Missing exact reviewed choice');
  mixed.searchParams.set('choice',choice);
  // Same genuine guardian but wrong exact linked sibling cannot reuse target.
  await denied(guardian,href(mixed.toString()));
  phase('confirm-reopen');
  await admitted(guardian,reviewed);
  phase('confirm-initial-disabled');
  const confirm=guardian.getByRole('button',{name:'Confirm reschedule',exact:true});
  await expect(confirm).toBeDisabled();
  phase('confirm-check');
  await guardian.getByRole('checkbox').check();
  phase('confirm-submit');
  await confirm.click();
  phase('confirm-result');
  try{
   await expect(guardian.getByText('The recorded conference reschedule has been verified.',{exact:true})).toBeVisible();
  }catch(error){
   try{phase(await confirmUiOutcome(guardian));}catch{/* Keep the previous closed diagnostic phase. */}
   throw error;
  }
  phase('historical-first');
  const check=await linkTo(guardian,'Check exact recorded move');
  await guardian.getByRole('link',{name:'Check exact recorded move',exact:true}).click();
  await expect(guardian.getByText('The exact recorded reschedule is verified.',{exact:true})).toBeVisible();
  await expect(guardian.getByText(/No cancellation of the replacement was recorded at this check/)).toBeVisible();
  await choose(guardian,primary);
  phase('cancel-destination');
  const own=guardian.getByRole('region',{name:'My reservations'});
  await expect(own.getByRole('heading',{name:target})).toBeVisible();
  await expect(own.getByRole('heading',{name:source})).toHaveCount(0);
  await own.getByRole('link',{name:/Review cancellation for Synthetic replacement conference starting/}).click();
  await guardian.getByLabel('I confirm cancellation of this exact reservation.').check();
  await guardian.getByRole('button',{name:'Confirm cancellation',exact:true}).click();
  await expect(guardian.getByRole('status')).toContainText('Conference reservation cancelled.');
  phase('historical-cancelled');
  await admitted(guardian,check);
  await expect(guardian.getByText('The exact recorded reschedule is verified.',{exact:true})).toBeVisible();
  await expect(guardian.getByText(/A cancellation of the replacement has since been recorded/)).toBeVisible();
  await expect(guardian.getByRole('button',{name:'Confirm reschedule'})).toHaveCount(0);
  await guardian.getByRole('link',{name:'Check this exact recorded move again'}).click();
  await expect(guardian.getByText(/A cancellation of the replacement has since been recorded/)).toBeVisible();
  phase('final-scope');
  await choose(guardian,primary);
  await expect(guardian.getByRole('region',{name:'My reservations'}).getByRole('listitem')).toHaveCount(0);
  await choose(guardian,sibling);
  await expect(guardian.getByRole('region',{name:'My reservations'}).getByRole('heading',{name:siblingSlot})).toBeVisible();
  await denied(peer,check);await denied(foreign,check);
 }finally{await Promise.all([a.close(),g.close(),p.close(),f.close()]);}
});
