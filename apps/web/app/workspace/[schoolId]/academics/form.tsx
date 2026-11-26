'use client';

import { useActionState } from 'react';
import type { ReactNode } from 'react';
import { saveAcademic, type AcademicState } from './actions';

export function AcademicForm({ schoolId, change, children }: {
  schoolId: string;
  change: Parameters<typeof saveAcademic>[1];
  children: ReactNode;
}) {
  const title = change.kind === 'year' ? 'New academic year' : change.kind === 'class' ? 'New class' : 'Place a student';
  const [state, action, pending] = useActionState<AcademicState, FormData>(
    (_previous, form) => saveAcademic(schoolId, change, form), { kind: 'idle' },
  );
  return <form action={action} className="panel academic-form" aria-label={title}>
    <h2>{title}</h2>
    <fieldset className="academic-fields" disabled={pending} aria-label={title + ' fields'}>{children}</fieldset>
    <button className="button" disabled={pending} type="submit">{pending ? 'Saving…' :
      change.kind === 'year' ? 'Create year' : change.kind === 'class' ? 'Create class' : 'Confirm placement'}</button>
    {state.message && <p role={state.kind === 'success' ? 'status' : 'alert'} className={state.kind === 'success' ? 'success' : 'alert'}>{state.message}</p>}
  </form>;
}
