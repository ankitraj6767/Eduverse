'use strict';

const { readFileSync, readdirSync } = require('node:fs');
const ORIGIN = 'http://127.0.0.1:3000';
const LIMIT = 512 * 1024;
const CODES = new Set([
  'LOOPBACK_NAMESPACE', 'FILE_BOUNDARIES', 'RUNTIME_USER', 'HTTP_ORIGIN', 'HTTP_TIMEOUT',
  'HTTP_SHAPE', 'BODY_LIMIT', 'HOME_CONTENT', 'WORKSPACE_CACHE', 'WORKSPACE_CONTENT', 'DEADLINE'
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

const PHASES = Object.freeze([1, 2, 4]);
const ROUTES = Object.freeze(['/', '/workspace']);
const PER_ROUTE = 8;
const REQUEST_MS = 5000;
const RUN_MS = 59000;

async function exactGet(fetcher, path, deadline) {
  requireCheck(ROUTES.includes(path) && !deadline.aborted, 'DEADLINE');
  const target = ORIGIN + path;
  let response;
  const before = performance.now();
  const signal = AbortSignal.any([deadline, AbortSignal.timeout(REQUEST_MS)]);
  try {
    response = await fetcher(target, {
      method: 'GET', redirect: 'manual',
      signal,
      headers: { accept: 'text/html' }
    });
    requireCheck(response.url === target && !response.redirected, 'HTTP_ORIGIN');
    requireCheck(response.status === 200 && /^text\/html(?:\s*;|$)/i.test(response.headers.get('content-type') || '') &&
      !response.headers.has('location') && !response.headers.has('set-cookie') && response.body !== null, 'HTTP_SHAPE');
    const declared = response.headers.get('content-length');
    if (declared !== null) requireCheck(/^(0|[1-9][0-9]*)$/.test(declared) && Number(declared) <= LIMIT, 'BODY_LIMIT');
    const chunks = [];
    let bytes = 0;
    for await (const chunk of response.body) {
      bytes += chunk.length;
      requireCheck(bytes <= LIMIT, 'BODY_LIMIT');
      chunks.push(chunk);
    }
    requireCheck(bytes > 0, 'HTTP_SHAPE');
    const text = Buffer.concat(chunks, bytes).toString('utf8');
    if (path === '/') {
      requireCheck(text.includes('The school platform') && text.includes('href="/workspace"'), 'HOME_CONTENT');
    } else {
      const cache = tokens(response.headers, 'cache-control');
      const robots = tokens(response.headers, 'x-robots-tag');
      requireCheck(cache.has('private') && cache.has('no-store') && !cache.has('public') &&
        robots.size === 2 && robots.has('noindex') && robots.has('nofollow'), 'WORKSPACE_CACHE');
      requireCheck(text.includes('Sign in to Eduverse') && !text.includes('Choose a school') &&
        /<form(?=[^>]*\baction="\/auth\/login")(?=[^>]*\bmethod="post")[^>]*>/i.test(text), 'WORKSPACE_CONTENT');
    }
    requireCheck(!deadline.aborted, 'DEADLINE');
    requireCheck(!signal.aborted && performance.now() - before <= REQUEST_MS, 'HTTP_TIMEOUT');
  } catch (error) {
    if (response?.body && !response.body.locked) await response.body.cancel().catch(() => {});
    if (error instanceof Refused) throw error;
    throw new Refused(deadline.aborted ? 'DEADLINE' : 'HTTP_TIMEOUT');
  }
}
function tokens(headers, name) {
  return new Set((headers.get(name) || '').toLowerCase().split(',').map(token => token.trim()).filter(Boolean));
}
function percentile(samples, fraction) {
  if (!samples.length) return null;
  const sorted = [...samples].sort((a,b) => a-b);
  return Math.round(sorted[Math.ceil(sorted.length*fraction)-1] * 10) / 10;
}

// A bounded observation, not a target or a capacity/SLO benchmark. All requests
// use the same literal loopback origin and the two reviewed signed-out GETs.
async function smoke(fetcher, deadline = AbortSignal.timeout(RUN_MS)) {
  const started = performance.now(), phases = [];
  for (const concurrency of PHASES) {
    requireCheck(!deadline.aborted, 'DEADLINE');
    const queues = Array.from({length:PER_ROUTE}, () => ROUTES).flat();
    const rows = ROUTES.map(path => ({ path, samples: [], failures: 0 }));
    for (let i = 0; i < queues.length; i += concurrency) {
      requireCheck(!deadline.aborted, 'DEADLINE');
      await Promise.all(queues.slice(i,i+concurrency).map(async path => {
        const row = rows[ROUTES.indexOf(path)], before = performance.now();
        try {
          await exactGet(fetcher, path, deadline);
          row.samples.push(performance.now() - before);
        } catch {
          row.failures++;
        }
      }));
    }
    phases.push({concurrency, routes: rows.map(({path,samples,failures}) => ({
      path, attempts: samples.length + failures, successful: samples.length, errors: failures,
      p50Ms: percentile(samples,0.5), p95Ms: percentile(samples,0.95)
    }))});
  }
  requireCheck(!deadline.aborted, 'DEADLINE');
  return {kind:'synthetic-loopback-web-smoke/v1', requests: PHASES.length * ROUTES.length * PER_ROUTE,
    elapsedMs: Math.round((performance.now() - started)*10)/10, phases};
}
async function cli() {
  validateBoundary([process.getuid(), process.getgid()], readdirSync('/sys/class/net'),
    readFileSync('/proc/self/mountinfo','utf8'));
  const result = await smoke(fetch);
  process.stdout.write(JSON.stringify(result) + '\n');
  if (result.phases.some(phase => phase.routes.some(row => row.errors))) process.exitCode = 1;
}
module.exports = {validateBoundary, smoke, LIMIT};
if (require.main === module || (module.id === "[stdin]" && process.argv[1] === "-")) cli().catch(error => {
  const code = error instanceof Refused && CODES.has(error.code) ? error.code : 'PROBE_INTERNAL';
  process.stderr.write('Standalone Web smoke refused: ' + code + '.\n');
  process.exitCode = 1;
});
