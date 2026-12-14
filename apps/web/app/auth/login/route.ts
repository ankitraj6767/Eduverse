import * as oidc from 'openid-client';
import { NextRequest, NextResponse } from 'next/server';
import { appOrigin, callbackUrl, cookieName, cookieOptions, flowTtl, key, oidcConfig } from '../../../lib/auth';
import { seal } from '../../../lib/session-crypto';
import { applicantSignInView, formRoute } from '../../../lib/applicant-contracts';
import { joinSchoolId } from '../../../lib/invitation-join-contracts';

export async function POST(request: NextRequest) {
  try {
    if (request.headers.get('origin') !== appOrigin()) return new NextResponse('Forbidden', { status: 403 });
    const query=request.nextUrl.searchParams;
    const join = query.get('join') === '1';
    const selections=query.getAll('joinSchool');
    const selected=joinSchoolId.safeParse(selections[0]);
    if(selections.length!==0&&(!join||query.getAll('join').length!==1||selections.length!==1||!selected.success||
      query.has('applySchool')||query.has('applyForm')))
      return new NextResponse('Invalid school invitation sign-in selection.',{status:400});
    const application = formRoute.safeParse({slug:query.get('applySchool'),formKey:query.get('applyForm')});
    const views = query.getAll('applyView');
    const view = applicantSignInView.safeParse(views[0]);
    // A private check may only resume this exact validated form, never a caller-supplied URL.
    if(views.length&&(views.length!==1||!view.success||query.has('join')||query.has('joinSchool')||
      query.getAll('applySchool').length!==1||query.getAll('applyForm').length!==1||!application.success))
      return new NextResponse('Invalid application sign-in selection.',{status:400});
    const applicationFlow = application.success
      ? {...application.data, view: view.data}
      : undefined;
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
    response.cookies.set(cookieName('flow'), await seal({ verifier, state, nonce, join, joinSchool:selected.data, application:applicationFlow }, 'flow', ttl, key()), cookieOptions(ttl));
    return response;
  } catch {
    return new NextResponse('School sign-in is unavailable. Contact your school administrator.', { status: 503 });
  }
}
