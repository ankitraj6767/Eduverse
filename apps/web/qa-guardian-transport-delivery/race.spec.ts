import { writeFileSync } from 'node:fs';
import { createServer, request as forwardRequest, type IncomingMessage, type ServerResponse } from 'node:http';
import { expect, test } from '@playwright/test';

const fixture = 'http://127.0.0.1:8024';
const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const day = '2026-11-25';
const childTripRead = '/api/v1/schools/' + school + '/my-transport/children/' + child + '/trips?day=' + day;
const childPageRead = '/api/v1/schools/' + school + '/my-children?limit=25';
const stripForwardHeaders = ['connection','proxy-connection','keep-alive','transfer-encoding','upgrade'] as const;

// Test-only, one request, fixed localhost upstream. A stream is paused, not
// copied, collected, or logged. Three booleans identify complete final proof.
function startFixtureBarrier() {
  let stage: 'idle' | 'armed' | 'opening' | 'held' | 'denied' | 'released' | 'failed' = 'idle';
  let held: (() => void) | undefined;
  let abandon: (() => void) | undefined;
  let original: string | undefined;
  let result: { complete: boolean; exactEmpty: boolean; sameSession: boolean } | undefined;
  let finalReads = 0;
  const responseHeaders = (upstream: IncomingMessage) => {
    const headers = { ...upstream.headers };
    for (const key of stripForwardHeaders) delete headers[key];
    return headers;
  };
  const server = createServer((incoming, outgoing) => {
    if (!incoming.url?.startsWith('/') || incoming.url.startsWith('//') || incoming.headers.upgrade) {
      outgoing.writeHead(400).end();
      return;
    }
    const hold = stage === 'armed' && incoming.method === 'GET' && incoming.url === childTripRead;
    if (hold) {
      stage = 'opening';
      original = incoming.headers.authorization;
      if (!original?.startsWith('Bearer ')) {
        stage = 'failed'; outgoing.writeHead(502).end(); return;
      }
    }
    const final = stage === 'released' && incoming.method === 'GET' && incoming.url === childPageRead;
    const sameSession = final && original !== undefined && incoming.headers.authorization === original;
    if (final) finalReads++;
    const forwards: IncomingMessage['headers'] = { ...incoming.headers, host: '127.0.0.1:8024' };
    for (const key of stripForwardHeaders) delete forwards[key];
    const upstream = forwardRequest({
      hostname: '127.0.0.1', port: 8024, method: incoming.method, path: incoming.url, headers: forwards,
    }, upstreamResponse => {
      const status = upstreamResponse.statusCode ?? 502;
      const headers = responseHeaders(upstreamResponse);
      if (hold) {
        if (status !== 200 || !headers['content-type']?.includes('application/json') || headers['content-range']) {
          stage = 'failed'; upstreamResponse.destroy(); outgoing.writeHead(502).end(); return;
        }
        upstreamResponse.pause();
        const timer = setTimeout(() => abandon?.(), 6_000);
        abandon = () => {
          clearTimeout(timer); stage = 'failed'; original = undefined;
          held = undefined; abandon = undefined; upstreamResponse.destroy();
          if (!outgoing.destroyed) outgoing.writeHead(504).end();
        };
        outgoing.once('close', () => abandon?.());
        upstreamResponse.once('error', () => abandon?.());
        upstreamResponse.once('aborted', () => abandon?.());
        held = () => {
          clearTimeout(timer); held = undefined; abandon = undefined; stage = 'released';
          stream(upstreamResponse, outgoing, status, headers);
        };
        stage = 'held';
        return;
      }
      if (final) {
        let size = 0, exactEmpty = true;
        upstreamResponse.on('data', (bytes: Buffer) => {
          for (const value of bytes) {
            if (size > 1 || value !== (size === 0 ? 91 : 93)) exactEmpty = false;
            size++;
          }
        });
        upstreamResponse.once('end', () => {
          result = { complete: status === 200 && upstreamResponse.complete && !headers['content-range'],
            exactEmpty: exactEmpty && size === 2, sameSession };
          original = undefined;
        });
      }
      stream(upstreamResponse, outgoing, status, headers);
    });
    upstream.once('error', () => {
      if (hold || final) { stage = 'failed'; original = undefined; }
      if (!outgoing.headersSent) outgoing.writeHead(502).end();
      else outgoing.destroy();
    });
    upstream.setTimeout(7500, () => upstream.destroy());
    incoming.pipe(upstream);
  });
  function stream(upstream: IncomingMessage, outgoing: ServerResponse, status: number, headers: IncomingMessage['headers']) {
    upstream.once('error', () => outgoing.destroy());
    outgoing.writeHead(status, headers);
    upstream.pipe(outgoing);
  }
  return {
    listen: () => new Promise<void>((resolve,reject) => {
      server.once('error',reject).listen(8025,'127.0.0.1',resolve);
    }),
    arm: () => { if (stage !== 'idle') throw Error('fixture not idle'); stage = 'armed'; },
    stage: () => stage,
    async confirmDirectDenial() {
      if (stage !== 'held' || !original) return false;
      const fresh = await fetch(fixture + childTripRead, {
        cache: 'no-store', redirect: 'error', signal: AbortSignal.timeout(2_000),
        headers: { authorization: original, 'cache-control': 'no-cache' },
      });
      await fresh.body?.cancel();
      if (fresh.status !== 404 || stage !== 'held') return false;
      stage = 'denied';
      return true;
    },
    release: () => {
      if (stage !== 'denied' || !held) throw Error('fixture denial not proven');
      held();
    },
    proof: () => ({ finalReads, result }),
    close: () => {
      abandon?.();
      original = undefined;
      server.closeAllConnections();
      server.close();
    },
  };
}

