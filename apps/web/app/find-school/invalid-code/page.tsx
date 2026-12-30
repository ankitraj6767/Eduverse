import type { Metadata } from 'next';
import Link from 'next/link';
import { EduverseMark } from '../../mark';
import { SchoolFinder } from '../../school-finder';

export const metadata: Metadata = { title: 'Check the school website code', robots: { index: false, follow: false } };
export const dynamic = 'force-static';

// Fixed recovery page: never accepts or reflects lookup input or search state.
export default function InvalidSchoolCodePage() {
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <h1>Check your school website code</h1>
      <section className="panel lookup" aria-label="Try a school website code again"><SchoolFinder invalid /></section>
    </main>
  </div>;
}
