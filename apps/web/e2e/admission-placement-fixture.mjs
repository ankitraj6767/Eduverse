import { randomUUID } from 'node:crypto';

// Only the ordinary disposable fixture consumes this selector. No signer, cookie, or session is minted here.
const placementCookieName = 'fixture-enrolled-placement';
export const placementCookie = placementCookieName + '=enabled';
export const placementHealth = '/health/enrolled-placement';
export const placementControl = 'x-eduverse-synthetic-enrolled-placement';
const id = (n) => '9de6005c-7acc-4711-bd10-' + String(n).padStart(12, '0');
export const ids = Object.freeze({ school: id(1), foreign: id(2), caseId: id(3), pipeline: id(4),
  student: id(5), year: id(6), original: id(7), other: id(8), term: id(9), exam: id(10), report: id(12), unlinked: id(13) });
export const labels = Object.freeze({ name: 'Synthetic Enrolled Placement Learner', number: 'FIX-PLACED-1',
  year: 'Fixture enrollment school year', original: 'Fixture enrolled original class', other: 'Fixture enrolled other class' });

const memberships = [
  { id: ids.school, slug: 'fixture-enrolled-placement', displayName: 'Fictional Enrolled Placement School',
    permissions: ['admissions.read', 'academics.read', 'academics.manage', 'students.read', 'attendance.read'] },
  { id: ids.foreign, slug: 'fixture-other-placement', displayName: 'Fictional Other Placement School',
    permissions: ['academics.read', 'academics.manage', 'students.read'] },
];
const base = '/api/v1/schools/', school = base + ids.school, foreign = base + ids.foreign;
const admission = school + '/admission-cases/' + ids.caseId, academics = school + '/academic-years';
const studentRoute = school + '/students/' + ids.student;
const classes = [
  { id: ids.original, yearId: ids.year, label: labels.original, section: 'A' },
  { id: ids.other, yearId: ids.year, label: labels.other, section: 'B' },
];
const student = { id: ids.student, displayName: labels.name, studentNumber: labels.number, revision: 0 };
const receipt = { caseId: ids.caseId, studentId: ids.student, studentNumber: labels.number, enrolledAt: '2026-11-27T09:02:00Z' };
const placement = { yearId: ids.year, classId: ids.original, classLabel: labels.original, section: 'A' };
export const reportTerm = 'Fixture released-exam report term';
const template = {id:id(11), key:'synthetic-admitted-exam', label:'Synthetic exam report', version:1,
  sections:[{kind:'EXAM_RESULTS',heading:'Captured exam results'}]};
const reportPath = academics + '/' + ids.year + '/terms/' + ids.term + '/students/' + ids.student + '/report-card';
const reportRoster = academics + '/' + ids.year + '/terms/' + ids.term + '/classes/' + ids.original + '/report-card-roster';
const cohort = {cursor:ids.term+'~'+ids.original, yearId:ids.year, yearLabel:labels.year, termId:ids.term,
  termLabel:reportTerm, classId:ids.original, classLabel:labels.original, section:'A'};
const reportContext = {studentName:student.displayName, termLabel:reportTerm, classId:ids.original,
  classLabel:labels.original, section:'A', startsOn:'2026-06-01', endsOn:'2026-12-31'};
const reportDraft = {id:ids.report, templateId:template.id, cardRevision:1, version:1, content:{
  studentName:student.displayName, termLabel:reportTerm, classLabel:labels.original, section:'A', templateLabel:template.label,
  sections:template.sections, exams:[{examId:ids.exam,markVersion:1,examTitle:'Synthetic original-class mathematics',
    subjectLabel:'Mathematics',status:'SCORED',points:82.5,maximumPoints:100}], attendance:[],
  teacherRemarks:null, principalRemarks:null,
}};
export const attendanceDate = '2026-11-27';
export const attendanceCursor = 'AT-024';
const attendanceRows = Array.from({ length: 24 }, (_, index) => ({
  studentId: id(100 + index), displayName: 'Synthetic other attendance learner ' + (index + 1),
  studentNumber: 'AT-' + String(index + 1).padStart(3, '0'), status: null, revision: null,
})).concat([{ studentId: student.id, displayName: student.displayName, studentNumber: student.studentNumber,
  status: 'PRESENT', revision: 1 }]);
const initial = () => ({ enrollment: 0, student: 0, placement: 0, roster: 0, scopedAttempts: 0, writesAttempted: 0,
  attendanceReads: [], reportReads: 0, reportWrites: [], reportCohorts: 0, reportContexts: 0,
  linkedReportReads: [], linkedPdfReads: [], linkedPdfAttempts: 0 });

