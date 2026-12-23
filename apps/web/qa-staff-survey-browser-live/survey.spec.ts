import {expect,test,type BrowserContext,type Page,type Request} from '@playwright/test';
const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';
const surveyTitle='Synthetic Staff Work Survey',q1='Which training time is preferable?',q2='Which workshop format is preferable?';
const choices=['Early','Late','Written','Live','Recorded'];
const admin=(school=cedar)=>'/workspace/'+school+'/staff-surveys';
const own=(school=cedar)=>'/workspace/'+school+'/my-staff-surveys';
const results=(school:string,id:string)=>admin(school)+'/results/'+id;
const title='genuine staff survey browser separates author respondent and closed sparse results';
function password(name:string){
 const p=process.env[name];if(!p||!/^[a-f0-9]{40}$/.test(p))throw new Error('Missing disposable fixture password.');return p;
}
async function login(page:Page,context:BrowserContext,name:string,p:string){
 await page.goto('/workspace');
 await page.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
 await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
 expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
 await page.locator('#username').fill(name);await page.locator('#password').fill(p);await page.locator('#kc-login').click();
 await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
 const cookies=(await context.cookies(base)).filter(c=>c.name==='eduverse-session');
 expect(cookies.length===1&&cookies[0]?.httpOnly===true).toBe(true);
 await expect(page.getByRole('link',{name:/Cedar School/})).toHaveCount(1);
 await expect(page.getByRole('link',{name:/Willow School/})).toHaveCount(1);
}
function lacks(text:string,items:readonly string[]){expect(items.some(v=>text.includes(v))).toBe(false);}
async function denied(page:Page,path:string,items:readonly string[]){
 const result=await page.goto(path);
 expect(result?.status()===404&&new URL(result.url()).origin===base).toBe(true);
 expect(result?.headers()['cache-control']).toContain('no-store');
 if(!result)throw new Error('Missing private denial');
 lacks(await result.text(),items);lacks(await page.locator('body').innerText(),items);
 await expect(page.getByRole('button',{name:'Submit confidential response'})).toHaveCount(0);
}
async function openBallot(page:Page){
 const response=await page.goto(own());expect(response?.status()).toBe(200);expect(response?.headers()['cache-control']).toContain('no-store');
 await expect(page.getByRole('region',{name:'Confidential, not anonymous'})).toBeVisible();
 await page.getByRole('link',{name:'View open surveys',exact:true}).click();
 const list=page.getByRole('region',{name:'Open staff surveys',exact:true});
 await expect(list.getByRole('listitem')).toHaveCount(1);
 const chosen=list.getByRole('link',{name:surveyTitle,exact:true});
 await chosen.click();await expect(page.getByRole('region',{name:surveyTitle,exact:true})).toBeVisible();
 const held=new URL(page.url());expect(held.origin===base&&held.pathname===own()&&held.searchParams.has('selection')).toBe(true);
 return held.pathname+held.search;
}
test(title,async({browser})=>{
 if(process.env.EDUVERSE_STAFF_SURVEY_SIGNED_BROWSER!=='1')throw new Error('Independent disposable survey launcher required.');
 const a=await browser.newContext({baseURL:base}),r=await browser.newContext({baseURL:base}),b=await browser.newContext({baseURL:base}),p=await browser.newContext({baseURL:base});
 try{
  const author=await a.newPage(),reader=await r.newPage(),respondent=await b.newPage(),peer=await p.newPage();
  await login(author,a,'synthetic-registrar',password('EDUVERSE_SMOKE_PASSWORD'));
  await login(reader,r,'synthetic-platform-operator',password('EDUVERSE_SMOKE_OPERATOR_PASSWORD'));
  await login(respondent,b,'synthetic-new-member',password('EDUVERSE_SMOKE_INVITE_PASSWORD'));
  await login(peer,p,'synthetic-school-owner',password('EDUVERSE_SMOKE_OWNER_PASSWORD'));
  await author.goto(admin()+'/new');
  await author.getByLabel('Survey title').fill(surveyTitle);
  await author.getByLabel('Question 1 prompt').fill(q1);
  await author.getByLabel('Question 1 choice 1').fill(choices[0]);await author.getByLabel('Question 1 choice 2').fill(choices[1]);
  await author.getByRole('button',{name:'Add question',exact:true}).click();
  await author.getByLabel('Question 2 prompt').fill(q2);
  await author.getByLabel('Question 2 choice 1').fill(choices[2]);await author.getByLabel('Question 2 choice 2').fill(choices[3]);
  await author.getByRole('button',{name:'Add choice to question 2',exact:true}).click();
  await author.getByLabel('Question 2 choice 3').fill(choices[4]);
  await author.getByRole('button',{name:'Review draft',exact:true}).click();
  const draft=author.getByRole('form',{name:'Save reviewed survey draft',exact:true});
  await expect(draft.getByRole('button',{name:'Save reviewed draft'})).toBeDisabled();
  await draft.getByRole('checkbox').check();await draft.getByRole('button',{name:'Save reviewed draft'}).click();
  await expect(draft.getByRole('status')).toContainText('Draft saved');
  await draft.getByRole('link',{name:'Open saved draft'}).click();
  const exact=new URL(author.url()),id=exact.pathname.slice(admin().length+1);
  expect(exact.origin===base&&exact.pathname===admin()+'/'+id&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(id)).toBe(true);
  await denied(reader,results(cedar,id),[surveyTitle,q1,q2]);
  await denied(reader,admin()+'/'+id,[surveyTitle,q1,q2]);
  await denied(respondent,admin()+'/'+id,[surveyTitle,q1,q2]);
  const publish=author.getByRole('form',{name:'Review survey publication',exact:true});
  await publish.getByRole('checkbox').check();await publish.getByRole('button',{name:'Publish reviewed survey'}).click();
  await expect(publish.getByRole('status')).toContainText('Survey published in the staff portal');
  await publish.getByRole('link',{name:'Reload this survey'}).click();
  await denied(reader,results(cedar,id),[surveyTitle,q1,q2]);

  const held=await openBallot(respondent);
  expect(held.includes(id)).toBe(false);
  await denied(peer,held,[surveyTitle,q1,q2]);
  const peerHeld=await openBallot(peer);
  const ballot=respondent.getByRole('region',{name:surveyTitle,exact:true});
  await expect(ballot.getByRole('radio')).toHaveCount(5);
  await ballot.getByRole('radio',{name:choices[0],exact:true}).check();
  await ballot.getByRole('radio',{name:choices[4],exact:true}).check();
  await ballot.getByRole('button',{name:'Review responses',exact:true}).click();
  const confirmation=ballot.getByRole('region',{name:'Review confidential choices',exact:true});
  await expect(confirmation.getByText(choices[0],{exact:true})).toBeVisible();
  await expect(confirmation.getByText(choices[4],{exact:true})).toBeVisible();
  const submit=confirmation.getByRole('button',{name:'Submit confidential response',exact:true});
  await expect(submit).toBeDisabled();await confirmation.getByRole('checkbox').check();
  let sends=0;
  const observe=(q:Request)=>{const u=new URL(q.url());if(q.method()==='POST'&&u.origin===base&&u.pathname===own())sends++;};
  respondent.on('request',observe);
  try{
   await submit.click();await expect(ballot.getByRole('status')).toContainText('Response submitted.');
   await expect(ballot.getByRole('radio')).toHaveCount(0);
   await expect(ballot.getByRole('button',{name:'Submit confidential response'})).toHaveCount(0);
   await ballot.getByRole('link',{name:'View submission status'}).click();
   await expect(ballot.getByRole('status')).toContainText('Your selections are not displayed.');
   lacks(await ballot.innerText(),choices);
   expect(sends).toBe(1);
  }finally{respondent.off('request',observe);}
  await peer.reload();await expect(peer.getByRole('region',{name:surveyTitle,exact:true}).getByRole('radio')).toHaveCount(5);
  await denied(reader,results(cedar,id),[surveyTitle,q1,q2]);

  const close=author.getByRole('form',{name:'Review permanent survey closure',exact:true});
  await close.getByRole('checkbox').check();await close.getByRole('button',{name:'Close reviewed survey permanently'}).click();
  await expect(close.getByRole('status')).toContainText('Survey closed permanently');
  await close.getByRole('link',{name:'Reload this survey'}).click();
  await expect(close).toHaveCount(0);
  await denied(author,results(cedar,id),[surveyTitle,q1,q2]);
  await denied(respondent,results(cedar,id),[surveyTitle,q1,q2]);
  await denied(reader,results(willow,id),[surveyTitle,q1,q2]);
  const result=await reader.goto(results(cedar,id));
  expect(result?.status()).toBe(200);expect(result?.headers()['cache-control']).toContain('no-store');
  const region=reader.getByRole('region',{name:surveyTitle,exact:true});
  await expect(region.getByText('Confidential, not anonymous.',{exact:false})).toBeVisible();
  for(const [i,question] of [[1,q1],[2,q2]] as const){
   const cell=region.getByRole('region',{name:i+'. '+question,exact:true});
   await expect(cell.getByText('Counts hidden under the survey privacy rules.',{exact:true})).toBeVisible();
   await expect(cell.locator('dt,dd')).toHaveCount(0);
   lacks(await cell.innerText(),choices);
  }
  await expect(region.locator('dt,dd')).toHaveCount(0);
  const text=await region.innerText();
  lacks(text,['synthetic-registrar','synthetic-platform-operator','synthetic-new-member','synthetic-school-owner']);
  // Only sparse counts are proven; no individual selection or total is present.
  await peer.goto(peerHeld);
  const peerBallot=peer.getByRole('region',{name:surveyTitle,exact:true});
  await expect(peerBallot.getByText('This survey is closed. No response is recorded for this account.',{exact:true})).toBeVisible();
  await expect(peerBallot.getByRole('radio')).toHaveCount(0);
  await respondent.goto(held);
  await expect(ballot.getByRole('status')).toContainText('Your selections are not displayed.');
  await expect(ballot.getByText('This survey is closed.',{exact:true})).toBeVisible();
  lacks(await ballot.innerText(),choices);
 }finally{await Promise.all([a.close(),r.close(),b.close(),p.close()]);}
});
