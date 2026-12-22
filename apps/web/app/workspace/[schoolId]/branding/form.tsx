'use client';

import Link from 'next/link';
import { useActionState, useState, useSyncExternalStore } from 'react';
import type { z } from 'zod';
import type { brandConfigurationSchema } from '../../../../lib/contracts';
import { schoolTimezoneChange } from '../../../../lib/school-timezone-review';
import { BrandingDraftPreview } from './draft-preview';
import { saveBranding, type SaveState } from './actions';

// A reloaded server form cannot dispatch its client-only action until React
// attaches the current controlled fields. Keep it inert during hydration.
const subscribe = () => () => {};
const hydratedSnapshot = () => true;
const serverSnapshot = () => false;

export function BrandingForm({ initial, schoolId }: { initial: z.infer<typeof brandConfigurationSchema>, schoolId: string }) {
  const hydrated = useSyncExternalStore(subscribe, hydratedSnapshot, serverSnapshot);
  const [draft, setDraft] = useState(initial);
  const [current, setCurrent] = useState(initial);
  const [reviewedTimezone, setReviewedTimezone] = useState<string>();
  const timezoneChange = schoolTimezoneChange(schoolId, current, draft.timezone);
  const [state, action, pending] = useActionState<SaveState, FormData>(async (previous, form) => {
    if (previous.kind === 'conflict' || previous.kind === 'unconfirmed') return previous;
    const result = await saveBranding(schoolId, form);
    if (result.saved) {
      setDraft(result.saved);
      setCurrent(result.saved);
      setReviewedTimezone(undefined);
    }
    return result;
  }, { kind: 'idle' });
  return <><form className="panel branding-form" action={action} aria-label="School branding">
    <fieldset disabled={!hydrated || pending} className="branding-fields">
      <legend className="branding-legend">Appearance and defaults</legend>
      <input type="hidden" name="expectedRevision" value={draft.brandRevision} />
      <div>
        <label htmlFor="brand-name">School display name</label>
        <input id="brand-name" name="displayName" value={draft.displayName} onChange={(e) => setDraft({ ...draft, displayName: e.target.value })} required maxLength={160} />
      </div>
      <div>
        <label htmlFor="brand-color">Brand color</label>
        <input id="brand-color" name="brandColor" type="color" value={draft.brandColor} onChange={(e) => setDraft({ ...draft, brandColor: e.target.value })} />
        <p className="hint">Selected color: <code>{draft.brandColor}</code>. Eduverse adjusts the text accent when needed for readability.</p>
      </div>
      <div>
        <label htmlFor="brand-zone">Timezone</label>
        <input id="brand-zone" name="timezone" value={draft.timezone} onChange={(e) => {
          setDraft({ ...draft, timezone: e.target.value });
          setReviewedTimezone(undefined);
        }} maxLength={64} required aria-describedby="brand-zone-hint" />
        <p className="hint" id="brand-zone-hint">Enter a timezone such as Asia/Kolkata or Europe/London.</p>
      </div>
      <div>
        <label htmlFor="brand-locale">Language tag</label>
        <input id="brand-locale" name="locale" value={draft.locale} onChange={(e) => setDraft({ ...draft, locale: e.target.value })} maxLength={35} required aria-describedby="brand-locale-hint" />
        <p className="hint" id="brand-locale-hint">Enter a language tag such as en-IN or hi-IN.</p>
      </div>
      {timezoneChange && <section className="branding-public" aria-labelledby="school-timezone-review">
        <h2 id="school-timezone-review">Review the school timezone change</h2>
        <p style={{overflowWrap:'anywhere'}}>Saved timezone: <code>{timezoneChange.from}</code>. Proposed timezone: <code>{timezoneChange.to}</code>.</p>
        <p className="hint" id="school-timezone-effect">This sets the timezone used for school-local dates and hours going forward. Check planned schedules and deadlines before saving. This does not confirm how any existing record will display.</p>
        <label className="branding-checkbox"><input type="checkbox" name="schoolTimezoneReview" value={timezoneChange.confirmation}
          checked={reviewedTimezone === timezoneChange.confirmation} aria-describedby="school-timezone-effect"
          onChange={(e) => setReviewedTimezone(e.target.checked ? timezoneChange.confirmation : undefined)} />
          Confirm this school timezone change</label>
      </section>}
      <div className="branding-public">
        <label className="branding-checkbox"><input type="checkbox" name="publicEnabled" checked={draft.publicEnabled} onChange={(e) => setDraft({ ...draft, publicEnabled: e.target.checked })} aria-describedby="brand-public-hint" />Publish public school page</label>
        <p className="hint" id="brand-public-hint">An unpublished page cannot be opened publicly. Your school workspace is not affected.</p>
      </div>
    </fieldset>
    <div className="branding-buttons">
      <button className="button" disabled={!hydrated || pending || state.kind === 'conflict' || state.kind === 'unconfirmed' || Boolean(timezoneChange && reviewedTimezone !== timezoneChange.confirmation)}>{pending ? 'Saving…' : 'Save branding'}</button>
      {current.publicEnabled && <Link className="button secondary" href={'/schools/' + initial.slug} prefetch={false}>View public page</Link>}
      {(state.kind === 'conflict' || state.kind === 'unconfirmed') && <button type="button" className="button secondary" onClick={() => window.location.reload()}>Reload latest settings</button>}
    </div>
    {state.message && <p className={state.kind === 'success' ? 'success' : 'alert'} role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
  </form>
    <BrandingDraftPreview draft={draft} published={current.publicEnabled} />
  </>;
}
