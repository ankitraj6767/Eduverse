import { NextRequest, NextResponse } from 'next/server';
import { slugSchema } from '../../lib/contracts';

export function GET(request: NextRequest) {
  const school = slugSchema.safeParse(request.nextUrl.searchParams.get('school'));
  return new NextResponse(null, {
    status: 303,
    headers: { Location: school.success ? '/schools/' + school.data : '/' },
  });
}
