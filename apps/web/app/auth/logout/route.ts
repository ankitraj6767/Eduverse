import * as oidc from 'openid-client';
import { NextRequest, NextResponse } from 'next/server';
import { appOrigin, cookieName, cookieOptions, oidcConfig } from '../../../lib/auth';

export async function POST(request: NextRequest) {
  try {
    const app = appOrigin();
    if (request.headers.get('origin') !== app) return new NextResponse('Forbidden', { status: 403 });
    const response = NextResponse.redirect(new URL('/workspace', app), 303);
    response.cookies.set(cookieName('session'), '', cookieOptions(0));
    response.cookies.set(cookieName('flow'), '', cookieOptions(0));
    try {
      const cfg = await oidcConfig();
      if (cfg.serverMetadata().end_session_endpoint) {
        const url = oidc.buildEndSessionUrl(cfg, {
          client_id: cfg.clientMetadata().client_id,
          post_logout_redirect_uri: new URL('/workspace', app).href,
        });
        response.headers.set('Location', url.href);
      }
    } catch {
      // The local session still ends if the provider is unavailable.
    }
    return response;
  } catch { return new NextResponse('School sign-out is unavailable.', { status: 503 }); }
}
