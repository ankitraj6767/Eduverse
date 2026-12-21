// Test-only identities for three isolated signed workspaces on one web build.
import { randomUUID } from 'node:crypto';

export const profileCookie = 'fixture-tenant-profile';
export const profiles = [
  {key:'river',id:'2ab825f0-159f-4000-8000-000000000001',slug:'catalogue-river',
    displayName:'River Example School',accent:'#245EA8',transport:true,hostel:false,exams:true,
    learner:'2ab825f0-159f-4000-8000-000000000011',name:'Synthetic River Learner'},
  {key:'sky',id:'2ab825f0-159f-4000-8000-000000000002',slug:'catalogue-sky',
    displayName:'Sky Example School',accent:'#613879',transport:false,hostel:true,exams:true,
    learner:'2ab825f0-159f-4000-8000-000000000012',name:'Synthetic Sky Learner'},
  {key:'grove',id:'2ab825f0-159f-4000-8000-000000000003',slug:'catalogue-grove',
    displayName:'Grove Example Preschool',accent:'#2B674A',transport:false,hostel:false,exams:false,
    learner:'2ab825f0-159f-4000-8000-000000000013',name:'Synthetic Grove Learner'},
];

export function createThreeSchoolWorkspacesFixture() {
  const identities = new Map(profiles.map(profile => [profile.key,{
    profile,subject:'synthetic-profile-'+profile.key,token:'synthetic-profile-'+randomUUID(),
  }]));
  return {
    selected(request) {
      const options = (request.headers.cookie ?? '').split(/;\s*/).filter(part=>part.startsWith(profileCookie+'='));
      if (!options.length) return undefined;
      if (options.length !== 1) return null;
      const key = options[0].slice(profileCookie.length+1);
      return identities.has(key) ? key : null;
    },
    identity(key) { return identities.get(key); },
    handle(path,request,json) {
      const identity = [...identities.values()].find(actor=>request.headers.authorization==='Bearer '+actor.token);
      if (!identity) return false;
      const {profile:{id,slug,displayName,accent,transport,hostel,exams,learner,name}} = identity;
      if (request.method !== 'GET') json(405,{});
      else if (path.pathname === '/api/v1/me/schools') json(200,[{id,slug,displayName,permissions:[]}]);
      else {
        const route = path.pathname.match(/^\/api\/v1\/schools\/([^/]+)\/(.+)$/);
        if (!route || route[1] !== id) json(404,{});
        else switch (route[2]) {
          case 'workspace-appearance':
            json(200,{schoolId:id,schemaVersion:1,accent},{'Cache-Control':'private, no-store'}); break;
          case 'my-children':
            json(200,[{studentId:learner,displayName:name}]); break;
          case 'my-transport/capabilities':
            json(200,{enabled:transport}); break;
          case 'my-hostel/capabilities':
            json(200,{enabled:hostel}); break;
          case 'my-exams':
            json(exams ? 200 : 404,exams ? [] : {}); break;
          default: json(404,{});
        }
      }
      return true; // Never use generic fixture permissions for these identities.
    },
  };
}
