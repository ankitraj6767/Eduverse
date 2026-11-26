import { test } from 'node:test';
import assert from 'node:assert/strict';
import { MAX_ROLE_PERMISSIONS, ROLE_MANAGE_PERMISSION as manage, createRoleSchema, reviseRoleSchema } from '../lib/contracts.ts';
import { canEditRole, catalogAllowsPermissions, groupRoleCapabilities, roleCapabilitiesSchema } from '../lib/role-capabilities.ts';

const feesRead = { key: 'fees.read', groupName: 'Fees', label: 'View school fees and invoices' };
const feesIssue = { key: 'fees.issue', groupName: 'Fees', label: 'Prepare and issue school fee invoices' };
const studentRead = { key: 'students.read', groupName: 'Students and families', label: 'View school student records' };

test('tenant catalog controls grantable permissions and groups options by API metadata', () => {
  const catalog = roleCapabilitiesSchema.parse([feesRead, studentRead, feesIssue]);
  assert.deepEqual(groupRoleCapabilities(catalog), [['Fees', [feesRead, feesIssue]], ['Students and families', [studentRead]]]);
  assert.equal(catalogAllowsPermissions(catalog, ['fees.read', 'fees.issue']), true);
  assert.equal(catalogAllowsPermissions(catalog, ['fees.read', 'fees.read']), false);
  assert.equal(catalogAllowsPermissions(catalog, ['admissions.configure']), false);
  assert.equal(catalogAllowsPermissions([], ['fees.read']), false);
  assert.equal(catalogAllowsPermissions([], []), true);
  assert.equal(catalogAllowsPermissions([{ ...feesRead, key: manage }], [manage]), false);
  assert.equal(roleCapabilitiesSchema.safeParse([feesRead, feesRead]).success, false);
  assert.equal(roleCapabilitiesSchema.safeParse([{ ...feesRead, key: manage }]).success, false);
  assert.equal(roleCapabilitiesSchema.safeParse([{ ...feesRead, groupName: ' ' }]).success, false);
});

test('role writes respect the 32-permission limit and reject reserved keys, duplicates and invalid revision', () => {
  const keys = Array.from({ length: MAX_ROLE_PERMISSIONS + 1 }, (_, index) => 'future.key-' + index);
  assert.equal(createRoleSchema.safeParse({ label: 'New role', permissions: keys.slice(0, MAX_ROLE_PERMISSIONS) }).success, true);
  assert.equal(createRoleSchema.safeParse({ label: 'New role', permissions: keys }).success, false);
  assert.equal(createRoleSchema.safeParse({ label: 'New role', permissions: [manage] }).success, false);
  assert.equal(createRoleSchema.safeParse({ label: 'New role', permissions: ['fees.read', 'fees.read'] }).success, false);
  assert.equal(createRoleSchema.safeParse({ label: 'New role', permissions: ['\tfees.read'] }).success, false);
  assert.equal(reviseRoleSchema.parse({ label: ' New role ', permissions: ['fees.read'], expectedRevision: '1' }).expectedRevision, 1);
  assert.equal(reviseRoleSchema.safeParse({ label: 'New role', permissions: [], expectedRevision: '9007199254740991' }).success, false);
});

test('edits are forbidden for protected, hidden and not-delegable existing permissions', () => {
  assert.equal(canEditRole([manage, 'fees.read'], [feesRead], ['fees.read']), true);
  assert.equal(canEditRole([manage, 'fees.read'], [feesRead], ['fees.read', 'attendance.read']), false);
  assert.equal(canEditRole([manage, 'fees.read', 'fees.issue'], [feesRead], ['fees.issue']), false);
  assert.equal(canEditRole([manage, 'fees.read'], [feesRead], [manage]), false);
  assert.equal(canEditRole(['fees.read'], [feesRead], []), false);
});
