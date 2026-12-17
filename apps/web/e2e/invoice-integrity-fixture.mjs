// TEST ONLY: synthetic issued-invoice staff scope and exact aggregate rows.
const school='a509f140-6adf-4a60-ae2d-84a2f6416037',denied='c24eb8c5-4f64-48d3-8be8-eb090fc619af',
  invoiceId='55f6d177-2c8c-45c6-a62d-27aa88f92182',issueReview='b097b289-8e04-4b7f-8e54-fe3e2d010ab6',
  reconciliation='581cdca1-87b8-4be5-b846-99d9cdeafa6d',
  malformed='6b7bccc0-78f5-4b13-8e46-39fad91e28f8',draft='27277528-389c-4dd8-b654-81aca65fe31f',
  absent='2837ac2d-2c88-48db-8904-3474fbbdca01',studentId='9c313c4c-58d1-4caa-b6ea-9462f0a4b169',
  planId='2146d818-e0ba-4416-a1a4-dd84f382d535';
const referenceSchool='984fa876-e2b7-4de5-8eef-1d7bda639e0f', referenceOtherSchool='1431b55c-c8db-4940-9f82-4cc68dfaa5cb',
  referenceInvoice='5f34e6c4-ce4e-4e0f-9622-2151dd2e9baf', referencePlan='839babd1-3aff-4ef8-94d2-2d40ba0045bb',
  referenceStudent='5b79bb03-9c29-4742-a7ab-ec11dee3e38e', referenceValue='FEE-'+'A'.repeat(32),
  referencePartial='FEE-'+'B'.repeat(32), referenceIssuedAt='2090-01-01T04:30:12.123456Z';
const schoolToday='2090-01-10',stamp='2090-01-01T09:00:00+05:30',unavailable={};
const ready={currency:'INR',currencyMinorDigits:2,schoolToday,invoiceMinor:'10001',scheduledThroughTodayMinor:'10001',
  grossRecordedMinor:'900719925474099312345678',reversedMinor:'900719925474099312335677',activeRecordedMinor:'10001',
  remainingMinor:'0',status:'FULLY_RECORDED',discrepancies:[]};

// Keep this invoice independent from integrity-only and printed receipt fixtures.
const rehearsalReceipts=[
  {id:'467a5435-b33f-4ce8-9097-000000000001',amountMinor:7000},
  {id:'467a5435-b33f-4ce8-9097-000000000002',amountMinor:3001},
].map(row=>({...row,receiptReference:'RCPT-'+row.id.replaceAll('-','').toUpperCase(),
  method:'CASH',receivedOn:'2090-01-01',createdAt:stamp,reversed:false,reversedAt:null}));

