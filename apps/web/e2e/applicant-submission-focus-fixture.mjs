// Ordinary browser test only: isolated synthetic applicant and form.
export function createApplicantSubmissionFocusFixture() {
  const base = '/api/v1/public/schools/synthetic-submission-focus/admission-forms/synthetic-cycle';
  const receipt = {
    reference: 'APP-1234567890ABCDEF1234567890ABCDEF',
    outcome: 'OPEN',
    submittedAt: '2026-11-27T08:15:00Z',
  };
  const choiceForm = 'synthetic-choice-labels';
  const choiceBase = base.slice(0, -'synthetic-cycle'.length) + choiceForm;
  const choiceOptions = ['Grade  5', 'Grade 6 & 7'];
  const choiceQuestions = ['first-choice', 'second-choice'].map((key) => ({
    key, label: 'Preferred grade', required: true, options: choiceOptions,
  }));
  let enabled = false, attempts = 0, committed = false;
  let choiceAttempts = 0, storedChoices = null;
  return {
    health(request, json) {
      if (request.method === 'PUT' || request.method === 'DELETE') {
        enabled = request.method === 'PUT';
        attempts = 0;
        committed = false;
        choiceAttempts = 0;
        storedChoices = null;
      } else if (request.method !== 'GET') {
        return json(405, {});
      }
      if (new URL(request.url, 'http://fixture.invalid').searchParams.get('form') === choiceForm) {
        return json(200, { attempts: choiceAttempts, answers: storedChoices });
      }
      return json(200, { attempts, committed });
    },
    async handle({ path, request, json, read, accessToken }) {
      if ([choiceBase, choiceBase + '/applications', choiceBase + '/my-application'].includes(path.pathname)) {
        if (!enabled) json(404, {});
        else if (path.pathname === choiceBase && request.method === 'GET') {
          json(200, { formKey: choiceForm, title: 'Synthetic applicant choices form', guidance: 'Test form.', questions: choiceQuestions });
        } else if (request.headers.authorization !== 'Bearer ' + accessToken) json(404, {});
        else if (path.pathname === choiceBase + '/my-application' && request.method === 'GET') {
          if (storedChoices) json(200, receipt);
          else json(404, {});
        } else if (path.pathname === choiceBase + '/applications' && request.method === 'POST') {
          choiceAttempts++;
          const { applicantName, answers } = JSON.parse(await read(request));
          if (storedChoices) json(409, {});
          else if (applicantName !== 'Synthetic Choice Applicant' || !answers || Object.keys(answers).length !== choiceQuestions.length ||
                   !choiceQuestions.every(({ key }) => choiceOptions.includes(answers[key]))) json(400, {});
          else {
            storedChoices = { ...answers };
            json(200, receipt);
          }
        } else json(405, {});
        return true;
      }
      if (![base, base + '/applications', base + '/my-application'].includes(path.pathname)) return false;
      const method = request.method;
      if (!enabled) json(404, {});
      else if (path.pathname === base && method === 'GET') {
        json(200, { formKey: 'synthetic-cycle', title: 'Synthetic applicant focus form', guidance: 'Test form.', questions: [] });
      } else if (request.headers.authorization !== 'Bearer ' + accessToken) json(404, {});
      else if (path.pathname === base + '/my-application' && method === 'GET') {
        if (committed) json(200, receipt);
        else json(404, {});
      } else if (path.pathname === base + '/applications' && method === 'POST') {
        attempts++;
        const input = JSON.parse(await read(request));
        if (input.applicantName !== 'Synthetic Focus Applicant' || !input.answers || Object.keys(input.answers).length) {
          json(400, {});
        } else {
          committed = true;
          // Loss of confirmation after an upstream commit, with read-back still available.
          json(503, {});
        }
      } else json(405, {});
      return true;
    },
  };
}
