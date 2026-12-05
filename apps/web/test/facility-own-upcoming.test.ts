import { strict as assert } from 'node:assert';
import { test } from 'node:test';
import { ownUpcomingPath, readOwnUpcomingPrivateJson, validOwnUpcomingWindow, verifiedOwnUpcoming }
  from '../lib/facility-own-upcoming.ts';

const id = (tail: number) => '4b015a56-bceb-48ae-bdcd-' + String(tail).padStart(12, '0');
const zone = 'America/New_York';
const selected = { school:id(1), category:id(2), facility:id(3), from:'2027-11-07', to:'2027-11-07' };
const positive = { id:id(4), startsAt:'2027-11-07T01:45:00-04:00', endsAt:'2027-11-07T01:15:00-05:00',
  timezone:zone, state:'BOOKED', revision:0 };
const later = { ...positive, id:id(5), startsAt:'2027-11-07T01:16:00-05:00', endsAt:'2027-11-07T01:35:00-05:00' };
const envelope = (reservations: unknown[]) => ({ schoolId:selected.school, categoryId:selected.category,
  facilityId:selected.facility, from:selected.from, to:selected.to, windowTimezone:zone, reservations });
const headers = { 'content-type':'application/json;charset=UTF-8', 'cache-control':'no-store' };
const wire = (value: unknown, status = 200, extra = {}) => new Response(JSON.stringify(value), {status, headers:{ ...headers, ...extra }});

test('owner upcoming request uses exact canonical target, explicit dates and no schedule or options', () => {
  assert.equal(ownUpcomingPath(selected), '/api/v1/schools/' + id(1) + '/facilities/categories/' + id(2) +
    '/items/' + id(3) + '/reservations/mine/upcoming?from=2027-11-07&to=2027-11-07');
  assert.throws(() => ownUpcomingPath({ ...selected, category:'../wildcard' }));
  for (const [from,to] of [['2027-09-30','2027-11-07'],['2027-10-01','2027-11-01'],['2027-12-31','2027-12-31'],
    ['2027-10-02','2027-10-01'],['2027-11-07Z','2027-11-07'],['2027-11-31','2027-11-31']])
    assert.equal(validOwnUpcomingWindow('2027-10-01',from,to),false);
  assert.equal(validOwnUpcomingWindow('2027-10-01','2027-10-01','2027-10-31'),true);
});

test('only complete usable private JSON reaches the own upcoming parser', async () => {
  const expected = envelope([]);
  assert.deepEqual(await readOwnUpcomingPrivateJson(wire(expected)),expected);
  for (const result of [wire(expected,206,{'content-range':'bytes 0-10/905'}),
    wire(expected,200,{'content-range':'bytes 0-10/905'}), wire(expected,200,{'cache-control':'private'}),
    wire(expected,200,{'content-type':'text/json'}), wire(expected,202), wire(expected,422),
    wire('X'.repeat(50 * 1024)), new Response('{"truncated":',{headers})])
    assert.equal(await readOwnUpcomingPrivateJson(result),null);
});

test('verified empty differs from wrong scope, surplus fields, and broken chronology', () => {
  assert.deepEqual(verifiedOwnUpcoming(envelope([]),selected,zone)?.reservations,[]);
  assert.deepEqual(verifiedOwnUpcoming(envelope([positive,later]),selected,zone)?.reservations,[positive,later]);
  const changedZone = { ...selected, from:'2027-11-08', to:'2027-11-08' };
  const beforeMidnight = { ...positive, startsAt:'2027-11-07T23:45:00-05:00', endsAt:'2027-11-08T00:30:00-05:00' };
  assert.equal(verifiedOwnUpcoming({ ...envelope([beforeMidnight]), from:changedZone.from, to:changedZone.to,
    windowTimezone:'UTC' },changedZone,'UTC')?.reservations[0].startsAt,beforeMidnight.startsAt);
  for (const invalid of [{ ...envelope([]), facilityId:id(44) }, { ...envelope([]), from:'2027-11-08' },
    { ...envelope([]), cursor:'hidden' }, { ...envelope([]), windowTimezone:'UTC' }, envelope([later,positive]),
    envelope([positive, { ...later,id:positive.id }]), envelope([{ ...positive, owner:'never show' }]),
    envelope([{ ...positive, revision:1, state:'CANCELLED' }]), envelope([{ ...positive, endsAt:positive.startsAt }]),
    envelope([{ ...positive, startsAt:'2027-11-06T23:45:00-04:00' }]),envelope(new Array(101).fill(positive))])
    assert.equal(verifiedOwnUpcoming(invalid,selected,zone),undefined);
});
