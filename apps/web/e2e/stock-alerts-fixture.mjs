// TEST ONLY: ephemeral synthetic low-stock API for isolated browser checks.
const full='ed5045af-60ec-4b24-b296-368de3db9db7';
const reader='f749bb4c-9f7e-46ea-8454-acf1bf8a5172';
const manager='d6baf5b3-8c87-49ba-b62c-8c2974b3a4c3';
const stockOnly='1ead261d-5956-49a1-bc15-1018bf528027';
const off='c75067a7-5bf7-491f-99e8-88b9bce18219';
const deniedStock='bac44569-1537-422e-86b5-7ea544a0cc5b';
const first='14931ee5-6d39-4aec-915f-0c1e9214b67e';
const retired='16c2cc69-11da-40cd-b3a2-3f271d4c1b53';
const entries=[
  {itemId:first,code:'FIX-ZERO',label:'Fictional first low item',unitLabel:'boxes',quantity:0,threshold:5},
  ...Array.from({length:22},(_,i)=>({itemId:'ea000000-819c-47f9-8ac8-'+String(i+1).padStart(12,'0'),code:'FIX-'+(i+1),
    label:'Fictional paged item '+(i+1),unitLabel:'units',quantity:5,threshold:5})),
];
const scopes=[full,reader,manager,stockOnly,off,deniedStock];

export function createStockAlertsFixture(){
  const events=[];
  const config=new Map(scopes.map(id=>[id,new Map([
    ...entries.map(({itemId,threshold})=>[itemId,{itemId,threshold,revision:1}]),
    [retired,{itemId:retired,threshold:2,revision:1}],
  ])]));
  const memberSchools=scopes.map((id,i)=>({id,slug:'fictional-stock-alerts-'+i,displayName:'Fictional Alert School '+i,
    permissions:id===stockOnly?['inventory.stock.read','inventory.stock.manage']:[
      ...(id!==manager?['inventory.stock.alerts.read']:[]),...(id!==reader?['inventory.stock.alerts.manage']:[]),
      ...([full,deniedStock].includes(id)?['inventory.stock.read']:[]),
    ],
  }));
  function health(json){return json(200,events);}
  async function api(path,request,response,read,json){
    const stock=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/inventory\/stock\/(capabilities|items(?:\/([0-9a-f-]+)(\/movements)?)?)$/);
    if(stock&&scopes.includes(stock[1])){
      const [,tenant,resource,itemId,movements]=stock;
      events.push({tenant,resource,method:request.method,query:Object.fromEntries(path.searchParams)});
      response.setHeader('Cache-Control','no-store');
      const out=(status,body)=>{json(status,body);return true;};
      if(request.method!=='GET')return out(405,{});
      if(resource==='capabilities')return out(200,{canRead:tenant===full,canManage:false});
      if(tenant!==full)return out(403,{});
      if(itemId!==first)return out(404,{});
      if(movements)return out(200,[{id:'3aa97217-2519-44f3-9a51-ab8c9815c074',itemRevision:2,
        direction:'USED',amount:4,previousQuantity:4,resultingQuantity:0,
        movedOn:'2026-12-01',movedAt:'2026-12-01T11:23:00Z'}]);
      return out(200,{id:first,code:'FIX-ZERO',label:'Fictional first low item',unitLabel:'boxes',quantity:0,active:true,revision:2});
    }
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/inventory\/stock\/(low-stock(?:\/capabilities)?|items\/([0-9a-f-]+)\/low-stock-threshold)$/);
    if(!match||!scopes.includes(match[1]))return false;
    const [,tenant,resource,itemId]=match,method=request.method,event={tenant,resource,method};
    events.push(event);
    const out=(status,body)=>{json(status,body);return true;};
    if([off,stockOnly].includes(tenant))return out(403,{});
    const canRead=tenant!==manager,canManage=tenant!==reader,rows=config.get(tenant);
    response.setHeader('Cache-Control','no-store');
    if(resource==='low-stock/capabilities')return out(200,{canRead,canManage});
    if(resource==='low-stock'){
      if(!canRead)return out(403,{});
      const after=path.searchParams.get('after')??'',limit=Number(path.searchParams.get('limit')??30);
      return out(200,entries.map(row=>({...row,threshold:rows.get(row.itemId).threshold})).filter(row=>
        row.itemId>after&&row.threshold!==null&&row.quantity<=row.threshold).slice(0,limit));
    }
    if(!canManage)return out(403,{});
    const found=rows.get(itemId);
    if(!found)return out(404,{});
    if(method==='GET')return out(200,found);
    if(method==='PUT'){
      const input=JSON.parse(await read(request));Object.assign(event,{itemId,input});
      if(itemId===retired||found.revision!==input.expectedRevision)return out(409,{});
      if(found.threshold!==input.threshold)Object.assign(found,{threshold:input.threshold,revision:found.revision+1});
      return out(200,found);
    }
    return out(405,{});
  }
  return {memberSchools,health,api};
}
