import { publicFormSummary, SCHOOL_ADMISSION_LIST_ID } from '../../lib/applicant-contracts';
import { slugSchema } from '../../lib/contracts';
import type { SchoolHomepageBlock } from '../../lib/school-homepage-contracts';
import styles from './school-homepage-blocks.module.css';
import type { z } from 'zod';

// Null means the live form list is unavailable, not known empty.
type Admissions = { slug: string; forms: readonly z.output<typeof publicFormSummary>[] | null };
const sectionNames = { ABOUT: 'About', ADMISSIONS: 'Admissions', FAQ: 'Frequently asked questions' } as const;
export { SCHOOL_ADMISSION_LIST_ID } from '../../lib/applicant-contracts';

export function SchoolHomepageBlocks({ blocks, admissions, preview = false }: {
  blocks: readonly SchoolHomepageBlock[];
  admissions?: Admissions;
  preview?: boolean;
}) {
  return <>{blocks.map((block) =>
    <section key={block.kind} className={styles.section} aria-label={block.heading}>
      <div className={styles.heading}>
        <p className="eyebrow">{sectionNames[block.kind]}</p>
        <h2>{block.heading}</h2>
      </div>
      <div className={styles.content}>
        {block.kind === 'FAQ'
          ? <dl className={styles.questions}>{block.entries.map(({question, answer}, index) =>
            <div className={styles.question} key={index}>
              <dt>{question}</dt><dd>{answer}</dd>
            </div>
          )}</dl>
          : <p className={styles.body}>{block.body}</p>}
        {block.kind === 'ADMISSIONS' && (preview
          ? <p className={styles.note}>Live application links are not included in this private preview.</p>
          : admissions && <SchoolAdmissionLinks {...admissions} showEmpty/>)}
      </div>
    </section>
  )}</>;
}

export function SchoolAdmissionLinks({slug,forms,showEmpty = false,showCatalogueLink = true}: Admissions &
    {showEmpty?: boolean; showCatalogueLink?: boolean}) {
  const school = slugSchema.safeParse(slug);
  if (!school.success) return null;
  if (forms === null) return <p className={styles.note} role="status">Online applications are temporarily unavailable.</p>;
  const exactForms = new Map<string, z.output<typeof publicFormSummary>>();
  for (const form of forms) {
    const parsed = publicFormSummary.safeParse(form);
    if (parsed.success && !exactForms.has(parsed.data.formKey)) exactForms.set(parsed.data.formKey, parsed.data);
  }
  if (!exactForms.size) return showEmpty ? <p className={styles.note}>No online application forms are currently open.</p> : null;
  const names = [...exactForms.values()].map(({title}) => title.normalize('NFC').trim().replace(/\s+/gu, ' ').toLowerCase());
  // Titles are authored display text. Only the existing public form codes
  // distinguish all configured forms, including titles resembling a qualifier.
  const showCodes = new Set(names).size < names.length;
  return <><ul id={SCHOOL_ADMISSION_LIST_ID} className={styles.applications} aria-label="Open applications" role="list" tabIndex={-1}>
    {[...exactForms.values()].map(({formKey, title}) => <li key={formKey}>
      <a href={'/schools/' + encodeURIComponent(school.data) + '/apply/' + encodeURIComponent(formKey)}>{title}{showCodes ? ' (form code ' + formKey + ')' : null}</a>
    </li>)}
  </ul>{forms.length === 100 && showCatalogueLink &&
    <p><a className="text-link" href={'/schools/' + school.data + '/admission-forms'}>Browse all published forms</a></p>}</>;
}
