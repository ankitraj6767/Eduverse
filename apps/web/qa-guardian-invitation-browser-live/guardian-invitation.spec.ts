import {expect,test,type BrowserContext,type Page,type Request} from '@playwright/test';

const base='http://localhost:3000',issuer='http://localhost:8081';
const childId='af250000-0000-4000-8000-000000000001';
const peerId='af250000-0000-4000-8000-000000000002';
const profiles=[
  {id:'ab100000-0000-4000-8000-000000000001',name:'Cedar School',slug:'cedar-school',brand:'#164E63',
    child:'Synthetic Cedar invited learner',peer:'Synthetic Cedar unrelated learner'},
  {id:'ab100000-0000-4000-8000-000000000002',name:'Willow School',slug:'willow-school',brand:'#4C1D95',
    child:'Synthetic Willow invited learner',peer:'Synthetic Willow unrelated learner'}
] as const;
type Profile=typeof profiles[number];
const names=profiles.flatMap(p=>[p.child,p.peer]);
const email='cedar-guardian@example.test';
const title='one genuine guardian establishes two child links by verified invitations and cannot reopen a revoked link';
const root=(p:Profile)=>'/workspace/'+p.id;
const manage=(p:Profile,id=childId)=>root(p)+'/students/'+id+'/guardians';
function password(name:string){
  const value=process.env[name];
  if(!value||!/^[a-f0-9]{40}$/.test(value))throw Error('Missing exact disposable password.');
  return value;
}
async function signIn(page:Page,context:BrowserContext,username:string,secret:string){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
  await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
  expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
  await page.locator('#username').fill(username);
  await page.locator('#password').fill(secret);
  await page.locator('#kc-login').click();
  await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
  const session=(await context.cookies(base)).filter(cookie=>cookie.name==='eduverse-session');
  expect(session.length===1&&session[0]?.httpOnly===true).toBe(true);
}
function noOtherRecords(body:string,allowed?:string){
  expect(names.filter(name=>name!==allowed).some(name=>body.includes(name))).toBe(false);
}
async function privatePage(page:Page,path:string,status:number,allowed?:string){
  const response=await page.goto(path);
  expect(response?.status()===status&&response.url()===base+path).toBe(true);
  expect(response?.headers()['cache-control']).toContain('no-store');
  if(!response)throw Error('Exact private document missing.');
  noOtherRecords(await response.text(),allowed);noOtherRecords(await page.locator('body').innerText(),allowed);
}
async function chooser(page:Page,allowed:readonly Profile[]){
  await privatePage(page,'/workspace',200);
  await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
  if(!allowed.length)await expect(page.getByRole('heading',{name:'No schools are linked yet',exact:true})).toBeVisible();
  for(const p of profiles){
    const link=page.getByRole('link',{name:new RegExp(p.name)});
    await expect(link).toHaveCount(allowed.includes(p)?1:0);
    if(allowed.includes(p))await expect(link).toHaveAttribute('href',root(p));
  }
}
async function children(page:Page,p:Profile,linked:boolean,allowed:readonly Profile[]){
  await chooser(page,allowed);
  await page.getByRole('link',{name:new RegExp(p.name)}).click();
  await expect(page).toHaveURL(base+root(p));
  await expect(page.getByRole('heading',{name:'School workspace',exact:true})).toBeVisible();
  await expect(page.getByRole('main').locator('[data-workspace-accent] circle')).toHaveAttribute('fill',p.brand);
  await privatePage(page,root(p)+'/my-children',200,linked?p.child:undefined);
  const list=page.getByRole('region',{name:'Linked students',exact:true});
  await expect(list.getByRole('listitem')).toHaveCount(linked?1:0);
  if(linked)await expect(list.getByText(p.child,{exact:true})).toBeVisible();
  else await expect(list.getByText('No students are linked to your account in this school.',{exact:true})).toBeVisible();
  await privatePage(page,manage(p,peerId),404);
}
async function issue(page:Page,p:Profile):Promise<string>{
  await privatePage(page,manage(p),200,p.child);
  await expect(page.getByRole('heading',{name:'Guardian access',exact:true})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Create guardian invitation',exact:true})).toBeVisible();
  const form=page.getByRole('form',{name:'Issue guardian invitation',exact:true});
  const recipient=form.getByLabel('Verified account email',{exact:true});
  await expect(recipient).toBeEnabled();await recipient.fill(email);
  let posts=0;const observe=(request:Request)=>{if(request.method()==='POST'&&request.url()===base+manage(p))posts++;};
  page.on('request',observe);
  try{
    await form.getByRole('button',{name:'Create invitation',exact:true}).click();
    await expect(page.getByRole('status').filter({hasText:'Invitation created. Share the one-time code privately with the intended person.'})).toBeVisible();
    const control=page.getByLabel('Private invitation code',{exact:true});
    const code=await control.inputValue();
    if(!/^[A-Za-z0-9_-]{43}$/.test(code))throw Error('Invalid private fixture code.');
    expect(!page.url().includes(code)).toBe(true);
    await page.getByRole('button',{name:'Hide code',exact:true}).click();
    await expect(control).toHaveCount(0);
    await privatePage(page,manage(p),200,p.child);
    await expect(control).toHaveCount(0);
    expect(posts).toBe(1);
    return code;
  }finally{page.off('request',observe);}
}
async function join(page:Page,p:Profile,code:string,expected:'success'|'not-found'|'forbidden'){
  await privatePage(page,'/join-school',200);
  const form=page.getByRole('form',{name:'Use a school invitation',exact:true});
  await form.getByLabel('School ID',{exact:true}).fill(p.id);
  await form.getByLabel('Invitation code',{exact:true}).fill(code);
  let posts=0;const observe=(request:Request)=>{if(request.method()==='POST'&&request.url()===base+'/join-school')posts++;};
  page.on('request',observe);
  try{
    await form.getByRole('button',{name:'Join school',exact:true}).click();
    if(expected==='success'){
      await expect(page).toHaveURL(base+'/workspace?joined='+p.id);
      await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
      await expect(page.getByRole('link',{name:new RegExp(p.name)})).toHaveAttribute('href',root(p));
    }else{
      await expect(page.getByRole('alert').filter({hasText:expected==='not-found'?
        'This invitation can’t be used. Verify the school and account or ask for a new invitation.':
        'Use the verified email your school invited, or contact your school administrator.'})).toBeVisible();
      await expect(page).toHaveURL(base+'/join-school');
    }
    expect(posts).toBe(1);
    expect(!page.url().includes(code)&&!(await page.locator('body').innerText()).includes(code)).toBe(true);
  }finally{page.off('request',observe);}
}
async function revoke(page:Page,p:Profile){
  await privatePage(page,manage(p),200,p.child);
  const list=page.getByRole('region',{name:'Linked guardian accounts',exact:true});
  const row=list.getByRole('listitem');await expect(row).toHaveCount(1);
  await row.getByText('Revoke access',{exact:true}).click();
  const form=row.getByRole('form',{name:/^Revoke guardian /});
  await form.getByRole('checkbox',{name:'Confirm removing this guardian’s access',exact:true}).check();
  let posts=0;const observe=(request:Request)=>{if(request.method()==='POST'&&request.url()===base+manage(p))posts++;};
  page.on('request',observe);
  try{
    await form.getByRole('button',{name:'Confirm revoke',exact:true}).click();
    await expect(list.getByText('No active guardian accounts are listed on this page.',{exact:true})).toBeVisible();
    await privatePage(page,manage(p),200,p.child);await expect(row).toHaveCount(0);
    expect(posts).toBe(1);
  }finally{page.off('request',observe);}
}
async function publicHome(page:Page,p:Profile){
  const response=await page.goto('/schools/'+p.slug);
  expect(response?.status()===200&&response.url()===base+'/schools/'+p.slug).toBe(true);
  await expect(page.getByRole('heading',{level:1})).toHaveText(p.name);
  if(!response)throw Error('Missing public document.');
  noOtherRecords(await response.text());noOtherRecords(await page.locator('body').innerText());
}
test(title,async({browser})=>{
  if(process.env.EDUVERSE_GUARDIAN_INVITATION_SIGNED_BROWSER!=='1')throw Error('Independent signed launcher required.');
  const passwords=['EDUVERSE_SMOKE_PASSWORD','EDUVERSE_SMOKE_OPERATOR_PASSWORD','EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD',
    'EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD'].map(password);
  expect(new Set(passwords).size===4).toBe(true);
  const contexts=await Promise.all(Array.from({length:5},()=>browser.newContext({baseURL:base})));
  const [staffC,staffW,family,wrong,anon]=contexts;
  try{
    const pages=await Promise.all(contexts.map(context=>context.newPage()));
    const c=pages[0]!,w=pages[1]!,g=pages[2]!,p=pages[3]!,visitor=pages[4]!;
    const [cedar,willow]=profiles;
    await publicHome(visitor,cedar);await publicHome(visitor,willow);
    await signIn(c,staffC!,'synthetic-registrar',passwords[0]!);
    await signIn(w,staffW!,'synthetic-platform-operator',passwords[1]!);
    await signIn(g,family!,'synthetic-cedar-guardian',passwords[2]!);
    await signIn(p,wrong!,'synthetic-willow-guardian',passwords[3]!);
    await chooser(c,[cedar]);await chooser(w,[willow]);await chooser(g,[]);await chooser(p,[]);
    await privatePage(c,manage(willow),404);await privatePage(w,manage(cedar),404);
    await privatePage(g,root(cedar)+'/my-children',404);await privatePage(g,root(willow)+'/my-children',404);
    const cedarCode=await issue(c,cedar);
    const willowCode=await issue(w,willow);
    expect(cedarCode!==willowCode).toBe(true);
    await join(p,cedar,cedarCode,'not-found');await chooser(p,[]);
    await join(g,willow,cedarCode,'not-found');await chooser(g,[]);
    await join(g,cedar,cedarCode,'success');
    await children(g,cedar,true,[cedar]);
    await privatePage(g,root(willow)+'/my-children',404);
    await join(g,cedar,cedarCode,'not-found');await chooser(g,[cedar]);
    await join(g,willow,willowCode,'success');
    await children(g,cedar,true,profiles);await children(g,willow,true,profiles);
    await privatePage(g,manage(cedar),404);await privatePage(g,manage(willow),404);
    await privatePage(p,root(cedar)+'/my-children',404);await privatePage(p,root(willow)+'/my-children',404);
    await revoke(c,cedar);await children(g,cedar,false,profiles);await children(g,willow,true,profiles);
    const newCode=await issue(c,cedar);
    expect(newCode!==cedarCode&&newCode!==willowCode).toBe(true);
    await join(g,cedar,newCode,'forbidden');
    await children(g,cedar,false,profiles);await children(g,willow,true,profiles);
    await chooser(p,[]);
    await publicHome(visitor,cedar);await publicHome(visitor,willow);
    expect((await anon!.cookies(base)).some(cookie=>cookie.name==='eduverse-session')).toBe(false);
  }finally{await Promise.all(contexts.map(context=>context.close()));}
});
