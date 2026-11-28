import { SCHOOL_LOOKUP_INPUT_LIMIT } from '../lib/public-school-finder';

export function SchoolFinder({ invalid = false }: { invalid?: boolean }) {
  return <form action="/find-school" method="get">
    <label htmlFor="school-slug">School website code</label>
    {invalid && <p className="alert" role="alert" id="school-code-error">
      Enter one school code using letters, numbers and single hyphens, such as orchard-school.
    </p>}
    <div className="input-row">
      <input id="school-slug" name="school" type="text" maxLength={SCHOOL_LOOKUP_INPUT_LIMIT} placeholder="school-code"
        required autoCapitalize="none" autoCorrect="off" spellCheck={false}
        aria-invalid={invalid || undefined} aria-describedby={invalid ? 'school-code-error school-code-hint' : 'school-code-hint'} />
      <button className="button secondary" type="submit">Find school</button>
    </div>
    <p className="hint" id="school-code-hint">Use the code from your school. If you have a school website address, enter only the part after /schools/.</p>
  </form>;
}
