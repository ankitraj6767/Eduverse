import * as oidc from 'openid-client';
import { NextRequest, NextResponse } from 'next/server';
import { appOrigin, callbackUrl, cookieName, cookieOptions, flowTtl, key, oidcConfig } from '../../../lib/auth';
import { seal } from '../../../lib/session-crypto';
import { formRoute } from '../../../lib/applicant-contracts';

export async function POST(request: NextRequest) {
  try {
    if (request.headers.get('origin') !== appOrigin()) return new NextResponse('Forbidden', { status: 403 });
    const join = request.nextUrl.searchParams.get('join') === '1';
    const application = formRoute.safeParse({
      slug: request.nextUrl.searchParams.get('applySchool'), formKey: request.nextUrl.searchParams.get('applyForm'),
    });
    const config = await oidcConfig();
    const verifier = oidc.randomPKCECodeVerifier();
    const state = oidc.randomState();
    const nonce = oidc.randomNonce();
    const location = oidc.buildAuthorizationUrl(config, {
      redirect_uri: callbackUrl(), scope: join || application.success ? 'openid email' : 'openid', response_type: 'code',
      code_challenge: await oidc.calculatePKCECodeChallenge(verifier), code_challenge_method: 'S256',
      state, nonce,
    });
    const response = NextResponse.redirect(location, 303);
    const ttl = flowTtl();
    response.cookies.set(cookieName('flow'), await seal({ verifier, state, nonce, join, application: application.success ? application.data : undefined }, 'flow', ttl, key()), cookieOptions(ttl));
    return response;
  } catch {
    return new NextResponse('School sign-in is unavailable. Contact your school administrator.', { status: 503 });
  }
}
