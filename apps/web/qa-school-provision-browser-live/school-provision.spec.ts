import {expect,test,type BrowserContext,type Page,type Request} from '@playwright/test';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';

const base='http://localhost:3000',api='http://127.0.0.1:8080',issuer='http://localhost:8081';
const operatorPath='/platform/schools';
const peerId='ab550000-0000-4000-8000-000000000001';
const configs=[
  {slug:'qa-private-kolkata',name:'Synthetic Kolkata Academy',color:'#0A224F',zone:'Asia/Kolkata',locale:'en-IN',email:'new-member@example.test'},
  {slug:'qa-private-london',name:'Synthetic London Academy',color:'#5B217A',zone:'Europe/London',locale:'en-GB',email:'school-owner@example.test'}
] as const;
const phases=["context","login-operator","login-owner-a","login-owner-b","login-peer","create-a","create-b","unclaimed-denials","wrong-owner","wrong-owner-open","wrong-owner-form-ready","wrong-owner-submit","wrong-owner-denied","wrong-owner-return","wrong-owner-membership","claim-a","claim-b","owner-review","isolated-final","public-final","final"] as const;
function phase(value:typeof phases[number]){
  const scratch=process.env.TMPDIR;
  if(!scratch||!/^\/tmp\/eduverse-school-provision-browser\.[A-Za-z0-9]+$/.test(scratch)||!phases.includes(value))
    throw Error('Missing private provisioning scratch.');
  writeFileSync(join(scratch,'school-provision-browser.phase'),value+'\n',{encoding:'ascii',mode:0o600});
}
function password(name:string){const p=process.env[name];if(!p||!/^[a-f0-9]{40}$/.test(p))throw Error('Missing disposable password.');return p;}
type Config=typeof configs[number];
type Receipt={id:string;path:string;code:string;config:Config};
const own=(r:Receipt)=>'/workspace/'+r.id;
async function login(page:Page,context:BrowserContext,name:string,secret:string,related:boolean){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
  await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
  expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
  await page.locator('#username').fill(name);await page.locator('#password').fill(secret);await page.locator('#kc-login').click();
  await expect(page.getByRole('heading',{name:related?'Choose a school':'No schools are linked yet',exact:true})).toBeVisible();
  const cookies=(await context.cookies(base)).filter(c=>c.name==='eduverse-session');
  expect(cookies.length===1&&cookies[0]?.httpOnly===true).toBe(true);
}
async function deny(page:Page,path:string,excluded:readonly string[]){
  const r=await page.goto(path);expect(r?.status()===404&&r.url()===base+path).toBe(true);
  expect(r?.headers()['cache-control']).toContain('no-store');
  if(!r)throw Error('Denied document missing.');
  const raw=await r.text(),screen=await page.locator('body').innerText();
  expect(excluded.some(x=>raw.includes(x)||screen.includes(x))).toBe(false);
}
async function create(page:Page,config:Config):Promise<Receipt>{
  const r=await page.goto(operatorPath);expect(r?.status()===200).toBe(true);
  expect(r?.headers()['cache-control']).toContain('no-store');
  const form=page.getByRole('form',{name:'Create private school',exact:true});
  await expect(form.getByLabel('School name')).toBeEnabled();
  await form.getByLabel('School name').fill(config.name);
  await form.getByLabel('School code',{exact:true}).fill(config.slug);
  await form.getByLabel('Brand color',{exact:true}).fill(config.color);
  await form.getByLabel('Time zone').fill(config.zone);
  await form.getByLabel('Language tag').fill(config.locale);
  await form.getByLabel('Owner’s verified email').fill(config.email);
  const checkbox=form.getByLabel('I confirm the school details and intended owner.');
  await expect(checkbox).not.toBeChecked();
  let posts=0;const observe=(request:Request)=>{const u=new URL(request.url());if(request.method()==='POST'&&u.origin===base&&u.pathname===operatorPath)posts++;};
  page.on('request',observe);
  try{
    await checkbox.check();await form.getByRole('button',{name:'Create private school and owner code'}).click();
    await expect(page.getByRole('heading',{name:'Private school created',exact:true})).toBeFocused();
    await expect(page.getByRole('status').filter({hasText:'is unpublished. You have not been added to this school.'})).toContainText(config.name);
    expect(posts).toBe(1);
  }finally{page.off('request',observe);}
  const path=await page.getByRole('link',{name:'Join link for this exact school'}).getAttribute('href');
  if(!path||!/^\/join-school\?school=[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/.test(path))throw Error('Expected exact private join link.');
  const id=new URL(path,base).searchParams.get('school')!;
  const field=page.getByLabel('Private owner invitation code');
  await expect(field).toHaveCount(0);
  await page.getByRole('button',{name:'Reveal owner code once'}).click();
  await expect(field).toBeFocused();
  const code=await field.inputValue();
  expect(/^[A-Za-z0-9_-]{43}$/.test(code)&&!page.url().includes(code)&&!path.includes(code)).toBe(true);
  await page.getByRole('button',{name:'Hide code permanently'}).click();
  await expect(field).toHaveCount(0);
  await expect(page.getByRole('button',{name:'Reveal owner code once'})).toHaveCount(0);
  expect((await page.content()).includes(code)).toBe(false);
  await page.reload();
  await expect(field).toHaveCount(0);
  expect((await page.content()).includes(code)).toBe(false);
  return {id,path,code,config};
}
async function claim(page:Page,r:Receipt,accepted:boolean){
  if(!accepted)phase('wrong-owner-open');
  const response=await page.goto(r.path);
  expect(response?.status()===200).toBe(true);
  const form=page.getByRole('form',{name:'Use a school invitation'});
  await expect(form.getByLabel('School ID')).toHaveValue(r.id);
  if(!accepted)phase('wrong-owner-form-ready');
  await form.getByLabel('Invitation code').fill(r.code);
  const click=form.getByRole('button',{name:'Join school'});
  let posts=0;const observe=(req:Request)=>{const u=new URL(req.url());if(req.method()==='POST'&&u.origin===base&&u.pathname==='/join-school')posts++;};
  page.on('request',observe);
  try{
    if(!accepted)phase('wrong-owner-submit');
    await click.click();
    if(accepted){
      await expect(page.getByRole('link',{name:new RegExp(r.config.name)})).toBeVisible();
      expect(new URL(page.url()).pathname==='/workspace').toBe(true);
      expect(!page.url().includes(r.code)).toBe(true);
      await expect(page.getByLabel('Invitation code')).toHaveCount(0);
    }else{
      const alert=form.getByRole('alert');
      await expect(alert).toHaveCount(1);
      await expect(alert).toHaveText('This invitation can’t be used. Verify the school and account or ask for a new invitation.');
      phase('wrong-owner-denied');
      expect(!page.url().includes(r.code)).toBe(true);
      expect(posts).toBe(1);
      phase('wrong-owner-return');
      await page.goto('/workspace');
    }
    expect(posts).toBe(1);
  }finally{page.off('request',observe);}
}
async function review(page:Page,r:Receipt,other:Receipt){
  const response=await page.goto(own(r)+'/setup-review');expect(response?.status()===200).toBe(true);
  expect(response?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:'Review school setup',exact:true})).toBeVisible();
  const brand=page.getByRole('region',{name:'Website and branding',exact:true});
  await expect(brand).toContainText('Public school page setting: Disabled.');
  await expect(brand).toContainText('Saved timezone: '+r.config.zone+'.');
  await expect(brand).toContainText('Saved locale: '+r.config.locale+'.');
  await expect(brand).toContainText('Saved brand colour: '+r.config.color+'.');
  const text=await page.locator('body').innerText();
  expect(text.includes(r.config.name)&&!text.includes(other.config.name)&&!text.includes(other.config.color)).toBe(true);
  expect(!(await page.content()).includes(r.code)&&!(await page.content()).includes(other.code)).toBe(true);
}
async function publicDenied(page:Page,r:Receipt){
  const path='/schools/'+r.config.slug;
  const result=await page.goto(path);expect(result?.status()===404&&result.url()===base+path).toBe(true);
  if(!result)throw Error('Missing public denial.');
  const raw=await result.text();expect(!raw.includes(r.config.name)&&!raw.includes(r.config.color)&&!raw.includes(r.code)).toBe(true);
  const direct=await page.request.get(api+'/api/v1/public/schools/'+r.config.slug);
  expect(direct.status()).toBe(404);
  const body=await direct.text();expect(!body.includes(r.config.name)&&!body.includes(r.config.color)&&!body.includes(r.code)).toBe(true);
}
test("genuine operator provisions two private schools and distinct verified owners claim only their school",async({browser})=>{
  if(process.env.EDUVERSE_SCHOOL_PROVISION_SIGNED_BROWSER!=='1')throw Error('Independent disposable launcher required.');
  phase('context');
  const contexts=await Promise.all(Array.from({length:5},()=>browser.newContext({baseURL:base})));
  const [oc,ac,bc,pc,vc]=contexts;
  try{
    const [operator,a,b,peer,visitor]=await Promise.all(contexts.map(c=>c.newPage()));
    phase('login-operator');await login(operator,oc,'synthetic-platform-operator',password('EDUVERSE_SMOKE_OPERATOR_PASSWORD'),false);
    phase('login-owner-a');await login(a,ac,'synthetic-new-member',password('EDUVERSE_SMOKE_INVITE_PASSWORD'),false);
    phase('login-owner-b');await login(b,bc,'synthetic-school-owner',password('EDUVERSE_SMOKE_OWNER_PASSWORD'),false);
    phase('login-peer');await login(peer,pc,'synthetic-registrar',password('EDUVERSE_SMOKE_PASSWORD'),true);
    await expect(peer.getByRole('link',{name:/Cedar School/})).toHaveCount(1);
    await deny(peer,operatorPath,configs.map(c=>c.email));
    phase('create-a');const ra=await create(operator,configs[0]);
    phase('create-b');const rb=await create(operator,configs[1]);
    expect(ra.id!==rb.id&&ra.code!==rb.code).toBe(true);
    const excluded=[ra.config.name,rb.config.name,ra.config.color,rb.config.color,ra.code,rb.code];
    phase('unclaimed-denials');
    for(const r of [ra,rb]){
      for(const actor of [operator,a,b,peer])await deny(actor,own(r)+'/setup-review',excluded);
      await publicDenied(visitor,r);
    }
    phase('wrong-owner');await claim(b,ra,false);
    phase('wrong-owner-membership');
    await expect(b.getByRole('heading',{name:'No schools are linked yet',exact:true})).toBeVisible();
    phase('claim-a');await claim(a,ra,true);
    phase('claim-b');await claim(b,rb,true);
    phase('owner-review');await review(a,ra,rb);await review(b,rb,ra);
    phase('isolated-final');
    await deny(a,own(rb)+'/setup-review',[rb.config.name,rb.config.color,rb.code]);
    await deny(b,own(ra)+'/setup-review',[ra.config.name,ra.config.color,ra.code]);
    for(const r of [ra,rb]){
      await deny(operator,own(r)+'/setup-review',excluded);
      await deny(peer,own(r)+'/setup-review',excluded);
    }
    await operator.goto('/workspace');await expect(operator.getByRole('heading',{name:'No schools are linked yet',exact:true})).toBeVisible();
    await peer.goto('/workspace');await expect(peer.getByRole('link',{name:/Cedar School/})).toHaveCount(1);
    await expect(peer.getByRole('link',{name:/Synthetic .* Academy/})).toHaveCount(0);
    await a.goto('/workspace');await expect(a.getByRole('link',{name:new RegExp(ra.config.name)})).toHaveCount(1);
    await expect(a.getByRole('link',{name:new RegExp(rb.config.name)})).toHaveCount(0);
    await b.goto('/workspace');await expect(b.getByRole('link',{name:new RegExp(rb.config.name)})).toHaveCount(1);
    await expect(b.getByRole('link',{name:new RegExp(ra.config.name)})).toHaveCount(0);
    expect(peerId!==ra.id&&peerId!==rb.id).toBe(true);
    phase('public-final');await publicDenied(visitor,ra);await publicDenied(visitor,rb);
    const publicPeer=await visitor.goto('/schools/cedar-school');expect(publicPeer?.status()===200).toBe(true);
    await expect(visitor.getByRole('heading',{level:1})).toHaveText('Cedar School');
    if(!publicPeer)throw Error('Peer public control missing.');
    const peerRaw=await publicPeer.text(),peerShown=await visitor.locator('body').innerText();
    expect(!excluded.some(x=>peerRaw.includes(x)||peerShown.includes(x))).toBe(true);
    expect((await vc.cookies(base)).some(c=>c.name==='eduverse-session')).toBe(false);
    ra.code='';rb.code='';phase('final');
  }finally{await Promise.all(contexts.map(c=>c.close()));}
});
