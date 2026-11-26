import type { Metadata } from 'next';
import Link from 'next/link';
import { HomeworkFrame } from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import { libraryAccess } from '../access';
import { NewBookForm } from './form';

export const metadata: Metadata = {title: 'New book draft', robots: {index: false, follow: false}};
export default async function NewLibraryBookPage({params}: {params: Promise<{schoolId: string}>}) {
  const {school, base} = await libraryAccess((await params).schoolId, true);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="New book draft" caption="Staff library">
    <Link className="text-link" href={base} prefetch={false}>Back to staff library</Link>
    <section className={'panel attendance-roster ' + styles.panel} aria-labelledby="book-draft-input">
      <h2 id="book-draft-input">Book details</h2>
      <p className="hint">Creating a draft does not publish it. Provide book metadata only; do not enter student or staff information.</p>
      <NewBookForm school={school.id} base={base} />
    </section>
  </HomeworkFrame>;
}
