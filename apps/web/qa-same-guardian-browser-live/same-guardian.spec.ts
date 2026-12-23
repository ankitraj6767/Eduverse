import {expect,test,type Page,type BrowserContext,type Request} from '@playwright/test';

const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';

function disposablePassword(name:string){
  const value=process.env[name];
  if(!value||!/^[a-f0-9]{40}$/.test(value))throw new Error('Missing exact disposable fixture password.');
  return value;
}
async function signedIn(context:BrowserContext){
  const cookies=await context.cookies(base);
  const session=cookies.filter(cookie=>cookie.name==='eduverse-session');
  expect(session.length===1&&session[0]?.httpOnly===true).toBe(true);
}
async function keycloakSignIn(page:Page,username:string,password:string,button:string){
  await page.getByRole('button',{name:button,exact:true}).click();
  await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
  expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
  await page.locator('#username').fill(username);
  await page.locator('#password').fill(password);
  await page.locator('#kc-login').click();
}
const title='one genuine guardian switches two linked schools without retaining an unrelated or revoked child';
const profiles=[
 {id:cedar,slug:'cedar-school',name:'Cedar School',brand:'#164E63',child:'Synthetic Cedar Linked Learner',peer:'Synthetic Cedar Unlinked Peer',
  username:'synthetic-cedar-guardian',password:'EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD'},
 {id:willow,slug:'willow-school',name:'Willow School',brand:'#4C1D95',child:'Synthetic Willow Linked Learner',peer:'Synthetic Willow Unlinked Peer',
  username:'synthetic-willow-guardian',password:'EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD'}
] as const;
type Profile=typeof profiles[number];
const manage='/workspace/'+cedar+'/students/af220000-0000-4000-8000-000000000001/guardians';
const names=profiles.flatMap(p=>[p.child,p.peer]);
const financialNames=['CEDAR-LINKED-SYNTHETIC-INVOICE','WILLOW-LINKED-SYNTHETIC-INVOICE','CEDAR-PEER-SYNTHETIC-INVOICE','WILLOW-PEER-SYNTHETIC-INVOICE'];
const academicNames=['Cedar Linked synthetic homework','Willow Linked synthetic homework','Cedar Peer synthetic homework','Willow Peer synthetic homework'];
function exclude(body:string,allowed?:string){
  expect(names.filter(name=>name!==allowed).some(name=>body.includes(name))).toBe(false);
}
async function signIn(page:Page,context:BrowserContext,username:string,password:string){
  await page.goto('/workspace');
  await keycloakSignIn(page,username,password,'Continue to school sign-in');
  await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
  await signedIn(context);
}
async function privatePage(page:Page,path:string,status:number,allowed?:string,records:readonly string[]=[]){
  const response=await page.goto(path);
  expect(response?.status()===status&&response.url()===base+path).toBe(true);
  expect(response?.headers()['cache-control']).toContain('no-store');
  if(!response)throw new Error('Missing exact private response.');
  const payload=await response.text(),body=await page.locator('body').innerText();
  exclude(payload,allowed);exclude(body,allowed);excludeRecords(payload,records);excludeRecords(body,records);
}
async function publicHome(page:Page,profile:Profile){
  const path='/schools/'+profile.slug,response=await page.goto(path);
  expect(response?.status()===200&&response.url()===base+path).toBe(true);
  await expect(page.getByRole('heading',{level:1})).toHaveText(profile.name);
  if(!response)throw new Error('Missing exact public school response.');
  const payload=await response.text(),body=await page.locator('body').innerText();exclude(payload);exclude(body);excludeRecords(payload);excludeRecords(body);
}
function excludeRecords(body:string,allowed:readonly string[]=[]){
  expect([...financialNames,...academicNames].filter(name=>!allowed.includes(name)).some(name=>body.includes(name))).toBe(false);
}
async function exactRecords(page:Page,profile:Profile,linked:boolean){
  const root='/workspace/'+profile.id,schoolIndex=profile.id===cedar?0:1;
  const invoice=financialNames[schoolIndex]!,homework=academicNames[schoolIndex]!;
  await privatePage(page,root+'/my-invoices',200,linked?profile.child:undefined,linked?[invoice]:[]);
  const invoiceBody=await page.locator('body').innerText();excludeRecords(invoiceBody,linked?[invoice]:[]);
  if(linked)await expect(page.getByText(invoice,{exact:true})).toBeVisible();
  else await expect(page.getByText('No issued invoices are available for your linked students on this page.',{exact:true})).toBeVisible();
  const invoiceRoot=root+'/my-invoices/';
  // Same-school membership alone is not authority over a known peer invoice.
  await privatePage(page,invoiceRoot+'af230000-0000-4000-8000-000000000010',404);
  await privatePage(page,invoiceRoot+'af230000-0000-4000-8000-000000000009',linked?200:404,
    linked?profile.child:undefined,linked?[invoice]:[]);
  if(linked){
    await expect(page.getByRole('heading',{name:invoice,exact:true})).toBeVisible();
    await expect(page.getByRole('region',{name:'Issued invoice',exact:true}).getByText(profile.child,{exact:false})).toBeVisible();
  }
  await privatePage(page,root+'/my-homework',linked?200:404,undefined,linked?[homework]:[]);
  const homeworkBody=await page.locator('body').innerText();excludeRecords(homeworkBody,linked?[homework]:[]);
  if(linked)await expect(page.getByRole('heading',{name:homework,exact:true})).toBeVisible();
}
async function verifyPrivate(page:Page,profile:Profile,linked:boolean){
  await privatePage(page,'/workspace',200);
  for(const p of profiles)await expect(page.getByRole('link',{name:new RegExp(p.name)})).toHaveAttribute('href','/workspace/'+p.id);
  // Click an actual school chooser link using the same signed browser session.
  await page.getByRole('link',{name:new RegExp(profile.name)}).click();
  await expect(page).toHaveURL(base+'/workspace/'+profile.id);
  await expect(page.getByRole('heading',{name:'School workspace',exact:true})).toBeVisible();
  await expect(page.getByRole('main').locator('[data-workspace-accent] circle')).toHaveAttribute('fill',profile.brand);
  const workspaceBody=await page.locator('body').innerText();exclude(workspaceBody);excludeRecords(workspaceBody);
  await privatePage(page,'/workspace/'+profile.id+'/my-children',200,linked?profile.child:undefined);
  const roster=page.getByRole('region',{name:'Linked students',exact:true});
  await expect(roster.getByRole('listitem')).toHaveCount(linked?1:0);
  if(linked){
    await expect(roster.getByText(profile.child,{exact:true})).toBeVisible();
    await expect(roster.getByRole('link',{name:new RegExp('View transport stop')})).toHaveCount(profile.id===cedar?1:0);
  }else await expect(roster.getByText('No students are linked to your account in this school.',{exact:true})).toBeVisible();
  await exactRecords(page,profile,linked);
}
test(title,async({browser})=>{
  if(process.env.EDUVERSE_SAME_GUARDIAN_SIGNED_BROWSER!=='1')throw new Error('Independent signed launcher required.');
  const registrarPassword=disposablePassword('EDUVERSE_SMOKE_PASSWORD');
  const familyPassword=disposablePassword(profiles[0].password),peerPassword=disposablePassword(profiles[1].password);
  expect(new Set([registrarPassword,familyPassword,peerPassword]).size===3).toBe(true);
  const staff=await browser.newContext({baseURL:base}),family=await browser.newContext({baseURL:base}),
    peer=await browser.newContext({baseURL:base}),anonymous=await browser.newContext({baseURL:base});
  try{
    const registrar=await staff.newPage(),g=await family.newPage(),unlinked=await peer.newPage(),visitor=await anonymous.newPage();
    await publicHome(visitor,profiles[0]);await publicHome(visitor,profiles[1]);
    await signIn(g,family,profiles[0].username,familyPassword);
    await verifyPrivate(g,profiles[0],true);await verifyPrivate(g,profiles[1],true);
    await signIn(unlinked,peer,profiles[1].username,peerPassword);
    await privatePage(unlinked,'/workspace/'+cedar,404);await privatePage(unlinked,'/workspace/'+willow+'/my-children',404);
    // Hold a genuine already-authorized Cedar document response (no mocked
    // bytes), then switch the same browser page to Willow. Resume only that
    // old request; a discarded/aborted navigation cannot repaint Willow.
    const cedarPath=base+'/workspace/'+cedar+'/my-children';
    let release!:()=>void,done!:()=>void,fetched=false,routeError=false;
    const hold=new Promise<void>(resolve=>{release=resolve;}),finished=new Promise<void>(resolve=>{done=resolve;});
    const delay=async(route:import('@playwright/test').Route)=>{
      try{
        const actual=await route.fetch({maxRedirects:0,timeout:8000});
        if(actual.status()!==200||!actual.headers()['cache-control']?.includes('no-store'))throw Error('Unexpected held private response.');
        const body=await actual.text();exclude(body,profiles[0].child);excludeRecords(body);
        if(!body.includes(profiles[0].child))throw Error('Missing authorized held response.');
        fetched=true;await hold;
        try{await route.fulfill({response:actual});}catch{/* superseded browser navigation may abort */}
      }catch{routeError=true;}finally{done();}
    };
    await g.route(cedarPath,delay,{times:1});
    const older=g.goto(cedarPath).catch(()=>null);
    try{
      await expect.poll(()=>fetched||routeError).toBe(true);
      expect(fetched&&!routeError).toBe(true);
      await privatePage(g,'/workspace/'+willow+'/my-children',200,profiles[1].child);
    }finally{release();}
    await finished;await older;await g.unroute(cedarPath,delay);
    expect(routeError).toBe(false);
    await expect(g).toHaveURL(base+'/workspace/'+willow+'/my-children');
    await expect(g.getByText(profiles[1].child,{exact:true})).toBeVisible();
    await expect(g.getByText(profiles[0].child,{exact:true})).toHaveCount(0);
    await signIn(registrar,staff,'synthetic-registrar',registrarPassword);
    await expect(registrar.getByRole('link',{name:/Willow School/})).toHaveCount(0);
    expect((await registrar.goto(manage))?.status()).toBe(200);
    const links=registrar.getByRole('region',{name:'Linked guardian accounts',exact:true});
    const relationship=links.getByRole('listitem');await expect(relationship).toHaveCount(1);
    await relationship.getByText('Revoke access',{exact:true}).click();
    const revoke=relationship.getByRole('form',{name:/^Revoke guardian /});
    await revoke.getByRole('checkbox',{name:'Confirm removing this guardian’s access',exact:true}).check();
    let posts=0;const observe=(request:Request)=>{if(request.method()==='POST'&&request.url()===base+manage)posts++;};
    registrar.on('request',observe);
    try{
      await revoke.getByRole('button',{name:'Confirm revoke',exact:true}).click();
      await expect(links.getByText('No active guardian accounts are listed on this page.',{exact:true})).toBeVisible();
      const saved=await registrar.reload();expect(saved?.status()).toBe(200);expect(saved?.headers()['cache-control']).toContain('no-store');
      await expect(relationship).toHaveCount(0);expect(posts).toBe(1);
    }finally{registrar.off('request',observe);}
    // Reuse the same session; Cedar membership remains but its linked
    // private records are unavailable. Willow access and brand remain current.
    await verifyPrivate(g,profiles[0],false);await verifyPrivate(g,profiles[1],true);
    await signedIn(family);
    for(const page of [g,visitor]){await publicHome(page,profiles[0]);await publicHome(page,profiles[1]);}
    expect((await anonymous.cookies(base)).some(cookie=>cookie.name==='eduverse-session')).toBe(false);
  }finally{await Promise.all([staff.close(),family.close(),peer.close(),anonymous.close()]);}
});
