import assert from 'node:assert/strict';
import { test } from 'node:test';
import { currentStockReadAuthority, readWithStockAuthority } from '../lib/stock-read-authority.ts';

function fixture() {
  let token: string | null = 'original';
  let members = [{ id: 'selected' }, { id: 'peer' }];
  let capability = { canRead: true, canManage: false };
  let membershipReads = 0, capabilityReads = 0, dataReads = 0;
  const source = {
    sessionToken: async () => token,
    memberships: async () => { membershipReads++; return members; },
    capability: async () => { capabilityReads++; return capability; },
  };
  const current = () => currentStockReadAuthority('original', 'selected', source);
  const requireCurrent = async () => {
    const value = await current();
    if (!value) throw Error('denied');
    return value;
  };
  return {
    source, current, requireCurrent,
    changeToken(value: string | null) { token = value; },
    changeMembers(value: { id: string }[]) { members = value; },
    changeCapability(value: typeof capability) { capability = value; },
    counts() { return [membershipReads, capabilityReads, dataReads]; },
    read<T>(body: T, during: () => void = () => {}) {
      return readWithStockAuthority(requireCurrent, async () => { dataReads++; during(); return body; });
    },
  };
}

test('normal stock reads use the existing server capability and reprove empty and exact private bodies', async () => {
  const f = fixture();
  assert.deepEqual(await f.read([]), []);
  assert.deepEqual(await f.read({ id: 'exact', privateLabel: 'synthetic canary' }), { id: 'exact', privateLabel: 'synthetic canary' });
  assert.deepEqual(f.counts(), [8, 4, 2]);
});

test('denied or duplicate current school membership prevents capability or private read', async () => {
  for (const members of [[{ id: 'peer' }], [{ id: 'selected' }, { id: 'selected' }]]) {
    const f = fixture();
    f.changeMembers(members);
    await assert.rejects(f.read([]), /denied/);
    assert.deepEqual(f.counts(), [1, 0, 0]);
  }
});

test('manage-only capability never requests a normal private stock body', async () => {
  const f = fixture();
  f.changeCapability({ canRead: false, canManage: true });
  await assert.rejects(f.read([]), /denied/);
  assert.deepEqual(f.counts(), [1, 1, 0]);
});

test('late revoked capability denies private row, empty and undefined fallback alike', async () => {
  for (const body of [{ privateLabel: 'synthetic canary' }, [], undefined]) {
    const f = fixture();
    await assert.rejects(f.read(body, () => f.changeCapability({ canRead: false, canManage: false })), /denied/);
    assert.deepEqual(f.counts(), [3, 2, 1]);
  }
});

test('late membership removal and bearer replacement deny completed original body without retry', async () => {
  const member = fixture();
  await assert.rejects(member.read({ privateLabel: 'synthetic canary' }, () => member.changeMembers([{ id: 'peer' }])), /denied/);
  assert.deepEqual(member.counts(), [3, 1, 1]);
  const bearer = fixture();
  await assert.rejects(bearer.read(null, () => bearer.changeToken('replacement')), /denied/);
  assert.deepEqual(bearer.counts(), [2, 1, 1]);
});

test('bearer change during exact membership or capability proof cannot deliver an authority result', async () => {
  const member = fixture();
  member.source.memberships = async () => { member.changeToken('replacement'); return [{ id: 'selected' }]; };
  assert.equal(await member.current(), null);
  assert.deepEqual(member.counts(), [0, 0, 0]);
  const cap = fixture();
  cap.source.capability = async () => { cap.changeToken('replacement'); return { canRead: true, canManage: true }; };
  assert.equal(await cap.current(), null);
  assert.deepEqual(cap.counts(), [1, 0, 0]);
});

test('an unavailable original private result is reproved before a fallback or error escapes', async () => {
  const f = fixture();
  await assert.rejects(readWithStockAuthority(f.requireCurrent, async () => {
    f.changeToken(null);
    throw Error('private response error');
  }), /denied/);
  assert.deepEqual(f.counts(), [2, 1, 0]);
  const valid = fixture();
  await assert.rejects(readWithStockAuthority(valid.requireCurrent, async () => {
    throw Error('transport unavailable');
  }), /transport unavailable/);
  assert.deepEqual(valid.counts(), [4, 2, 0]);
});

test('membership removed while decoding a still-positive capability is denied before private delivery', async () => {
  const f = fixture();
  f.source.capability = async () => { f.changeMembers([{ id: 'peer' }]); return { canRead: true, canManage: false }; };
  await assert.rejects(f.read({ privateLabel: 'synthetic canary' }), /denied/);
  assert.deepEqual(f.counts(), [2, 0, 0]);
  const late = fixture();
  let caps = 0;
  late.source.capability = async () => {
    if (++caps === 2) late.changeMembers([{ id: 'peer' }]);
    return { canRead: true, canManage: false };
  };
  await assert.rejects(late.read([]), /denied/);
  assert.deepEqual(late.counts(), [4, 0, 1]);
});
