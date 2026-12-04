// TEST ONLY: one dedicated staff membership. The native PostgreSQL test owns FIFO/persistence proof.
const school='5300ac19-c9bd-4c59-b499-111556b4d808';
const book='23c3fc8a-af61-4c48-b1f0-fc361bebc603';
const copy='ee695ea4-b7d0-4218-a58c-61c039ea6502';
const firstBorrower='274ada21-2e6c-4fbb-b56d-dd64c7afd301';
const nextBorrower='274ada21-2e6c-4fbb-b56d-dd64c7afd302';
const firstLoan='98a6f9ac-637b-45c8-83d3-b4ff011e9301';
const nextLoan='98a6f9ac-637b-45c8-83d3-b4ff011e9302';
const firstHold='7b67b676-e19f-49f6-8e79-845c73e58c01';
const nextHold='7b67b676-e19f-49f6-8e79-845c73e58c02';
const today='2090-06-01', accession='FIFO-HANDOFF-1', title='Synthetic one-copy title';
const firstName='Synthetic first handoff learner', nextName='Synthetic next handoff learner';
const exactCopy={bookId:book,copyId:copy,title,accessionCode:accession};

export function createStaffLibraryHoldHandoffFixture(){
  const events=[];
  const tracePath='/health/staff-library-hold-handoff';
  const health=json=>json(200,events);
  const memberSchool={id:school,slug:'fictional-library-hold-handoff',displayName:'Fictional Hold Handoff School',
    permissions:['library_reservations.staff.read','library.loans.manage']};
  const holds=new Map([
    [firstHold,{id:firstHold,studentId:firstBorrower,cursor:1,revision:1,fulfilledLoan:firstLoan}],
    [nextHold,{id:nextHold,studentId:nextBorrower,cursor:2,revision:0,fulfilledLoan:null}],
  ]);
  const loans=new Map([[firstLoan,{...exactCopy,id:firstLoan,studentId:firstBorrower,studentName:firstName,
    issuedOn:'2090-05-27',dueOn:'2090-06-07',returnedOn:null}]]);
  function history(){return {loanCount:loans.size,returned:loans.get(firstLoan).returnedOn,
    oldHoldLoan:holds.get(firstHold).fulfilledLoan,nextHoldLoan:holds.get(nextHold).fulfilledLoan};}
  async function api(path,request,response,read,json){
    const root='/api/v1/schools/'+school+'/library/';
    if(!path.pathname.startsWith(root))return false;
    const route=path.pathname.slice(root.length),method=request.method;
    const result=(status,body)=>{response.setHeader('Cache-Control','no-store');json(status,body);return true;};
    const write=(action,details)=>events.push({tenant:school,action,method,...details,history:history()});
    const open=[...loans.values()].some(x=>x.returnedOn===null);
    if(method==='GET'&&route==='reservation-capabilities')return result(200,{canRead:true,canManage:false});
    if(method==='GET'&&route==='loan-capabilities')return result(200,{canRead:true,canIssue:true,schoolToday:today});
    if(method==='GET'&&route==='books/'+book+'/reservations'){
      const remaining=holds.get(nextHold);
      if(remaining.fulfilledLoan!==null)return result(200,[]);
      const {id,studentId,cursor,revision}=remaining;
      return result(200,[{id,studentId,cursor,revision,position:1,state:open?'WAITING':'READY',expiresOn:'2090-06-04'}]);
    }
    if(method==='GET'&&route==='loans')return result(200,[...loans.values()]);
    if(method==='GET'&&route.startsWith('loans/')){
      const record=loans.get(route.slice(6));
      return record?result(200,record):result(404,{});
    }
    if(method==='GET'&&route==='lendable-copies'){
      const search=path.searchParams.get('search')?.toLowerCase()??'';
      return result(200,!open&&exactCopy.accessionCode.toLowerCase().startsWith(search)?[exactCopy]:[]);
    }
    if(method==='GET'&&route==='borrowers'){
      const search=path.searchParams.get('search')?.toLowerCase()??'';
      return result(200,nextName.toLowerCase().startsWith(search)?[{studentId:nextBorrower,studentName:nextName}]:[]);
    }
    if(method==='PUT'&&route==='loans/'+firstLoan+'/return'){
      const record=loans.get(firstLoan);
      if(record.returnedOn!==null){write('duplicate-return',{});return result(409,{});}
      record.returnedOn=today;
      write('return',{loan:firstLoan});
      return result(200,record);
    }
    if(method==='POST'&&route==='books/'+book+'/copies/'+copy+'/loans'){
      const input=JSON.parse(await read(request));
      if(open||holds.get(nextHold).fulfilledLoan!==null||input.studentId!==nextBorrower||input.dueOn!=='2090-06-08'||
        !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/.test(input.operationId??'')){
        write('unexpected-issue',{});
        return result(409,{});
      }
      const record={...exactCopy,id:nextLoan,studentId:nextBorrower,studentName:nextName,
        issuedOn:today,dueOn:input.dueOn,returnedOn:null};
      loans.set(nextLoan,record);
      Object.assign(holds.get(nextHold),{fulfilledLoan:nextLoan,revision:1});
      write('issue',{loan:nextLoan,student:nextBorrower,book,copy});
      return result(201,record);
    }
    if(method!=='GET')write('unexpected-write',{});
    return result(404,{});
  }
  return {memberSchool,api,tracePath,health};
}
