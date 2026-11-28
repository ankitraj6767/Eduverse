import { ApiError, schoolBrand } from '../../../lib/api';
import { slugSchema } from '../../../lib/contracts';

export const dynamic = 'force-dynamic';

const cacheHeaders = {'Cache-Control': 'no-store'};
const publicHostname = /^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?$/;

function publicOrigin(raw: string | undefined): string | null {
  if (!raw) return null;
  try {
    const url = new URL(raw);
    if (url.protocol !== 'https:' || !publicHostname.test(url.hostname) || url.hostname.endsWith('.localhost')) return null;
    // Accept only a canonical origin, with or without its trailing slash. Do not
    // normalize credentials, paths, queries, fragments, or malformed spellings.
    if (raw !== url.origin && raw !== url.origin + '/') return null;
    return url.origin;
  } catch {
    return null;
  }
}

const unavailable = (status: 404 | 503) => new Response(null, {status, headers: cacheHeaders});

export async function GET(request: Request) {
  const query = new URL(request.url).searchParams;
  if (query.size !== 1) return unavailable(404);
  const slug = slugSchema.safeParse(query.get('school'));
  // Deployment must explicitly opt in this public routing origin. Request Host
  // and forwarded headers are never an authority for the canonical location.
  const origin = publicOrigin(process.env.EDUVERSE_PUBLIC_WEB_ORIGIN);
  if (!slug.success || !origin) return unavailable(404);

  try {
    // The existing exact anonymous brand projection only returns active schools
    // with public branding. CMS content may be absent without unlisting a school.
    const brand = await schoolBrand(slug.data);
    if (brand.slug !== slug.data) return unavailable(503);
  } catch (error: unknown) {
    if (error instanceof ApiError && [401, 403, 404].includes(error.status)) return unavailable(404);
    return unavailable(503);
  }

  // The validated origin and encoded slug have no XML special characters.
  const location = origin + '/schools/' + encodeURIComponent(slug.data);
  const xml = '<?xml version="1.0" encoding="UTF-8"?>\n'
    + '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    + '  <url><loc>' + location + '</loc></url>\n'
    + '</urlset>\n';
  return new Response(xml, {
    headers: {...cacheHeaders, 'Content-Type': 'application/xml; charset=utf-8'},
  });
}
