import { NextRequest, NextResponse } from 'next/server';
import { schoolLookupDestination } from '../../lib/public-school-finder';

export function GET(request: NextRequest) {
  return new NextResponse(null, {
    status: 303,
    headers: {
      Location: schoolLookupDestination(request.nextUrl.searchParams),
      'Cache-Control': 'no-store',
    },
  });
}