test('guardian link revoked before document delivery suppresses selected-trip details', async ({ page, context, request }) => {
  const barrier = startFixtureBarrier();
  const trip = '/workspace/' + school + '/my-transport/trips';
  const scopeControl = fixture + '/health/member-transport';
  const tripControl = fixture + '/health/member-transport-trips';
  let pending: ReturnType<typeof page.goto> | undefined;
  const stageFile = process.env.EDUVERSE_GUARDIAN_STAGE_FILE;
  const stage = (value: 'loopback-listen' | 'fixture-setup' | 'guardian-sign-in' | 'exact-child-selection' |
    'authorized-trip-control' | 'pause-authorized-read' | 'independent-revocation' | 'withheld-document' |
    'same-guardian-session' | 'fixture-verified') => {
    if (stageFile) writeFileSync(stageFile, value + '\n');
  };
  try {
    stage('loopback-listen');
    await barrier.listen();
    stage('fixture-setup');
    // The stop fixture's normal mode inserts 24 unrelated children before
    // this exact trip learner. Leave that independent roster overlay off.
    expect((await request.post(scopeControl,{data:{mode:null,reset:true}})).ok()).toBe(true);
    expect((await request.post(tripControl,{data:{mode:'normal',reset:true}})).ok()).toBe(true);
    stage('guardian-sign-in');
    await context.addCookies([{ name:'fixture-family',value:'enabled',domain:'127.0.0.1',path:'/authorize' }]);
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    stage('exact-child-selection');
    await page.goto(trip+'?view=children');
    const choice = await page.getByRole('link',{name:'View trips for Synthetic Learner',exact:true}).getAttribute('href');
    if (!choice?.startsWith(trip+'?')) throw Error('missing exact child selection');
    stage('authorized-trip-control');
    const exact = choice + '&day=' + day;
    expect((await page.goto(exact))?.status()).toBe(200);
    await expect(page.getByText('Child recorded stop',{exact:true})).toBeVisible();

    stage('pause-authorized-read');
    barrier.arm();
    pending = page.goto(exact,{waitUntil:'domcontentloaded'});
    pending.catch(()=>{});
    await expect.poll(barrier.stage,{timeout:5000}).toBe('held');
    stage('independent-revocation');
    expect((await request.post(scopeControl,{data:{mode:'link-revoked'}})).ok()).toBe(true);
    expect((await request.post(tripControl,{data:{mode:'revoked'}})).ok()).toBe(true);
    expect(await barrier.confirmDirectDenial()).toBe(true);
    stage('withheld-document');
    barrier.release();

    const response = await pending;
    expect(response?.status()).toBe(404);
    expect(Boolean(response?.headers()['cache-control']?.includes('no-store'))).toBe(true);
    expect(barrier.proof()).toEqual({finalReads:1,result:{complete:true,exactEmpty:true,sameSession:true}});
    await expect(page.getByText('Child recorded stop',{exact:true})).toHaveCount(0);
    await expect(page.getByText('Historic fixture route',{exact:true})).toHaveCount(0);
    await expect(page.getByRole('heading',{name:'Trips for Synthetic Learner',exact:true})).toHaveCount(0);

    stage('same-guardian-session');
    await page.goto('/workspace');
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    stage('fixture-verified');
  } finally {
    barrier.close();
    if (pending) await pending.catch(()=>{});
    for (const control of [scopeControl,tripControl]) {
      await request.post(control,{data:{mode:null}}).catch(()=>{});
    }
  }
});
