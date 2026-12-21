import { slugSchema } from './contracts';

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

// Use deployment configuration, never incoming request headers.
export function publicSchoolUrl(slug: string, configuredOrigin = process.env.EDUVERSE_PUBLIC_WEB_ORIGIN): string | null {
  const origin = publicOrigin(configuredOrigin);
  if (!origin || !slugSchema.safeParse(slug).success) return null;
  return origin + '/schools/' + encodeURIComponent(slug);
}