export function createAdmissionPlacementFixture({ familyToken, reportPdf }) {
  let token, active = false, member = false, ambiguousScope = false, counts = initial();
  let reportEnabled = false, reportReleased = false, contradictoryRead = false, linkedReport = false;
  let placementEnvelope = 'recorded';
  let enrollmentScenario = false, enrollmentRecorded = false, contradictoryEnrollment = false;
  const linkedList = school + '/my-report-cards/children/' + ids.student;
  const linkedReportRead = academics + '/' + ids.year + '/terms/' + ids.term + '/my-report-card/children/' + ids.student;
  const exactAttendance = attendanceRows.find(row => row.studentId === receipt.studentId);
  const draft = () => !linkedReport ? reportDraft : {...reportDraft,content:{...reportDraft.content,
    sections:[...reportDraft.content.sections,{kind:'ATTENDANCE_SUMMARY',heading:'Captured attendance'}],
    attendance:exactAttendance?.status ? [{status:exactAttendance.status,recordedDays:1}] : [],
  }};
  return {
    selected(request) {
      const candidates = (request.headers.cookie ?? '').split(';').map((entry) => entry.trim()).filter((entry) =>
        entry.split('=', 1)[0].trim() === placementCookieName);
      if (candidates.length === 0) return false;
      return candidates.length === 1 && candidates[0] === placementCookie ? true : null;
    },
    identity: () => active ? { subject: 'synthetic-enrolled-placement-reader', token } : null,
    async route(path, request, response, read, json) {
      const target = path.pathname;
      const controlled = target === placementHealth;
      const trusted = token !== undefined && request.headers.authorization === 'Bearer ' + token;
      const inSchool = target === school || target.startsWith(school + '/');
      const inForeign = target === foreign || target.startsWith(foreign + '/');
      const familyBearer = linkedReport && active ? familyToken() : undefined;
      const linked = familyBearer !== undefined && request.headers.authorization === 'Bearer ' + familyBearer;
      if (!controlled && !trusted && !inSchool && !inForeign && !(linked && target === '/api/v1/me/schools')) return false;
      response.setHeader('Cache-Control', 'no-store');
      if (controlled) {
        if (request.headers[placementControl] !== '1') { json(404, {}); return true; }
        if (request.method === 'GET') {
          json(active ? 200 : 404, active ? counts : {});
          return true;
        }
        if (request.method !== 'POST') { json(405, {}); return true; }
        if (!/^[1-9][0-9]?$/.test(request.headers['content-length'] ?? '')) { json(400, {}); return true; }
        let change;
        try { change = JSON.parse(await read(request)); } catch { json(400, {}); return true; }
        if (!change || typeof change !== 'object' || Object.keys(change).length !== 1 ||
            !['start', 'start-report', 'start-linked-report', 'report-exact', 'revoke', 'restore', 'ambiguous', 'clear-scope', 'placement-partial', 'placement-empty', 'placement-recorded', 'placement-outage', 'placement-denied', 'start-enrollment-uncertain', 'enrollment-mismatch',
              'enrollment-exact', 'finish'].includes(change.action)) { json(400, {}); return true; }
        if (['start', 'start-report', 'start-linked-report', 'start-enrollment-uncertain'].includes(change.action)) {
          if (active) { json(409, {}); return true; }
          token = randomUUID(); counts = initial(); active = true; member = true; ambiguousScope = false;
          enrollmentScenario = change.action === 'start-enrollment-uncertain';
          enrollmentRecorded = false; contradictoryEnrollment = false;
          if (enrollmentScenario) counts.enrollmentWrites = [];
          placementEnvelope = enrollmentScenario ? 'empty' : 'recorded';
          linkedReport = change.action === 'start-linked-report';
          reportEnabled = change.action === 'start-report' || linkedReport;
          reportReleased = false; contradictoryRead = reportEnabled;
        } else {
          if (!active) { json(404, {}); return true; }
          if (change.action === 'enrollment-mismatch' || change.action === 'enrollment-exact') {
            if (!enrollmentScenario || !enrollmentRecorded) { json(404, {}); return true; }
            contradictoryEnrollment = change.action === 'enrollment-mismatch';
          }
          if (change.action === 'revoke') member = false;
          if (change.action === 'restore') member = true;
          if (change.action === 'ambiguous') ambiguousScope = true;
          if (change.action === 'clear-scope') ambiguousScope = false;
          if (change.action === 'placement-partial') placementEnvelope = 'partial';
          if (change.action === 'placement-empty') placementEnvelope = 'empty';
          if (change.action === 'placement-recorded') placementEnvelope = 'recorded';
          if (change.action === 'placement-outage') placementEnvelope = 'outage';
          if (change.action === 'placement-denied') placementEnvelope = 'denied';
          if (change.action === 'report-exact' && reportEnabled) contradictoryRead = false;
          if (change.action === 'finish') { active = false; member = false; }
        }
        json(200, {});
        return true;
      }
      // Reuse the ordinary already-authenticated family test bearer, scoped
      // only within this active case fixture; no identity issuer changes.
      if (linked) {
        if (request.method !== 'GET') { json(405, {}); return true; }
        if (target === '/api/v1/me/schools') {
          json(200, [{...memberships[0],permissions:[]}]); return true;
        }
        if (target === school + '/my-children') {
          json(200, (path.searchParams.get('after') ?? '') >= ids.student ? [] :
            [{studentId:ids.student,displayName:labels.name}]);
          return true;
        }
        if (target === linkedList) {
          const visible = reportReleased && (path.searchParams.get('after') ?? '') < reportDraft.id;
          json(200, visible ? [{cursor:reportDraft.id,yearId:ids.year,termId:ids.term,
            termLabel:reportTerm,templateLabel:template.label,version:reportDraft.version}] : []);
          return true;
        }
        const exact = request.headersDistinct['x-eduverse-report-cursor']?.length === 1 &&
          request.headersDistinct['x-eduverse-report-cursor'][0] === reportDraft.id &&
          request.headersDistinct['x-eduverse-report-version']?.length === 1 &&
          request.headersDistinct['x-eduverse-report-version'][0] === String(reportDraft.version);
        const selection = {child:ids.student,cursor:reportDraft.id,version:reportDraft.version};
        if (reportReleased && exact && target === linkedReportRead + '/exact' && !path.search) {
          counts.linkedReportReads.push(selection);
          const {content} = draft();
          json(200, {...content,version:reportDraft.version,
            exams:content.exams.map(({examId:_exam,markVersion:_markVersion,...exam})=>exam)});
          return true;
        }
        if (target.startsWith(academics + '/') && target.includes('/my-report-card/') && target.endsWith('/pdf'))
          counts.linkedPdfAttempts++;
        if (reportReleased && exact && target === linkedReportRead + '/pdf' &&
            path.search === '?version=1' && request.headers.accept === 'application/pdf') {
          counts.linkedPdfReads.push(selection);
          const body = reportPdf();
          response.writeHead(200, {'Content-Type':'application/pdf','Content-Length':body.length,
            'Cache-Control':'no-store','X-Eduverse-Report-Selection':'exact-v1'});
          response.end(body); return true;
        }
        json(404, {}); return true;
      }
      if (!trusted || !active) { json(401, {}); return true; }
      if (inSchool || inForeign) counts.scopedAttempts++;
      if (request.method !== 'GET') {
        counts.writesAttempted++;
        if (enrollmentScenario && request.method === 'PUT' && target === admission + '/enrollment' && !path.search && member) {
          if (enrollmentRecorded) { json(409, {}); return true; }
          let input;
          try { input = JSON.parse(await read(request)); } catch { json(400, {}); return true; }
          if (!input || Object.keys(input).length !== 2 || input.expectedRevision !== 1 || input.studentNumber !== labels.number) {
            json(409, {}); return true;
          }
          counts.enrollmentWrites.push({ expectedRevision: input.expectedRevision, studentNumber: input.studentNumber });
          enrollmentRecorded = true;
          json(503, {}); // Commit exactly once, but do not acknowledge the synthetic enrollment.
          return true;
        }
        if (request.method !== 'PUT' || !member || !reportEnabled || target !== reportPath+'/review') { json(405, {}); return true; }
        let input;
        try { input=JSON.parse(await read(request)); } catch { json(400, {}); return true; }
        counts.reportWrites.push(input);
        if (reportReleased || input.action!=='RELEASE' || input.version!==1 ||
            input.expectedReviewRevision!==3 || Object.keys(input).length!==3) { json(409, {}); return true; }
        reportReleased=true;
        json(503, {}); // Store the exact release but make the write acknowledgment uncertain.
        return true;
      }
      if (target === '/api/v1/me/schools') {
        json(200, !member ? memberships.slice(1) : reportEnabled
          ? [{...memberships[0],permissions:[...memberships[0].permissions,'reports.cards.draft','reports.cards.publish']},memberships[1]]
          : enrollmentScenario
            ? [{...memberships[0],permissions:[...memberships[0].permissions,'admissions.enroll','students.create']},memberships[1]]
            : memberships);
        return true;
      }
      if (inForeign || !inSchool || !member) { json(404, {}); return true; }
      if (reportEnabled && target === school+'/report-card-cohorts') { counts.reportCohorts++; json(200, [cohort]); }
      else if (reportEnabled && target === reportRoster) json(200, [{studentId:ids.student,studentName:student.displayName}]);
      else if (reportEnabled && target === reportPath+'/context') { counts.reportContexts++; json(200, reportContext); }
      else if (reportEnabled && target === reportPath) json(200, draft());
      else if (reportEnabled && target === school+'/report-card-templates') json(200, [template]);
      else if (reportEnabled && target === school+'/report-card-templates/'+template.id) json(200, template);
      else if (reportEnabled && target === reportPath+'/review') {
        counts.reportReads++;
        const snapshot=draft();
        const current=reportReleased && contradictoryRead ? {...snapshot,content:{...snapshot.content,
          exams:[{...snapshot.content.exams[0], points:73}]}} : snapshot;
        json(200, {current,review:{reviewRevision:reportReleased?4:3,approvedVersion:1,releasedVersion:reportReleased?1:null}});
      }
      else if (target === admission) json(200, { id: ids.caseId, pipelineId: ids.pipeline, reference: 'FIX-ADMITTED-1',
        applicantName: labels.name, stageKey: 'approved', stageLabel: 'Approved', outcome: 'ADMITTED', revision: 1 });
      else if (target === school + '/admission-pipelines/' + ids.pipeline) json(200, {
        id: ids.pipeline, label: 'Fixture placement intake', createdAt: '2026-11-26T08:00:00Z',
        stages: [{ key: 'intake', label: 'Intake', entryPoint: true, outcome: 'OPEN' },
          { key: 'approved', label: 'Approved', entryPoint: false, outcome: 'ADMITTED' }],
        transitions: [{ fromStage: 'intake', toStage: 'approved' }],
      });
      else if (target === admission + '/history') json(200, [
        { revision: 0, previousStage: null, nextStage: 'intake', occurredAt: '2026-11-27T09:00:00Z' },
        { revision: 1, previousStage: 'intake', nextStage: 'approved', occurredAt: '2026-11-27T09:01:00Z' },
      ].filter(({ revision }) => revision > Number(path.searchParams.get('after') ?? '-1')));
      else if (target === admission + '/enrollment') {
        counts.enrollment++;
        if (path.search) { json(404, {}); return true; }
        response.setHeader('X-Eduverse-Enrollment-Scope','current-v1');
        if (enrollmentScenario && !enrollmentRecorded) {
          response.writeHead(404,{'Content-Type':'application/problem+json','Cache-Control':'no-store'});
          response.end(JSON.stringify({type:'about:blank',title:'Not Found',status:404,instance:admission+'/enrollment'}));
        } else json(200, contradictoryEnrollment ? {...receipt,studentNumber:'FIX-CONTRADICTORY-OTHER'} : receipt);
      }
      else if (target === studentRoute) {
        counts.student++;
        if (enrollmentScenario && !enrollmentRecorded) json(404, {});
        else json(200, student);
      }
      else if (target === studentRoute + '/placements') {
        counts.placement++;
        // Read-only synthetic views; this never simulates recording a new placement.
        if (placementEnvelope === 'outage') json(503, {});
        else if (placementEnvelope === 'denied') json(403, {});
        else {
          if (placementEnvelope === 'partial') response.setHeader('Content-Range', 'items 0-0/2');
          json(placementEnvelope === 'partial' ? 206 : 200, placementEnvelope === 'empty' ? [] : [placement]);
        }
      }
      else if (target === academics) json(200, [{ id: ids.year, label: labels.year, startsOn: '2026-06-01', endsOn: '2027-05-31' }]);
      else if (target === academics + '/' + ids.year + '/classes') json(200, ambiguousScope
        ? [...classes, { ...classes[0], id: ids.original.toUpperCase(), label: 'Synthetic conflicting attendance scope' }]
        : classes);
      else if (target === academics + '/' + ids.year + '/classes/' + ids.original + '/attendance/' + attendanceDate + '/roster') {
        const after = path.searchParams.get('after') ?? '';
        const limit = path.searchParams.get('limit');
        counts.attendanceReads.push({ date: attendanceDate, after, limit });
        if (limit !== '25' || (after !== '' && after !== attendanceCursor)) json(400, {});
        else json(200, attendanceRows.filter((row) => row.studentNumber > after));
      }
      else if ([ids.original, ids.other].some((cls) => target === academics + '/' + ids.year + '/classes/' + cls + '/students')) {
        counts.roster++;
        json(200, placementEnvelope !== 'empty' && target.endsWith('/' + ids.original + '/students') &&
          student.studentNumber > (path.searchParams.get('after') ?? '') ? [student] : []);
      } else json(404, {});
      return true;
    },
  };
}
