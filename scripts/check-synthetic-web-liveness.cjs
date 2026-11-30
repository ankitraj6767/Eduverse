'use strict';

const { readFileSync, readdirSync } = require('node:fs');
const ORIGIN = 'http://127.0.0.1:3000';
const LIMIT = 512 * 1024;
const CODES = new Set([
  'LOOPBACK_NAMESPACE', 'FILE_BOUNDARIES', 'RUNTIME_USER', 'HTTP_ORIGIN', 'HTTP_TIMEOUT',
  'HTTP_SHAPE', 'BODY_LIMIT', 'HOME_CONTENT', 'WORKSPACE_CACHE', 'WORKSPACE_CONTENT'
]);

class Refused extends Error {
  constructor(code) { super(code); this.code = code; }
}
function requireCheck(ok, code) {
  if (!ok) throw new Refused(code);
}
function validateBoundary(ids, interfaces, mountInfo) {
  requireCheck(ids[0] === 1000 && ids[1] === 1000, 'RUNTIME_USER');
  requireCheck(interfaces.length === 1 && interfaces[0] === 'lo', 'LOOPBACK_NAMESPACE');
  const expected = new Map([['/', 'ro'], ['/tmp','rw'], ['/app/.next/cache','rw']]);
  const seen = new Set();
  for (const row of mountInfo.trim().split('\n')) {
    const [head, tail] = row.split(' - ');
    const parts = head.split(' ');
    const path = parts[4];
    if (!expected.has(path)) continue;
    const options = new Set(parts[5]?.split(','));
    requireCheck(!seen.has(path) && options.has(expected.get(path)) &&
      (path === '/' || (tail?.split(' ')[0] === 'tmpfs' &&
        ['nodev','nosuid','noexec'].every(flag => options.has(flag)))), 'FILE_BOUNDARIES');
    seen.add(path);
  }
  requireCheck(seen.size === expected.size, 'FILE_BOUNDARIES');
}

async function exactGet(fetcher, path) {
  const target = ORIGIN + path;
  let response;
  try {
    response = await fetcher(target, {
      method: 'GET', redirect: 'manual', signal: AbortSignal.timeout(4000),
      headers: { accept: 'text/html' }
    });
  } catch {
    throw new Refused('HTTP_TIMEOUT');
  }
  requireCheck(response.url === target && !response.redirected, 'HTTP_ORIGIN');
  requireCheck(response.status === 200 && /^text\/html(?:\s*;|$)/i.test(response.headers.get('content-type') || '') &&
    !response.headers.has('location') && !response.headers.has('set-cookie') && response.body !== null, 'HTTP_SHAPE');
  const declared = response.headers.get('content-length');
  if (declared !== null) requireCheck(/^(0|[1-9][0-9]*)$/.test(declared) && Number(declared) <= LIMIT, 'BODY_LIMIT');
  const chunks = [];
  let bytes = 0;
  try {
    for await (const chunk of response.body) {
      bytes += chunk.length;
      requireCheck(bytes <= LIMIT, 'BODY_LIMIT');
      chunks.push(chunk);
    }
  } catch (error) {
    if (error instanceof Refused) throw error;
    throw new Refused('HTTP_TIMEOUT');
  }
  requireCheck(bytes > 0, 'HTTP_SHAPE');
  return { headers: response.headers, text: Buffer.concat(chunks, bytes).toString('utf8') };
}
function tokens(headers, name) {
  return new Set((headers.get(name) || '').toLowerCase().split(',').map(token => token.trim()).filter(Boolean));
}
async function verifySignedOut(fetcher) {
  const home = await exactGet(fetcher, '/');
  requireCheck(home.text.includes('The school platform') && home.text.includes('href="/workspace"'), 'HOME_CONTENT');
  const workspace = await exactGet(fetcher, '/workspace');
  const cache = tokens(workspace.headers, 'cache-control');
  const robots = tokens(workspace.headers, 'x-robots-tag');
  requireCheck(cache.has('private') && cache.has('no-store') && !cache.has('public') &&
    robots.size === 2 && robots.has('noindex') && robots.has('nofollow'), 'WORKSPACE_CACHE');
  requireCheck(workspace.text.includes('Sign in to Eduverse') && !workspace.text.includes('Choose a school') &&
    /<form(?=[^>]*\baction="\/auth\/login")(?=[^>]*\bmethod="post")[^>]*>/i.test(workspace.text), 'WORKSPACE_CONTENT');
}
async function cli() {
  validateBoundary([process.getuid(), process.getgid()], readdirSync('/sys/class/net'),
    readFileSync('/proc/self/mountinfo','utf8'));
  await verifySignedOut(fetch);
  process.stdout.write('Signed-out standalone HTTP verified.\n');
}
module.exports = { validateBoundary, verifySignedOut, LIMIT };
if (require.main === module || (module.id === "[stdin]" && process.argv[1] === "-")) cli().catch(error => {
  const code = error instanceof Refused && CODES.has(error.code) ? error.code : 'PROBE_INTERNAL';
  process.stderr.write('Standalone web probe refused: ' + code + '.\n');
  process.exitCode = 1;
});