export function createInvoiceIntegrityFixture(){
  const trace=[], referenceTrace=[];
  let referenceMode='current';
  const memberSchools=[
    {id:school,slug:'fictional-integrity-school',displayName:'Fictional Invoice Integrity School',permissions:['fees.read']},
    {id:denied,slug:'fictional-no-finance',displayName:'Fictional Unentitled School',permissions:[]},
    {id:referenceSchool,slug:'fictional-fee-reference',displayName:'Fictional Fee Reference School',permissions:['fees.read']},
    {id:referenceOtherSchool,slug:'fictional-other-fee-reference',displayName:'Fictional Other Fee School',permissions:['fees.read']},
  ];
  async function referenceHealth(request,read,json){
    if(request.method==='GET')return json(200,referenceTrace);
    if(request.method!=='POST')return json(405,{});
    const {mode,reset}=JSON.parse(await read(request));
    if(!['current','stale','revoked'].includes(mode))return json(400,{});
    referenceMode=mode;
    if(reset===true)referenceTrace.length=0;
    return json(200,{mode});
  }
  async function referenceApi(path,request,response,read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/fee-invoices(?:\/(issued\/reference-lookup|[0-9a-f-]+))?$/);
    if(!match||![referenceSchool,referenceOtherSchool].includes(match[1]))return false;
    const [,tenant,selection]=match,method=request.method;
    const result=(status,data)=>{response.setHeader('Cache-Control','no-store');json(status,data);return true;};
    const miss=()=>{response.writeHead(404,{'Cache-Control':'no-store'});response.end();return true;};
    if(selection===undefined&&method==='GET')return result(200,[]);
    if(selection==='issued/reference-lookup'){
      if(method!=='POST'||path.search!==''||request.headers['content-type']!=='application/json')return result(400,{});
      let data;
      try{data=JSON.parse(await read(request));}catch{return result(400,{});}
      if(!data||Object.keys(data).length!==1||typeof data.reference!=='string'||data.reference.length!==36||
          !/^FEE-[0-9A-F]{32}$/.test(data.reference))return result(400,{});
      const found=tenant===referenceSchool&&(data.reference===referenceValue||data.reference===referencePartial);
      referenceTrace.push({action:'lookup',method,matched:found});
      if(referenceMode==='revoked')return result(403,{});
      if(!found)return miss();
      const partial=data.reference===referencePartial;
      if(partial)response.setHeader('Content-Range','bytes 0-12/220');
      return result(partial?206:200,{id:referenceInvoice,planId:referencePlan,issuedAt:referenceIssuedAt});
    }
    if(selection===referenceInvoice&&method==='GET'){
      referenceTrace.push({action:'detail',method,matched:tenant===referenceSchool});
      if(referenceMode==='revoked')return result(403,{});
      if(tenant!==referenceSchool)return miss();
      const issuedAt=referenceMode==='stale'?'2090-01-01T04:30:12.123455Z':referenceIssuedAt;
      return result(200,{invoice:{id:referenceInvoice,planId:referencePlan,reference:referenceValue,issuedAt,
        state:'ISSUED',studentId:referenceStudent,currency:'INR',currencyMinorDigits:2,createdAt:stamp,revision:1},
        lines:[{label:'Private synthetic line',amountMinor:705,dueOn:schoolToday}],totalMinor:705});
    }
    return miss();
  }
  async function api(path,request,response,_read,json){
    if(await referenceApi(path,request,response,_read,json))return true;
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/fee-invoices\/([0-9a-f-]+)(?:\/(recorded-payments(?:\/integrity)?))?$/);
    if(!match||![school,denied].includes(match[1]))return false;
    const [,tenant,id,operation]=match,method=request.method;
    if(operation==='recorded-payments'&&id!==reconciliation)return false;
    const after=path.searchParams.get('after'),limit=path.searchParams.get('limit');
    trace.push({tenant,id,operation,method,...(operation==='recorded-payments'?{after,limit}:{})});
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(method!=='GET')return reply(405,unavailable);
    if(tenant===denied)return reply(403,unavailable);
    if(id===absent||![invoiceId,issueReview,malformed,draft,reconciliation].includes(id))return reply(404,unavailable);
    if(operation==='recorded-payments'){
      if(limit!=='21'||(after!==null&&!rehearsalReceipts.some(({id})=>id===after))) return reply(400,unavailable);
      return reply(200,{balance:{currency:'INR',currencyMinorDigits:2,invoiceMinor:10001,recordedMinor:10001,remainingMinor:0},
        payments:rehearsalReceipts.filter(({id})=>!after||id>after)});
    }
    if(operation){
      if(id===reconciliation)return reply(200,{...ready,grossRecordedMinor:'10001',reversedMinor:'0'});
      if(id===draft)return reply(404,unavailable);
      if(id===issueReview)return reply(200,{...ready,currency:'ZZZ',currencyMinorDigits:null,invoiceMinor:'0',
        scheduledThroughTodayMinor:null,grossRecordedMinor:'501',reversedMinor:'0',activeRecordedMinor:'501',remainingMinor:null,status:'NEEDS_REVIEW',
        discrepancies:['MISSING_ISSUED_LINES','UNSUPPORTED_CURRENCY','ACTIVE_EXCEEDS_INVOICE']});
      if(id===malformed)return reply(200,{...ready,grossRecordedMinor:12345});
      return reply(200,ready);
    }
    const isDraft=id===draft;
    return reply(200,{invoice:{id,reference:isDraft?'FIXTURE-DRAFT':'FIXTURE-ISSUED',currency:'INR',currencyMinorDigits:2,
      planId,studentId,createdAt:stamp,issuedAt:isDraft?null:stamp,state:isDraft?'DRAFT':'ISSUED',revision:isDraft?0:1},
      lines:[{label:'Fictional line',amountMinor:10001,dueOn:schoolToday}],totalMinor:10001});
  }
  return {memberSchools,api,health:json=>json(200,trace),referenceHealth};
}
