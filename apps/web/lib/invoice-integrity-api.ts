import 'server-only';
import {response} from './api';
import {invoiceIntegrityScope,invoiceIntegrityView,type InvoiceIntegrityScope} from './invoice-integrity-contracts';
export async function readInvoiceIntegrity(token:string,raw:InvoiceIntegrityScope){
  const {schoolId,invoiceId}=invoiceIntegrityScope.parse(raw);
  const path='/api/v1/schools/'+schoolId+'/fee-invoices/'+invoiceId+'/recorded-payments/integrity';
  const res=await response(path,token);
  // One authoritative aggregate must be a complete exact 200 response.
  if(res.status!==200||res.headers.has('Content-Range')){
    await res.body?.cancel().catch(()=>{});
    throw Error('Invoice integrity is unavailable');
  }
  return invoiceIntegrityView.parse(await res.json());
}
