import { test } from 'node:test';
import assert from 'node:assert/strict';
import { checkManagedForm, managedFormSchema, publicationInputSchema } from '../lib/managed-admission-form-contracts.ts';

const fields = { pipelineId: '2bdcd10a-e69a-4f52-8987-fb5f4d91e211', formKey: 'fixture-intake', title: 'Fixture Intake', guidance: '', questions: [] };
const question = { key: 'grade', label: 'Grade', required: true, options: ['First', 'Second'] };

test('form definition accepts zero questions, bounds options and rejects duplicate keys or trimmed choices', () => {
  assert.ok(checkManagedForm(fields).value);
  assert.ok(checkManagedForm({ ...fields, questions: [question] }).value);
  assert.ok(checkManagedForm({ ...fields, questions: [question, question] }).errors);
  assert.ok(checkManagedForm({ ...fields, questions: [{ ...question, options: ['First', ' First '] }] }).errors);
  assert.ok(checkManagedForm({ ...fields, questions: [{ ...question, options: ['First'] }] }).errors);
  assert.ok(checkManagedForm({ ...fields, questions: Array.from({ length: 9 }, (_, i) => ({ ...question, key: 'grade-' + i })) }).errors);
  assert.equal(Object.hasOwn(managedFormSchema.parse({ ...fields, id: fields.pipelineId, enabled: false, revision: 0, applicantName: 'drop' }), 'applicantName'), false);
  assert.deepEqual(publicationInputSchema.parse({ enabled: false, expectedRevision: '0' }), { enabled: false, expectedRevision: 0 });
  assert.equal(publicationInputSchema.safeParse({ enabled: false, expectedRevision: '9007199254740991' }).success, false);
});
