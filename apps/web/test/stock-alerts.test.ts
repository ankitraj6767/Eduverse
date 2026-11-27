import assert from 'node:assert/strict';
import {test} from 'node:test';
import {STOCK_ALERT_MANAGE,STOCK_ALERT_READ,stockAlertCapabilitySchema,stockAlertGrants,stockAlertPath,stockAlertQuery,stockLowRow,
  stockThresholdInput,stockThresholdInstruction,stockThresholdReceipt} from '../lib/stock-alert-contracts.ts';
const id='b4c7274b-5dea-4239-a878-d646570955dd',school='c31fec96-f7d4-4b52-9379-6d5a11e5ff2f';
test('ordinary stock rights do not substitute for independent alert permissions',()=>{
  const caps=stockAlertCapabilitySchema.parse({canRead:true,canManage:true});
  assert.deepEqual(stockAlertGrants(['inventory.stock.read','inventory.stock.manage'],caps),{canRead:false,canManage:false});
  assert.deepEqual(stockAlertGrants([STOCK_ALERT_MANAGE],caps),{canRead:false,canManage:true});
  assert.deepEqual(stockAlertGrants([STOCK_ALERT_READ],caps),{canRead:true,canManage:false});
  assert(!stockAlertCapabilitySchema.safeParse({...caps,totalAlerts:0}).success);
});
test('queue equality is low stock and manage-only receipts contain no item labels or quantity',()=>{
  const low={itemId:id,code:'EXAMPLE-1',label:'Synthetic example',unitLabel:'boxes',quantity:0,threshold:0};
  assert(stockLowRow.safeParse(low).success);
  assert(!stockLowRow.safeParse({...low,quantity:1}).success);
  assert(!stockLowRow.safeParse({...low,unitLabel:'boxes\u0000'}).success);
  assert(stockThresholdReceipt.safeParse({itemId:id,threshold:null,revision:0}).success);
  assert(!stockThresholdReceipt.safeParse({itemId:id,threshold:0,revision:0}).success);
  assert(!stockThresholdReceipt.safeParse({itemId:id,threshold:0,revision:2,quantity:8}).success);
});
test('zero and explicit null differ, and cutoff/revision are strict bounded integers',()=>{
  assert.equal(stockThresholdInput.parse({mode:'set',value:'0'}),0);
  assert.equal(stockThresholdInput.parse({mode:'disable'}),null);
  assert.equal(stockThresholdInput.parse({mode:'set',value:'1000000000'}),1_000_000_000);
  for(const value of ['','01','-1','1.0','0e0',' 1','1000000001'])assert(!stockThresholdInput.safeParse({mode:'set',value}).success);
  assert(!stockThresholdInstruction.safeParse({threshold:0,expectedRevision:Number.MAX_SAFE_INTEGER}).success);
  assert(!stockAlertQuery.safeParse({item:id,after:school}).success);
  assert.equal(stockAlertPath(school,id),'/workspace/'+school+'/stock-alerts/'+id);
});
