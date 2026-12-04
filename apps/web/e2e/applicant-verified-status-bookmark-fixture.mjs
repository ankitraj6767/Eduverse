// Ordinary loopback-only test: original synthetic applicant vs different synthetic identity.
const school = 'synthetic-status-bookmark';
const form = 'historic-closed-cycle';
const api = '/api/v1/public/schools/' + school + '/admission-forms/' + form;
const fixture = '/health/applicant-verified-status-bookmark';
const submittedAt = '2026-11-27T08:15:00Z';

export function createApplicantVerifiedStatusBookmarkFixture() {
  let enabled = false;
  let events = [];
  return {
    handle({ path, request, response, json, origin, accessToken, familyAccessToken }) {
      const method = request.method;
      if (path.pathname === fixture) {
        if (method === 'PUT' || method === 'DELETE') {
          enabled = method === 'PUT';
          events = [];
        } else if (method !== 'GET') {
          json(405, {});
          return true;
        }
        json(200, { enabled, events });
        return true;
      }
      if (!enabled) return false;
      if (path.pathname === fixture + '/foreign-form') {
        if (method !== 'GET') {
          json(405, {});
          return true;
        }
        // Test fixture is a different origin (port) from the production Web app.
        // The actual browser navigation decides the request headers.
        const query = new URLSearchParams({ applySchool: school, applyForm: form, applyView: 'verified-status' });
        const action = new URL('/auth/login?' + query, origin).href.replaceAll('&', '&amp;');
        response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Referrer-Policy': 'origin', 'Cache-Control': 'no-store' });
        response.end('<!doctype html><title>Independent synthetic origin</title><form method="post" action="' +
          action + '"><button>Try sign-in from another origin</button></form>');
        return true;
      }
      const resource = {
        [api]: 'closed-form',
        [api + '/my-application']: 'generic-receipt',
        [api + '/my-application/verified-status']: 'verified-status',
      }[path.pathname];
      if (!resource) return false;
      const bearer = request.headers.authorization;
      const actor = bearer === 'Bearer ' + accessToken ? 'original' :
        bearer === 'Bearer ' + familyAccessToken ? 'different' : 'unknown';
      events.push({ resource, method, actor });
      if (method !== 'GET') {
        json(405, {});
      } else if (resource !== 'verified-status' || actor !== 'original') {
        json(404, {});
      } else {
        response.writeHead(200, { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' });
        response.end(JSON.stringify({ outcome: 'ADMITTED', submittedAt }));
      }
      return true;
    },
  };
}
