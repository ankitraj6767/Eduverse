// TEST ONLY: anonymous, synthetic public website projection.
export function createPublicSchoolHomepageFixture() {
  const catalogue = createCatalogueFixture();
  const keyset = createKeysetFixture();
  const hindiKeyset = createKeysetFixture('catalogue-keyset-hi','hi-IN');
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
      if (request.url === '/health/public-school-homepage?scope=catalogue') return catalogue.health(request,read,json);
      if (request.url === '/health/public-school-homepage?scope=keyset') return keyset.health(request,read,json);
      if (request.url === '/health/public-school-homepage?scope=keyset-hi') return hindiKeyset.health(request,read,json);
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
      if (catalogue.handle({path,request,json}) || keyset.handle({path,request,json}) || hindiKeyset.handle({path,request,json})) return true;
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

const catalogueSchools = [
  {slug:'catalogue-river',displayName:'River Example School',brandColor:'#245EA8',timezone:'Asia/Kolkata',locale:'hi-IN',
    forms:[{formKey:'new-intake',title:'Primary intake',guidance:'River intake guidance for the blue school.'}]},
  {slug:'catalogue-sky',displayName:'Sky Example School',brandColor:'#613879',timezone:'America/New_York',locale:'en-US',
    forms:[
      {formKey:'new-intake',title:'Primary intake',guidance:'Sky West Campus intake guidance.'},
      {formKey:'east-intake',title:'Primary intake',guidance:'Sky East Campus intake guidance.'},
    ]},
  {slug:'catalogue-grove',displayName:'Grove Example Preschool',brandColor:'#2B674A',timezone:'Europe/London',locale:'en-GB',
    forms:[{formKey:'new-intake',title:'Preschool intake',guidance:'Grove early years intake guidance.'}]},
];

// These are only synthetic responses to the existing anonymous API. Campus
// names are descriptive text, not a simulated campus authorization field.
function createCatalogueFixture() {
  let state = 'open';
  let calls = [];
  return {
    async health(request, read, json) {
      if (request.method === 'POST') {
        let input;
        try { input = JSON.parse(await read(request)); } catch { return json(400,{}); }
        if (!['open','closed','partial','unlisted'].includes(input.state)) return json(400,{});
        state = input.state;
        calls = [];
      }
      return json(200,calls);
    },
    handle({path,request,json}) {
      const route=path.pathname.match(/^\/api\/v1\/public\/schools\/(catalogue-(?:river|sky|grove))(?:\/(homepage|admission-forms)(?:\/([a-z0-9-]+))?)?$/);
      if (!route || request.method !== 'GET') return false;
      const [,,resource,key] = route;
      const {forms,...brand} = catalogueSchools.find(school=>school.slug===route[1]);
      const {slug} = brand;
      calls.push({slug,resource:resource ?? 'branding',formKey:key ?? null,
        credential:!!(request.headers.authorization || request.headers.cookie)});
      const sky = slug==='catalogue-sky';
      const open = sky && state==='closed' ? forms.filter(form=>form.formKey!=='east-intake') : forms;
      if (sky && state==='unlisted') json(404,{});
      else if (!resource) json(200,brand);
      else if (resource==='homepage' && !key) json(200,{slug,blocks:[
        {kind:'ADMISSIONS',heading:'Applications at '+brand.displayName,body:'Read the guidance for the application you choose.'},
      ]});
      else if (resource==='admission-forms' && !key) {
        const summaries = open.map(({formKey,title})=>({formKey,title}));
        if (sky && state==='partial') json(206,summaries.slice(0,1));
        else json(200,summaries);
      } else if (resource==='admission-forms') {
        const form = open.find(entry=>entry.formKey===key);
        if (form) json(200,{...form,questions:[]});
        else json(404,{});
      } else json(404,{});
      return true;
    },
  };
}

function createKeysetFixture(slug = 'catalogue-keyset', locale = 'en-IN') {
  const root = '/api/v1/public/schools/' + slug;
  const brand = {slug,displayName:locale === 'hi-IN' ? 'Hindi Keyset School' : 'Keyset Example School',brandColor:'#245EA8',timezone:'Asia/Kolkata',locale};
  const first = Array.from({length:100}, (_,index) => ({
    formKey:'form-' + String(index+1).padStart(3,'0'),title:'Fictional public form ' + (index+1),
  }));
  const later = {formKey:'form-101',title:'Fictional public form 101'};
  let fail = false;
  let brandMode = 'exact';
  let calls = [];
  return {
    async health(request,read,json) {
      if (request.method === 'POST') {
        let input;
        try { input = JSON.parse(await read(request)); } catch { return json(400,{}); }
        if (typeof input.fail !== 'boolean' || typeof input.reset !== 'boolean') return json(400,{});
        fail = input.fail;
        if (input.brandMode !== undefined) {
          if (!['exact','foreign','unavailable'].includes(input.brandMode)) return json(400,{});
          brandMode = input.brandMode;
        }
        if (input.reset) calls = [];
      }
      return json(200,calls);
    },
    handle({path,request,json}) {
      const resource = path.pathname.slice(root.length);
      if (request.method !== 'GET' || !path.pathname.startsWith(root) ||
          !['','/homepage','/admission-forms','/admission-forms/form-101'].includes(resource)) return false;
      calls.push({resource,query:path.search,credential:!!(request.headers.authorization || request.headers.cookie)});
      if (resource === '') {
        if (brandMode === 'unavailable') json(503,{});
        else json(200,brandMode === 'foreign' ? {...brand,slug:'other-keyset-school'} : brand);
      }
      else if (resource === '/homepage') json(200,{slug,blocks:[]});
      else if (resource === '/admission-forms/form-101') {
        json(200,{...later,guidance:'Guidance for the exact later application.',questions:[]});
      } else if (path.search === '') json(200,first);
      else if (path.search === '?pagination=keyset') json(200,{items:first,nextAfter:'form-100'});
      else if (path.search === '?pagination=keyset&after=form-100') {
        if (fail) json(503,{detail:'Synthetic downstream error text must not be shown.'});
        else json(200,{items:[later],nextAfter:null});
      } else json(400,{});
      return true;
    },
  };
}
