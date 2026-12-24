import {expect,test,type BrowserContext,type Page} from '@playwright/test';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002',year='af730000-0000-4000-8000-000000000003',group='af730000-0000-4000-8000-000000000004',other='af730000-0000-4000-8000-000000000005',date='2025-07-10';
const primary='af730000-0000-4000-8000-000000000006',sibling='af730000-0000-4000-8000-000000000007',peerStudent='af730000-0000-4000-8000-000000000008';
const queue=(school=cedar,cls=group)=>'/workspace/'+school+'/attendance/corrections?'+new URLSearchParams({year,class:cls,date});
const family=(school=cedar,child=primary)=>'/workspace/'+school+'/my-attendance/children/'+child+'/'+date+'/'+year;
const phases=["context","login-requester","login-reviewer","login-family","login-peer","initial","first-request","first-reject","second-request","second-approve","saved-check","final-controls"] as const;
function phase(value:typeof phases[number]){
 const scratch=process.env.TMPDIR;
 if(!scratch||!/^\/tmp\/eduverse-attendance-correction-browser\.[A-Za-z0-9]+$/.test(scratch)||!phases.includes(value))throw new Error('Missing private attendance correction scratch');
 writeFileSync(join(scratch,'attendance-correction-browser.phase'),value+'\n',{encoding:'ascii',mode:0o600});
}
function password(name:string){
 const p=process.env[name];if(!p||!/^[a-f0-9]{40}$/.test(p))throw new Error('Missing disposable fixture password.');return p;
}
async function login(page:Page,context:BrowserContext,name:string,p:string,both=false){
 await page.goto('/workspace');
 await page.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
 await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
 expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
 await page.locator('#username').fill(name);await page.locator('#password').fill(p);await page.locator('#kc-login').click();
 await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
 const cookies=(await context.cookies(base)).filter(c=>c.name==='eduverse-session');
 expect(cookies.length===1&&cookies[0]?.httpOnly===true).toBe(true);
 await expect(page.getByRole('link',{name:/Cedar School/})).toHaveCount(1);
 await expect(page.getByRole('link',{name:/Willow School/})).toHaveCount(both?1:0);
}
async function admitted(page:Page,path:string){
 const response=await page.goto(path);expect(response?.status()).toBe(200);
 expect(response?.headers()['cache-control']).toContain('no-store');
}
async function denied(page:Page,path:string){
 const response=await page.goto(path);
 expect(response?.status()===404&&new URL(response.url()).origin===base).toBe(true);
 expect(response?.headers()['cache-control']).toContain('no-store');
 if(!response)throw new Error('Missing exact private denial');
 const raw=await response.text(),shown=await page.locator('body').innerText();
 const markers=['Synthetic primary learner','Synthetic sibling learner','Synthetic peer learner','Synthetic Willow learner','Synthetic correction first request','Synthetic correction second request','Synthetic independent rejection','Synthetic independent approval'];
 expect(markers.some(v=>raw.includes(v)||shown.includes(v))).toBe(false);
 await expect(page.getByRole('form',{name:'Request attendance correction'})).toHaveCount(0);
 await expect(page.getByRole('form',{name:/Decide correction for/})).toHaveCount(0);
}
async function mark(page:Page,path:string,child:string,state:string){
 await admitted(page,path);
 const region=page.getByRole('region',{name:'Current recorded mark'});
 await expect(region.getByText(child,{exact:true})).toBeVisible();
 await expect(region.getByText(state,{exact:true})).toBeVisible();
 await expect(region.getByText(date,{exact:true})).toBeVisible();
 await expect(page.getByText(/Synthetic correction (first|second) request|Synthetic independent (approval|rejection)/)).toHaveCount(0);
 await expect(page.getByRole('form',{name:/Decide correction for/})).toHaveCount(0);
}
async function requestCorrection(page:Page,reason:string){
 await admitted(page,queue());
 await page.getByRole('link',{name:'Request correction for Synthetic primary learner',exact:true}).click();
 await expect(page.getByText('Synthetic primary learner · Recorded as Absent · Revision 1',{exact:true})).toBeVisible();
 const form=page.getByRole('form',{name:'Request attendance correction'});
 await expect(form.getByLabel('Proposed attendance status')).toBeEnabled();
 await form.getByLabel('Proposed attendance status').selectOption('PRESENT');
 await form.getByLabel('Request reason').fill(reason);
 await form.getByRole('button',{name:'Submit correction request'}).click();
 await expect(page.getByText('A correction for this student on this date is already awaiting review.',{exact:false})).toBeVisible();
 const row=page.getByRole('listitem').filter({has:page.getByText(reason,{exact:true})});
 await expect(row.getByText('Awaiting review',{exact:true})).toBeVisible();
 await expect(row.getByRole('form',{name:'Decide correction for Synthetic primary learner'})).toHaveCount(0);
 await expect(row.getByText('Another authorized staff member must review this request.',{exact:true})).toBeVisible();
 const link=row.getByRole('link',{name:'Check saved correction for Synthetic primary learner',exact:true});
 const href=await link.getAttribute('href');
 if(!href)throw new Error('Missing exact saved correction link');
 const url=new URL(href,base);expect(url.origin).toBe(base);expect(url.pathname).toMatch(new RegExp('^/workspace/'+cedar+'/attendance/corrections/[a-f0-9-]{36}$'));
 expect(Object.fromEntries(url.searchParams)).toEqual({year,class:group,date});
 return url.pathname+url.search;
}
async function decide(page:Page,reason:string,decision:'APPROVE'|'REJECT',decisionReason:string){
 await admitted(page,queue());
 await expect(page.getByRole('heading',{name:'Request a correction',exact:true})).toHaveCount(0);
 const row=page.getByRole('listitem').filter({has:page.getByText(reason,{exact:true})});
 const form=row.getByRole('form',{name:'Decide correction for Synthetic primary learner'});
 await expect(form.getByRole('combobox',{name:'Decision',exact:true})).toBeEnabled();
 await form.getByRole('combobox',{name:'Decision',exact:true}).selectOption(decision);
 await form.getByLabel('Decision reason').fill(decisionReason);
 await form.getByRole('checkbox').check();
 await form.getByRole('button',{name:'Save decision'}).click();
 await expect(row.getByRole('status').filter({hasText:decision==='APPROVE'?'applied to the official attendance mark.':'Correction rejected.'})).toBeVisible();
}
test('genuine staff browser independently rejects and approves synthetic attendance corrections with linked family isolation',async({browser})=>{
 if(process.env.EDUVERSE_ATTENDANCE_CORRECTION_SIGNED_BROWSER!=='1')throw new Error('Independent disposable attendance correction launcher required.');
 phase('context');
 const a=await browser.newContext({baseURL:base}),b=await browser.newContext({baseURL:base}),f=await browser.newContext({baseURL:base}),p=await browser.newContext({baseURL:base});
 try{
 const requester=await a.newPage(),reviewer=await b.newPage(),guardian=await f.newPage(),peer=await p.newPage();
 phase('login-requester');await login(requester,a,'synthetic-registrar',password('EDUVERSE_SMOKE_PASSWORD'));
 phase('login-reviewer');await login(reviewer,b,'synthetic-platform-operator',password('EDUVERSE_SMOKE_OPERATOR_PASSWORD'));
 phase('login-family');await login(guardian,f,'synthetic-new-member',password('EDUVERSE_SMOKE_INVITE_PASSWORD'));
 phase('login-peer');await login(peer,p,'synthetic-school-owner',password('EDUVERSE_SMOKE_OWNER_PASSWORD'),true);
 phase('initial');
 await admitted(requester,queue());
 await expect(requester.getByText('This school requires independent approval for changes to existing attendance marks.',{exact:true})).toBeVisible();
 await expect(requester.getByText('No correction requests are available on this page.',{exact:true})).toBeVisible();
 await denied(requester,queue(cedar,other));await denied(reviewer,queue(cedar,other));await denied(requester,queue(willow));
 await denied(guardian,queue());await denied(peer,queue());await denied(peer,family());
 await mark(guardian,family(),'Synthetic primary learner','Absent');
 await mark(guardian,family(cedar,sibling),'Synthetic sibling learner','Late');
 await mark(peer,family(cedar,peerStudent),'Synthetic peer learner','Excused');
 await mark(peer,family(willow,primary),'Synthetic Willow learner','Present');
 phase('first-request');
 const rejected=await requestCorrection(requester,'Synthetic correction first request');
 await mark(guardian,family(),'Synthetic primary learner','Absent');
 await denied(guardian,rejected);await denied(peer,rejected);
 phase('first-reject');
 await decide(reviewer,'Synthetic correction first request','REJECT','Synthetic independent rejection');
 await admitted(requester,rejected);
 await expect(requester.getByText('Rejected',{exact:true})).toBeVisible();
 await expect(requester.getByText('This correction did not change the official attendance mark.',{exact:true})).toBeVisible();
 await mark(guardian,family(),'Synthetic primary learner','Absent');
 phase('second-request');
 const approved=await requestCorrection(requester,'Synthetic correction second request');
 expect(approved!==rejected).toBe(true);await mark(guardian,family(),'Synthetic primary learner','Absent');
 phase('second-approve');
 await decide(reviewer,'Synthetic correction second request','APPROVE','Synthetic independent approval');
 phase('saved-check');
 await admitted(reviewer,approved);
 await expect(reviewer.getByText('Approved',{exact:true})).toBeVisible();
 await expect(reviewer.getByText('The correction is approved. We couldn’t verify the current official mark.',{exact:true})).toBeVisible();
 await admitted(requester,approved);
 await expect(requester.getByText('The current official mark matches this approval: Present.',{exact:true})).toBeVisible();
 await admitted(requester,rejected);
 await expect(requester.getByText('Rejected',{exact:true})).toBeVisible();
 phase('final-controls');
 await mark(guardian,family(),'Synthetic primary learner','Present');
 await mark(guardian,family(cedar,sibling),'Synthetic sibling learner','Late');
 await mark(peer,family(cedar,peerStudent),'Synthetic peer learner','Excused');
 await mark(peer,family(willow,primary),'Synthetic Willow learner','Present');
 await denied(peer,family());await denied(guardian,family(cedar,peerStudent));await denied(guardian,family(willow,primary));
 await denied(guardian,approved);await denied(peer,approved);await denied(reviewer,queue(cedar,other));
 }finally{await Promise.all([a.close(),b.close(),f.close(),p.close()]);}
});
