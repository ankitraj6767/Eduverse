import type { ReactNode } from 'react';
import Link from 'next/link';
import { EduverseMark } from '../../../../../mark';

export default function SyntheticDocumentLayout({ children }: { children: ReactNode }) {
  return <div className="page-shell">
    <header className="masthead">
      <Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post">
        <button className="button secondary" type="submit">Sign out</button>
      </form>
    </header>
    {children}
  </div>;
}
