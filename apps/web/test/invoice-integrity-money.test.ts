import assert from 'node:assert/strict';
import test from 'node:test';
import {formatInvoiceIntegrityAmount} from '../lib/invoice-integrity-money.ts';

test('invoice diagnostic decimal representation is exact at supported precision',()=>{
  assert.equal(formatInvoiceIntegrityAmount('900719925474099312345678',2,'INR'),'INR 9,007,199,254,740,993,123,456.78');
  assert.equal(formatInvoiceIntegrityAmount('9007199254740993',0,'JPY'),'JPY 9,007,199,254,740,993');
  assert.equal(formatInvoiceIntegrityAmount('29',3,'KWD'),'KWD 0.029');
  assert.equal(formatInvoiceIntegrityAmount('0',2,'INR'),'INR 0.00');
});
test('missing, malformed, noncanonical and unsupported precision cannot be displayed',()=>{
  for(const raw of [null,undefined,42n,42,'+1','0001','-0','-01',' 42','42 ','-29','1.25','5e12','-','1,200','1'.repeat(37)]){
    assert.equal(formatInvoiceIntegrityAmount(raw,2,'INR'),null);
  }
  assert.equal(formatInvoiceIntegrityAmount('42',4,'INR'),null);
  assert.equal(formatInvoiceIntegrityAmount('42','2','INR'),null);
  assert.equal(formatInvoiceIntegrityAmount('42',2,'inr'),null);
});
