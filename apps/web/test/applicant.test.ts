import { test } from 'node:test';
import assert from 'node:assert/strict';
import { applicationSchema, formRoute, publicFormSchema, receiptSchema } from '../lib/applicant-contracts.ts';

test('public application route and private receipt accept only the expected contract', () => {
  assert.equal(formRoute.safeParse({slug:'cedar-school',formKey:'grade-five'}).success,true);
  assert.equal(formRoute.safeParse({slug:'//example.test',formKey:'grade-five'}).success,false);
  assert.equal(formRoute.safeParse({slug:'cedar-school',formKey:'../private'}).success,false);
  assert.equal(applicationSchema.safeParse({applicantName:'Test',answers:{'q:unknown':'hello'}}).success,false);
  assert.equal(publicFormSchema.safeParse({formKey:'grade-five',title:'Summer admissions',guidance:'',questions:[]}).success,true);
  assert.equal(receiptSchema.safeParse({reference:'APP-'+'A'.repeat(32),outcome:'OPEN',submittedAt:'2026-01-01T00:00:00Z'}).success,true);
  assert.equal(receiptSchema.safeParse({reference:'APP-'+'A'.repeat(32),outcome:'ENROLLED',submittedAt:'2026-01-01T00:00:00Z'}).success,false);
});
