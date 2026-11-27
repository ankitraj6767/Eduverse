import assert from 'node:assert/strict';
import test from 'node:test';
import {invoiceIntegrityPath,invoiceIntegrityView} from '../lib/invoice-integrity-contracts.ts';

const full={currency:'INR',currencyMinorDigits:2,schoolToday:'2090-01-10',invoiceMinor:'9007199254740993',
  scheduledThroughTodayMinor:'9007199254740993',grossRecordedMinor:'90071992547409930000000000000000',
  reversedMinor:'90071992547409920992800745259007',activeRecordedMinor:'9007199254740993',remainingMinor:'0',
  status:'FULLY_RECORDED',discrepancies:[]};
test('exact string arithmetic validates fully recorded and rejects forged healthy totals',()=>{
  assert.equal(invoiceIntegrityView.safeParse(full).success,true);
  assert.equal(invoiceIntegrityView.safeParse({...full,activeRecordedMinor:'9007199254740992'}).success,false);
  for(const change of [{remainingMinor:'4'},{remainingMinor:null},{invoiceMinor:24},{currencyMinorDigits:4},
    {scheduledThroughTodayMinor:'9007199254740994'},{status:'UNRECORDED'},{schoolToday:'2090-02-30'}]){
    assert.equal(invoiceIntegrityView.safeParse({...full,...change}).success,false);
  }
});
test('uncertain totals remain unavailable while named independent discrepancies are preserved',()=>{
  const review={...full,status:'NEEDS_REVIEW',discrepancies:['UNSUPPORTED_CURRENCY','RECEIPT_PARTITION_MISMATCH'],
    currency:'ZZZ',currencyMinorDigits:null,grossRecordedMinor:'9',remainingMinor:null,scheduledThroughTodayMinor:null};
  const parsed=invoiceIntegrityView.parse({...review,studentName:'not exposed',receiptId:'not exposed'});
  assert.equal(parsed.currencyMinorDigits,null);
  assert.equal(parsed.remainingMinor,null);
  assert.equal('studentName' in parsed,false);
  assert.equal('receiptId' in parsed,false);
  assert.equal(invoiceIntegrityView.safeParse({...review,remainingMinor:'0'}).success,false);
  assert.equal(invoiceIntegrityView.safeParse({...review,discrepancies:['UNSUPPORTED_CURRENCY','UNSUPPORTED_CURRENCY']}).success,false);
  assert.equal(invoiceIntegrityView.safeParse({...review,discrepancies:['UNRECOGNIZED']}).success,false);
});
test('integrity remains nested under one scoped staff invoice only',()=>{
  const school='a509f140-6adf-4a60-ae2d-84a2f6416037',invoice='55f6d177-2c8c-45c6-a62d-27aa88f92182';
  assert.equal(invoiceIntegrityPath(school,invoice),'/workspace/'+school+'/fees/invoices/'+invoice+'/integrity');
  assert.throws(()=>invoiceIntegrityPath(school,'../my-invoices'));
});
