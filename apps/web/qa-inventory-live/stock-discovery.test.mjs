import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001';
const willow='ab100000-0000-4000-8000-000000000002';
const module='/modules/inventory',delegable='/role-capabilities',roles='/roles';
const stock='/inventory/stock',cap=stock+'/capabilities',items=stock+'/items';
const read='inventory.stock.read',manage='inventory.stock.manage';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed stock discovery requires module authority and preserves exact isolated movements', {timeout:75_000}, async()=>{
  const file=process.env.EDUVERSE_SMOKE_INVENTORY_FIXTURE;
  if(!file)throw new Error('Prepare the disposable stock inventory fixture first.');
  const {tokens}=JSON.parse(await readFile(file,'ascii'));
  function token(actor){
    const raw=tokens?.[actor];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+actor);
    return raw;
  }
  const actors=['registrar','reviewer','publisher','guardian','student'];
  const subject=Object.fromEntries(actors.map(actor=>[actor,JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub]));
  assert.equal(new Set(Object.values(subject)).size,5);
  assert.ok(Object.values(subject).every(value=>uuid.test(value)));
  async function req(actor,school,path,status,method='GET',body){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(body)headers.set('Content-Type','application/json');
    const result=await fetch(api+school+path,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(6_000),
    });
    assert.equal(result.status,status,(actor??'anonymous')+' '+method+' '+path);
    if(status>=400||status===204)return null;
    if(path.startsWith(stock))assert.equal(result.headers.get('cache-control'),'no-store');
    return result.json();
  }
  const moduleState=(enabled,revision)=>({key:'inventory',enabled,revision});
  const update=(enabled,expectedRevision)=>({enabled,expectedRevision});
  const catalog=async(admin,school)=>(await req(admin,school,delegable,200))
    .filter(row=>row.key.startsWith('inventory.stock.'))
    .sort((a,b)=>a.key.localeCompare(b.key));
  async function equip(admin,school){
    const all=await req(admin,school,'/modules',200);
    assert.deepEqual(all.find(row=>row.key==='inventory'),moduleState(false,0));
    assert.deepEqual(await catalog(admin,school),[]);
    await req(admin,school,cap,403);
    await req('guardian',school,module,403,'PUT',update(true,0));
    assert.deepEqual(await req(admin,school,module,200,'PUT',update(true,0)),moduleState(true,1));
    const permissions=await catalog(admin,school);
    assert.deepEqual(permissions.map(({key,groupName})=>[key,groupName]),[[manage,'Inventory'],[read,'Inventory']]);
    for(const [grant,actor,label] of [[read,'reviewer','Synthetic Stock Reader'],[manage,'guardian','Synthetic Stock Manager']]){
      const role=await req(admin,school,roles,201,'POST',{label,permissions:[grant]});
      assert.ok(uuid.test(role.id));
      assert.deepEqual(role.permissions,[grant]);
      await req(admin,school,roles+'/'+role.id+'/members',204,'PUT',{subject:subject[actor]});
    }
    assert.deepEqual(await req('reviewer',school,cap,200),{canRead:true,canManage:false});
    assert.deepEqual(await req('guardian',school,cap,200),{canRead:false,canManage:true});
  }
  await equip('registrar',cedar);
  await equip('publisher',willow);
  await req('registrar',willow,module,403,'PUT',update(false,1));
  await req('guardian',cedar,module,403,'PUT',update(false,1));
  await req('reviewer',cedar,module,403,'PUT',update(false,1));
  await req('guardian',cedar,delegable,403);
  await req('student',cedar,cap,403);
  await req(null,cedar,cap,401);

  const sku={code:'QA-SYNTHETIC-STOCK',label:'Synthetic Cedar Stock',unitLabel:'kit'};
  await req('reviewer',cedar,items,403,'POST',sku);
  await req('guardian',cedar,items,403);
  const local=await req('guardian',cedar,items,201,'POST',sku);
  const foreign=await req('guardian',willow,items,201,'POST',{...sku,label:'Synthetic Willow Stock'});
  assert.ok(uuid.test(local.id)&&uuid.test(foreign.id)&&local.id!==foreign.id);
  assert.deepEqual(local,{id:local.id,active:true,revision:0});
  const exact=items+'/'+local.id,other=items+'/'+foreign.id;
  const ledger=exact+'/movements',foreignLedger=other+'/movements';
  const receipt={operationId:crypto.randomUUID(),direction:'RECEIPT',amount:5,expectedRevision:0};

  await req('guardian',cedar,exact,403);
  await req('guardian',cedar,ledger,403);
  await req('reviewer',cedar,ledger,403,'POST',receipt);
  await req('reviewer',willow,exact,404);
  await req('reviewer',cedar,other,404);
  await req('guardian',willow,ledger,404,'POST',receipt);
  await req('guardian',cedar,foreignLedger,404,'POST',receipt);
  assert.deepEqual(await req('reviewer',willow,foreignLedger,200),[]);
  const posted=await req('guardian',cedar,ledger,201,'POST',receipt);
  assert.ok(uuid.test(posted.id));
  assert.deepEqual(posted,{id:posted.id,itemRevision:1});
  assert.deepEqual(await req('guardian',cedar,ledger,200,'POST',receipt),posted);
  await req('guardian',cedar,ledger,409,'POST',{...receipt,amount:4});
  await req('guardian',cedar,ledger,409,'POST',{...receipt,expectedRevision:1});
  await req('registrar',cedar,ledger,409,'POST',receipt); // same permission is not the same operation actor

  const used={operationId:crypto.randomUUID(),direction:'USED',amount:2,expectedRevision:1};
  const change=await req('guardian',cedar,ledger,201,'POST',used);
  const originalItem=await req('reviewer',cedar,exact,200);
  const originalLedger=await req('reviewer',cedar,ledger,200);
  assert.deepEqual(originalItem,{id:local.id,code:sku.code,label:sku.label,unitLabel:sku.unitLabel,quantity:3,active:true,revision:2});
  assert.deepEqual(originalLedger.map(({id,itemRevision,direction,amount,previousQuantity,resultingQuantity})=>
    ({id,itemRevision,direction,amount,previousQuantity,resultingQuantity})),[
    {id:posted.id,itemRevision:1,direction:'RECEIPT',amount:5,previousQuantity:0,resultingQuantity:5},
    {id:change.id,itemRevision:2,direction:'USED',amount:2,previousQuantity:5,resultingQuantity:3},
  ]);
  for(const row of originalLedger){
    assert.deepEqual(Object.keys(row).sort(),['amount','direction','id','itemRevision','movedAt','movedOn','previousQuantity','resultingQuantity']);
    const serialized=JSON.stringify(row);
    for(const hidden of [receipt.operationId,used.operationId,...Object.values(subject)])assert.ok(!serialized.includes(hidden));
  }
  assert.deepEqual(await req('registrar',cedar,module,200,'PUT',update(false,1)),moduleState(false,2));
  assert.deepEqual(await catalog('registrar',cedar),[]);
  await req('guardian',cedar,cap,403);
  await req('reviewer',cedar,exact,403);
  await req('reviewer',cedar,ledger,403);
  await req('guardian',cedar,ledger,403,'POST',receipt);
  await req('registrar',cedar,module,409,'PUT',update(true,1));
  assert.equal((await req('reviewer',willow,other,200)).quantity,0);
  assert.deepEqual(await req('reviewer',willow,foreignLedger,200),[]);

  assert.deepEqual(await req('registrar',cedar,module,200,'PUT',update(true,2)),moduleState(true,3));
  assert.deepEqual(await req('reviewer',cedar,exact,200),originalItem);
  assert.deepEqual(await req('reviewer',cedar,ledger,200),originalLedger);
  assert.deepEqual(await req('guardian',cedar,ledger,200,'POST',receipt),posted);
  assert.deepEqual(await req('reviewer',cedar,ledger,200),originalLedger);
});
