import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import ts from 'typescript';

const web = fileURLToPath(new URL('../', import.meta.url));
const requireExternal = createRequire(import.meta.url);
const platform = 'https://platform.example.test';
const brand = {
  slug: 'orchard-school', displayName: 'Orchard <not-a-location>', brandColor: '#385347',
  timezone: 'Asia/Kolkata', locale: 'en-IN',
};
const applicationUrl = '/api/v1/public/schools/' + brand.slug;
const sitemapUrl = 'https://untrusted.example.test/schools/sitemap.xml';
function request(query: string) {
  return new Request(sitemapUrl + query, {headers: {
    Host: 'untrusted.example.test', 'X-Forwarded-Host': 'spoofed.example.test',
    'X-Forwarded-Proto': 'http', Authorization: 'Bearer not-forwarded', Cookie: 'private=not-forwarded',
  }});
}
type BrandResponse = typeof brand | number | Error | null;

function fixture(input: {origin?: string | null; reply?: BrandResponse} = {}) {
  const calls: string[] = [];
  const modules = new Map<string, Record<string, unknown>>();
  let reply: BrandResponse = input.reply === undefined ? brand : input.reply;
  const fetchFixture: typeof fetch = async (url, init) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(url.pathname, applicationUrl);
    assert.ok(init);
    assert.equal(init.method, 'GET');
    assert.equal(init.cache, 'no-store');
    assert.equal(init.redirect, 'error');
    assert.equal(new Headers(init.headers).has('Authorization'), false);
    assert.equal(new Headers(init.headers).has('Cookie'), false);
    calls.push(url.pathname);
    if (reply instanceof Error) throw reply;
    if (typeof reply === 'number') return new Response('Upstream detail must not appear', {status: reply});
    return Response.json(reply);
  };

  function load(file: string): Record<string, unknown> {
    const cached = modules.get(file);
    if (cached) return cached;
    const output = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true,
      compilerOptions: {module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0'},
    });
    assert.deepEqual(output.diagnostics, []);
    const module = {exports: {}};
    modules.set(file, module.exports);
    const requireSource = (path: string): unknown => {
      if (path === 'server-only') return {};
      if (!path.startsWith('.')) return requireExternal(path);
      return load(resolve(dirname(file), path + '.ts'));
    };
    compileFunction(output.outputText, ['require', 'module', 'exports', 'fetch', 'process'], {filename: file})(
      requireSource, module, module.exports, fetchFixture,
      {env: {EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080', EDUVERSE_PUBLIC_WEB_ORIGIN: input.origin === null ? undefined : input.origin ?? platform}},
    );
    return module.exports;
  }
  const route = load(resolve(web, 'app/schools/sitemap.xml/route.ts')) as {
    dynamic: string; GET: (request: Request) => Promise<Response>;
  };
  return {calls, dynamic: route.dynamic, setReply(value: BrandResponse) {reply = value;},
    get(query = '?school=' + brand.slug) {return route.GET(request(query));}};
}

async function expectUnavailable(response: Response, status: number) {
  assert.equal(response.status, status);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.equal(await response.text(), '');
}

test('the actual sitemap handler uses one anonymous brand lookup and writes one exact configured public URL', async () => {
  const {get, calls, dynamic} = fixture({origin: platform + '/'});
  const response = await get();
  assert.equal(dynamic, 'force-dynamic');
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('cache-control'), 'no-store');
  assert.equal(response.headers.get('content-type'), 'application/xml; charset=utf-8');
  const xml = await response.text();
  assert.equal(xml, '<?xml version="1.0" encoding="UTF-8"?>\n'
    + '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    + '  <url><loc>https://platform.example.test/schools/orchard-school</loc></url>\n</urlset>\n');
  assert.doesNotMatch(xml, /workspace|applicant|apply|preview|spoofed|untrusted|Orchard|lastmod/);
  assert.deepEqual(calls, [applicationUrl]);
});

test('only a single exact school query parameter is accepted, without any extra lookup or enumeration', async () => {
  const invalid = ['', '?school', '?school=', '?slug=orchard-school', '?School=orchard-school',
    '?school=orchard-school&school=orchard-school', '?school=orchard-school&%73chool=other',
    '?school=orchard-school&preview=private', '?preview=private&school=orchard-school',
    '?school=missing%2Fother', '?school=..%2Fprivate', '?school=Orchard',
    '?school=orchard%3Fpreview%3Dprivate', '?school=+orchard-school', '?school=' + 'x'.repeat(64)];
  const active = fixture();
  for (const query of invalid) await expectUnavailable(await active.get(query), 404);
  assert.deepEqual(active.calls, []);
});

test('absent or non-canonical public origin disables the sitemap without consulting branding', async () => {
  const origins = [null, '', 'https://platform.example.test/private', 'https://platform.example.test/?', 'https://platform.example.test/#',
    'https://platform.example.test?show=private', 'https://platform.example.test#wrong', 'https://someone:credential@platform.example.test',
    'http://platform.example.test', 'https://localhost', 'https://127.0.0.1', 'https://[::1]', 'https://eduverse.localhost',
    'https://*.example.test', ' https://platform.example.test', 'https://platform.example.test\\private'];
  for (const origin of origins) {
    const candidate = fixture({origin});
    await expectUnavailable(await candidate.get(), 404);
    assert.deepEqual(candidate.calls, []);
  }
});

test('privacy rechecks publication on the next request and generic refusals expose no data', async () => {
  const active = fixture();
  assert.equal((await active.get()).status, 200);
  active.setReply(404);
  await expectUnavailable(await active.get(), 404);
  assert.deepEqual(active.calls, [applicationUrl, applicationUrl]);
  for (const status of [401, 403]) {
    const refused = fixture({reply: status});
    await expectUnavailable(await refused.get(), 404);
    assert.deepEqual(refused.calls, [applicationUrl]);
  }
});

test('invalid or mismatched upstream data, redirect, timeout and outage return empty uncached responses', async () => {
  for (const reply of [{...brand, slug: 'another-school'}, {...brand, brandColor: 'invalid'}, null,
    302, 429, 503, new TypeError('transport failed'), new DOMException('upstream timeout', 'TimeoutError')]) {
    const failure = fixture({reply});
    await expectUnavailable(await failure.get(), 503);
    assert.deepEqual(failure.calls, [applicationUrl]);
  }
});
