import * as oidc from 'openid-client';
import { NextRequest, NextResponse } from 'next/server';
import { appOrigin, callbackUrl, cookieName, cookieOptions, key, oidcConfig, readFlow, sessionTtl } from '../../../lib/auth';
import { seal } from '../../../lib/session-crypto';
import { applicantReceiptCheckPath, verifiedApplicantStatusPath } from '../../../lib/applicant-contracts';
import { schoolJoinPath } from '../../../lib/invitation-join-contracts';

export async function GET(request: NextRequest) {
  try {
    const response = NextResponse.redirect(new URL('/workspace?signin=failed', appOrigin()), 303);
    response.cookies.set(cookieName('flow'), '', cookieOptions(0));
    try {
      const flow = await readFlow(request.cookies.get(cookieName('flow'))?.value);
      if (!flow) return response;
      const callback = new URL(callbackUrl());
      callback.search = request.nextUrl.search;
      const tokens = await oidc.authorizationCodeGrant(await oidcConfig(), callback, {
        pkceCodeVerifier: flow.verifier, expectedState: flow.state, expectedNonce: flow.nonce,
      });
      if (!tokens.access_token || tokens.token_type.toLowerCase() !== 'bearer') return response;
      const ttl = sessionTtl(tokens.expires_in);
      const wrapped = await seal({ accessToken: tokens.access_token }, 'session', ttl, key());
      if (wrapped.length > 3800) return response;
      response.cookies.set(cookieName('session'), wrapped, cookieOptions(ttl));
      const landing = flow.application
        ? flow.application.view === 'verified-status' ? verifiedApplicantStatusPath(flow.application)
          : flow.application.view === 'receipt-check' ? applicantReceiptCheckPath(flow.application)
          : '/schools/' + flow.application.slug + '/apply/' + flow.application.formKey
        : flow.join ? schoolJoinPath(flow.joinSchool) : '/workspace';
      response.headers.set('Location', new URL(landing, appOrigin()).href);
    } catch {
      // Never return callback query data, OAuth errors or tokens to the browser.
    }
    return response;
  } catch { return new NextResponse('School sign-in is unavailable.', { status: 503 }); }
}
