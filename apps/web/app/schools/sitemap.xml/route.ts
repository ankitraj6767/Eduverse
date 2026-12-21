import { ApiError, schoolBrand } from '../../../lib/api';
import { publicSchoolUrl } from '../../../lib/public-school-url';

export const dynamic = 'force-dynamic';

const cacheHeaders = {'Cache-Control': 'no-store'};
const unavailable = (status: 404 | 503) => new Response(null, {status, headers: cacheHeaders});

export async function GET(request: Request) {
  const query = new URL(request.url).searchParams;
  if (query.size !== 1) return unavailable(404);
  const slug = query.get('school');
  const location = slug === null ? null : publicSchoolUrl(slug);
  // Deployment must explicitly opt in this public routing origin. Request Host
  // and forwarded headers are never an authority for the canonical location.
  if (slug === null || !location) return unavailable(404);

  try {
    // The existing exact anonymous brand projection only returns active schools
    // with public branding. CMS content may be absent without unlisting a school.
    const brand = await schoolBrand(slug);
    if (brand.slug !== slug) return unavailable(503);
  } catch (error: unknown) {
    if (error instanceof ApiError && [401, 403, 404].includes(error.status)) return unavailable(404);
    return unavailable(503);
  }

  // The validated origin and encoded slug have no XML special characters.
  const xml = '<?xml version="1.0" encoding="UTF-8"?>\n'
    + '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    + '  <url><loc>' + location + '</loc></url>\n'
    + '</urlset>\n';
  return new Response(xml, {
    headers: {...cacheHeaders, 'Content-Type': 'application/xml; charset=utf-8'},
  });
}
