import assert from 'node:assert/strict';
import {test} from 'node:test';
import {activityDateInRange,activityDayResult,activityPath} from '../lib/class-activity-contracts.ts';

const schoolId='cab10000-0000-4000-8000-000000000001',yearId='cab10000-0000-4000-8000-000000000002';
const classId='cab10000-0000-4000-8000-000000000003';
test('exact class activity supports only bounded civil days and identifiers',()=>{
  const start='2024-02-01',end='2024-03-01',valid='2024-02-29';
  assert.equal(activityDateInRange(valid,start,end),valid);
  for(const invalid of ['2024-02-30','2024-01-31','2024-03-02',[valid],valid+'T00:00:00Z'])
    assert.equal(activityDateInRange(invalid,start,end),null);
  assert.equal(activityPath({schoolId,yearId,classId},valid),
    '/workspace/'+schoolId+'/my-classes/activity-log?year='+yearId+'&class='+classId+'&date='+valid);
  assert.throws(()=>activityPath({schoolId,yearId,classId:'other'}));
});
test('only complete ordered recognized categories can be displayed',()=>{
  const good={day:'2025-01-01',timezone:'Asia/Kolkata',categories:['ART','MUSIC']};
  assert.ok(activityDayResult.safeParse(good).success);
  for(const invalid of [{...good,child:'no'},{...good,categories:['ART','ART']},
    {...good,categories:['MUSIC','ART']},{...good,categories:['ATTENDANCE']}])
    assert.equal(activityDayResult.safeParse(invalid).success,false);
});
