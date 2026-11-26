import 'server-only';
import { cookies } from 'next/headers';
import * as oidc from 'openid-client';
import { unseal, sessionKey, flowSchema, sessionSchema } from './session-crypto';

const FLOW_TTL = 300;
const SESSION_LIMIT = 900;

function configuredUrl(env: string) {
  const value = process.env[env];
  if (!value) throw new Error('Missing ' + env);
  const url = new URL(value);
  if (url.username || url.password || url.search || url.hash) throw new Error('Invalid ' + env);
  const local = ['localhost', '127.0.0.1', '[::1]'].includes(url.hostname);
  if (url.protocol !== 'https:' && !(local && url.protocol === 'http:' && process.env.EDUVERSE_ALLOW_LOCAL_HTTP === '1')) {
    throw new Error('HTTPS is required for ' + env);
  }
  return url;
}
export function appOrigin() { return configuredUrl('EDUVERSE_WEB_ORIGIN').origin; }
export function callbackUrl() { return appOrigin() + '/auth/callback'; }
export function key() { return sessionKey(process.env.EDUVERSE_SESSION_KEY); }
export function cookieName(name: 'flow' | 'session') {
  return (appOrigin().startsWith('https:') ? '__Host-' : '') + 'eduverse-' + name;
}
export function cookieOptions(maxAge: number) {
  return {
    httpOnly: true, secure: appOrigin().startsWith('https:'), sameSite: 'lax' as const, path: '/', maxAge,
  };
}
export function flowTtl() { return FLOW_TTL; }
export function sessionTtl(expiresIn: number | undefined) {
  if (!Number.isSafeInteger(expiresIn) || !expiresIn || expiresIn <= 0) throw new Error('No token expiration');
  return Math.min(expiresIn, SESSION_LIMIT);
}
export async function sessionToken() {
  const jar = await cookies();
  // Public builds can exist without authentication configuration.
  if (!process.env.EDUVERSE_WEB_ORIGIN || !process.env.EDUVERSE_SESSION_KEY) return null;
  return (await unseal(jar.get(cookieName('session'))?.value, 'session', key(), sessionSchema))?.accessToken ?? null;
}
export function readFlow(value?: string) { return unseal(value, 'flow', key(), flowSchema); }
export async function oidcConfig() {
  const issuer = configuredUrl('EDUVERSE_OIDC_ISSUER');
  const clientId = process.env.EDUVERSE_OIDC_CLIENT_ID;
  const secret = process.env.EDUVERSE_OIDC_CLIENT_SECRET;
  if (!clientId || !secret) throw new Error('OIDC confidential client must be configured');
  // The insecure discovery option is allowed only for an explicitly opted-in loopback issuer.
  return oidc.discovery(issuer, clientId, secret, oidc.ClientSecretBasic(secret), {
    timeout: 8,
    execute: issuer.protocol === 'http:' ? [oidc.allowInsecureRequests] : [],
  });
}
