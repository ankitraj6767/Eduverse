// TEST ONLY: anonymous, synthetic public website projection.
export function createPublicSchoolHomepageFixture() {
  let mode = 'published';
  let calls = [];
  const slug = 'homepage-example';
  const brand = {slug,displayName:'Homepage Example School',brandColor:'#385347',timezone:'Asia/Kolkata',locale:'en-IN'};
  const blocks = [
    {kind:'FAQ',heading:'Questions from families',entries:[{question:'When can we visit?',answer:'Visitors can request an appointment after classes.'}]},
    {kind:'ABOUT',heading:'Our learning community',body:'Practice **curiosity** every day & learn together.'},
    {kind:'ADMISSIONS',heading:'Joining this school',body:'Read the school’s application guidance.'},
  ];
  return {
    async health(request, read, json) {
      if (request.method === 'POST') {
        let input;
        try { input = JSON.parse(await read(request)); } catch { return json(400, {}); }
        if (!['published','withdrawn','closed','unlisted','failure'].includes(input.mode)) return json(400, {});
        mode = input.mode;
        calls = [];
      }
      return json(200, calls);
    },
    handle({path,request,json,orchard}) {
      const match=path.pathname.match(/^\/api\/v1\/public\/schools\/(homepage-example|orchard|summit)(?:\/(homepage|admission-forms))?$/);
      if (!match || request.method !== 'GET') return false;
      if (match[1] !== slug) {
        if (match[2] !== 'homepage') return false;
        if (match[1] === 'orchard' && !orchard.publicEnabled) { json(404,{}); return true; }
        json(200,{slug:match[1],blocks:[]});
        return true;
      }
      calls.push({resource:match[2] ?? 'branding', credential:!!(request.headers.authorization || request.headers.cookie)});
      if (mode === 'unlisted') { json(404,{}); return true; }
      if (match[2] === 'homepage') {
        if (mode === 'failure') { json(503,{}); return true; }
        json(200,{slug,blocks:mode === 'withdrawn' ? [] : blocks});
      } else if (match[2] === 'admission-forms') {
        json(200,mode === 'closed' ? [] : [{formKey:'primary-intake',title:'Primary school application'}]);
      } else json(200,brand);
      return true;
    },
  };
}
