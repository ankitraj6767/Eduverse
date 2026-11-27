// TEST ONLY: synthetic issued-invoice staff scope and exact aggregate rows.
const school='a509f140-6adf-4a60-ae2d-84a2f6416037',denied='c24eb8c5-4f64-48d3-8be8-eb090fc619af',
  invoiceId='55f6d177-2c8c-45c6-a62d-27aa88f92182',issueReview='b097b289-8e04-4b7f-8e54-fe3e2d010ab6',
  malformed='6b7bccc0-78f5-4b13-8e46-39fad91e28f8',draft='27277528-389c-4dd8-b654-81aca65fe31f',
  absent='2837ac2d-2c88-48db-8904-3474fbbdca01',studentId='9c313c4c-58d1-4caa-b6ea-9462f0a4b169',
  planId='2146d818-e0ba-4416-a1a4-dd84f382d535';
const schoolToday='2090-01-10',stamp='2090-01-01T09:00:00+05:30',unavailable={};
const ready={currency:'INR',currencyMinorDigits:2,schoolToday,invoiceMinor:'10001',scheduledThroughTodayMinor:'10001',
  grossRecordedMinor:'900719925474099312345678',reversedMinor:'900719925474099312335677',activeRecordedMinor:'10001',
  remainingMinor:'0',status:'FULLY_RECORDED',discrepancies:[]};

export function createInvoiceIntegrityFixture(){
  const trace=[];
  const memberSchools=[
    {id:school,slug:'fictional-integrity-school',displayName:'Fictional Invoice Integrity School',permissions:['fees.read']},
    {id:denied,slug:'fictional-no-finance',displayName:'Fictional Unentitled School',permissions:[]},
  ];
  async function api(path,request,response,_read,json){
    const match=path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/fee-invoices\/([0-9a-f-]+)(?:\/(recorded-payments\/integrity))?$/);
    if(!match||![school,denied].includes(match[1]))return false;
    const [,tenant,id,operation]=match,method=request.method;
    trace.push({tenant,id,operation,method});
    const reply=(status,body)=>{json(status,body);return true;};
    response.setHeader('Cache-Control','no-store');
    if(method!=='GET')return reply(405,unavailable);
    if(tenant===denied)return reply(403,unavailable);
    if(id===absent||![invoiceId,issueReview,malformed,draft].includes(id))return reply(404,unavailable);
    if(operation){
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
  return {memberSchools,api,health:json=>json(200,trace)};
}
