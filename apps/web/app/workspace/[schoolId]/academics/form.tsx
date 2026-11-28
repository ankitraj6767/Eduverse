'use client';

import { useActionState } from 'react';
import type { ReactNode } from 'react';
import { saveAcademic, type AcademicState } from './actions';

const needsPlacementCheck = (state: AcademicState) =>
  state.kind === 'success' || state.kind === 'conflict' || state.kind === 'unconfirmed';

export function AcademicForm({ schoolId, change, children }: {
  schoolId: string;
  change: Parameters<typeof saveAcademic>[1];
  children: ReactNode;
}) {
  const title = change.kind === 'year' ? 'New academic year' : change.kind === 'class' ? 'New class' : 'Place a student';
  const exactPlacement = change.kind === 'placement' && change.placement !== undefined;
  const [state, action, pending] = useActionState<AcademicState, FormData>(async (previous, form) => {
    if (!exactPlacement) return saveAcademic(schoolId, change, form);
    if (needsPlacementCheck(previous)) return previous;
    try {
      return await saveAcademic(schoolId, change, form);
    } catch {
      return { kind: 'unconfirmed', message: 'We could not confirm the placement. Check the existing placement before trying again.' };
    }
  }, { kind: 'idle' });
  const checkPlacement = exactPlacement && needsPlacementCheck(state);
  const blocked = pending || checkPlacement;
  return <form action={action} className="panel academic-form" aria-label={title}
    onSubmit={exactPlacement ? (event) => { if (blocked) event.preventDefault(); } : undefined}>
    <h2>{title}</h2>
    <fieldset className="academic-fields" disabled={blocked} aria-label={title + ' fields'}>{children}</fieldset>
    <button className="button" disabled={blocked} type="submit">{pending ? 'Saving…' :
      change.kind === 'year' ? 'Create year' : change.kind === 'class' ? 'Create class' : 'Confirm placement'}</button>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
    {checkPlacement && <button className="button secondary" type="button" onClick={() => window.location.reload()}>Check placement</button>}
  </form>;
}
