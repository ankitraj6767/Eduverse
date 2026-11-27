import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const base = 'http://127.0.0.1:8080/api/v1/schools/';
const cedar = 'ab100000-0000-4000-8000-000000000001', willow = 'ab100000-0000-4000-8000-000000000002';
const id = (part, seq) => 'ad850000-0000-4000-800' + part + '-' + String(seq).padStart(12, '0');
const ledger = (invoice) => '/fee-invoices/' + invoice + '/recorded-payments';
const integrity = (invoice) => ledger(invoice) + '/integrity';
const familyLedger = (invoice) => '/my-fee-invoices/' + invoice + '/recorded-payments';
const [usual, draft, anomaly, empty, foreign] = [1, 2, 3, 4, 5].map(n => id(4, n));
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const canonicalMinor = /^(0|[1-9][0-9]{0,35})$/;
const knobs = ['invoiceMinor', 'scheduledThroughTodayMinor', 'grossRecordedMinor', 'reversedMinor', 'activeRecordedMinor', 'remainingMinor'];
function localDate(instant, timeZone) {
  const parts = new Intl.DateTimeFormat('en-GB', {year: 'numeric', month: '2-digit', day: '2-digit', timeZone}).formatToParts(instant);
  return ['year', 'month', 'day'].map(kind => parts.find(p => p.type === kind).value).join('-');
}
function snapshot(schoolToday, invoiceMinor, scheduledThroughTodayMinor, grossRecordedMinor, reversedMinor,
  activeRecordedMinor, remainingMinor, status, discrepancies = []) {
  return {currency: 'INR', currencyMinorDigits: 2, schoolToday, invoiceMinor, scheduledThroughTodayMinor, grossRecordedMinor,
    reversedMinor, activeRecordedMinor, remainingMinor, status, discrepancies};
}

test('signed exact issued invoice integrity reports decimal strings and never writes existing ledger evidence', {timeout: 75_000}, async () => {
  const fixture = process.env.EDUVERSE_SMOKE_INVOICE_INTEGRITY_FIXTURE;
  if (!fixture) throw new Error('Prepare the disposable signed invoice integrity fixture first.');
  const {tokens} = JSON.parse(await readFile(fixture, 'ascii'));
  const slots = {feesRead: 'registrar', recordOnly: 'reviewer', reverseOnly: 'publisher', guardian: 'guardian', learner: 'student'};
  function token(actor) {
    const raw = tokens?.[slots[actor]];
    if (typeof raw !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw)) throw new Error('Missing synthetic bearer for ' + actor);
    return raw;
  }
  const subjects = Object.keys(slots).map(actor => JSON.parse(Buffer.from(token(actor).split('.')[1], 'base64url')).sub);
  assert.equal(new Set(subjects).size, 5, 'different signer subjects');
  assert.ok(subjects.every(value => uuid.test(value)));
  const privateMarkers = [...subjects, id(1, 1), id(5, 1), id(5, 2), id(5, 3), id(6, 1),
    'QA-PRIVATE-INVOICE', 'QA-PRIVATE-RECEIPT', 'QA-LEGACY-RECEIPT', 'QA Private Reversal Note', 'Synthetic Learner'];

  async function req(actor, path, expected, school = cedar, method = 'GET') {
    const headers = new Headers();
    if (actor) headers.set('Authorization', 'Bearer ' + token(actor));
    const reply = await fetch(base + school + path, {
      method, headers, redirect: 'error', signal: AbortSignal.timeout(8_000),
    });
    const label = (actor ?? 'anonymous') + ' ' + method + ' ' + path;
    assert.ok((Array.isArray(expected) ? expected : [expected]).includes(reply.status), label + ': unexpected status ' + reply.status);
    const text = await reply.text();
    if (path.endsWith('/integrity')) {
      assert.ok(!privateMarkers.some(value => text.includes(value)), label + ': includes private receipt or person details');
      if (reply.status === 200) {
        assert.ok(reply.headers.get('cache-control')?.split(',').some(value => value.trim().toLowerCase() === 'no-store'), label + ': cache');
        const report = JSON.parse(text);
        for (const key of knobs) {
          const value = report[key];
          if (value === null && ['scheduledThroughTodayMinor', 'remainingMinor'].includes(key)) continue;
          assert.ok(typeof value === 'string' && canonicalMinor.test(value), label + ': ' + key + ' canonical decimal');
        }
        return report;
      }
    }
    return reply.status >= 400 ? null : JSON.parse(text);
  }
  const normalRoute = integrity(usual);
  await req(null, normalRoute, 401);
  for (const role of ['recordOnly', 'reverseOnly', 'guardian', 'learner']) await req(role, normalRoute, 403);
  // Positive proof that the guardian has access to the pre-existing, linked ledger,
  // not just that an unlinked user was denied the new staff-only projection.
  const linked = await req('guardian', familyLedger(usual), 200);
  assert.equal(linked.payments.length, 3);
  assert.equal(linked.balance.recordedMinor, 650000);
  await req('guardian', familyLedger(usual) + '/integrity', [403, 404]);
  await req('feesRead', integrity(draft), 404);
  await req('feesRead', integrity(id(4, 99)), 404);
  await req('feesRead', normalRoute, 404, willow);
  await req('feesRead', integrity(foreign), 404);
  await req('recordOnly', integrity(foreign), 403, willow);
  await req('feesRead', normalRoute, [403, 405], cedar, 'POST');

  const beforeCedar = Date.now();
  const normal = await req('feesRead', normalRoute, 200);
  assert.ok([localDate(beforeCedar, 'Asia/Kolkata'), localDate(Date.now(), 'Asia/Kolkata')].includes(normal.schoolToday));
  assert.deepEqual(normal, snapshot(normal.schoolToday, '1001400', '1000000', '750000', '100000', '650000', '351400',
    'PARTIALLY_RECORDED'));
  const beforeWillow = Date.now();
  const willowOnly = await req('feesRead', integrity(foreign), 200, willow);
  assert.ok([localDate(beforeWillow, 'Europe/London'), localDate(Date.now(), 'Europe/London')].includes(willowOnly.schoolToday));
  assert.deepEqual(willowOnly, snapshot(willowOnly.schoolToday, '2400', '2400', '2400', '0', '2400', '0', 'FULLY_RECORDED'));
  assert.deepEqual(await req('feesRead', integrity(empty), 200),
    snapshot(normal.schoolToday, '800', '0', '0', '0', '0', '800', 'UNRECORDED'));

  const legacy = await req('feesRead', integrity(anomaly), 200);
  assert.deepEqual(legacy, snapshot(normal.schoolToday, '500', null, '9241386435364256766', '9007199254740991',
    '9232379236109515775', null, 'NEEDS_REVIEW', ['INVALID_LINE_SEQUENCE', 'INVALID_LINE_SCHEDULE',
      'RECEIPT_EXCEEDS_INVOICE', 'ACTIVE_EXCEEDS_INVOICE']));
  assert.ok(BigInt(legacy.activeRecordedMinor) > 9223372036854775807n, 'active exceeds signed BIGINT and is still exact');
  assert.equal(BigInt(legacy.activeRecordedMinor) + BigInt(legacy.reversedMinor), BigInt(legacy.grossRecordedMinor));
  await req('guardian', integrity(anomaly), 403);

  const repeats = await Promise.all([req('feesRead', normalRoute, 200), req('feesRead', integrity(anomaly), 200),
    req('feesRead', integrity(foreign), 200, willow)]);
  assert.deepEqual(repeats, [normal, legacy, willowOnly]);
});
