'use client';

import { createContext, useContext, useState, useSyncExternalStore, useTransition, type ReactNode } from 'react';
import type { LearningCompletion, LearningProgress } from '../../../../lib/member-learning-progress-contracts';
import { saveOwnCompletion } from './completion-actions';

type Notice = { type: 'saved' | 'error'; text: string; lesson: string };
const subscribe = () => () => {};
const client = () => true;
const server = () => false;
const CompletionContext = createContext<{
  completed: Map<string, string>; notice?: Notice; available: boolean; canWrite: boolean; readOnly: boolean;
  pendingLesson?: string; mark: (lessonId: string) => void;
} | null>(null);

export function CourseCompletion({ initial, editable, schoolId, courseId, lessonTargets, continuationHref, compact = false, children }: {
  initial: LearningProgress | null; editable: boolean; schoolId: string; courseId: string;
  lessonTargets: readonly string[]; continuationHref?: string; compact?: boolean; children: ReactNode;
}) {
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const [pending, start] = useTransition();
  const [pendingLesson, setPendingLesson] = useState<string>();
  const [notice, setNotice] = useState<Notice>();
  const [locked, setLocked] = useState(false);
  const [acknowledged, setAcknowledged] = useState<LearningCompletion[]>([]);
  const completed = new Map((initial ? [...initial.completed, ...acknowledged] : [])
    .map(({ lessonId, completedOn }) => [lessonId, completedOn]));
  const canCheckContinuation = editable && initial && !locked && continuationHref &&
    lessonTargets.some((id) => !completed.has(id));
  const mark = (lessonId: string) => {
    if (!hydrated || !editable || !initial || locked || pending || !lessonTargets.includes(lessonId) || completed.has(lessonId)) return;
    setNotice(undefined);
    setPendingLesson(lessonId);
    start(async () => {
      try {
        const result = await saveOwnCompletion({ schoolId, courseId, lessonId });
        if (result.kind === 'saved') {
          setAcknowledged((items) => [...items, result.item]);
          setNotice({ type: 'saved', text: 'Lesson completion saved.', lesson: lessonId });
        } else {
          if (result.denied) setLocked(true);
          setNotice({ type: 'error', text: result.message, lesson: lessonId });
        }
      } catch {
        setNotice({ type: 'error', text: 'Completion could not be confirmed. You can retry without recording it twice.', lesson: lessonId });
      } finally {
        setPendingLesson(undefined);
      }
    });
  };

  return <CompletionContext.Provider value={{ completed, notice, available: Boolean(initial), canWrite: editable && !locked, readOnly: !editable,
    pendingLesson: pending ? pendingLesson : undefined, mark }}>
    {initial ? !compact && <p aria-live="polite">{completed.size} of {initial.lessonCount} lessons completed.</p>
      : <p role="status">Lesson completion is unavailable right now. Reload the course to try again.</p>}
    {canCheckContinuation && <p><a className="button secondary" href={continuationHref}>Check first lesson not marked complete</a></p>}
    {children}
  </CompletionContext.Provider>;
}

export function LessonCompletion({ id, title }: { id: string; title: string }) {
  const hydrated = useSyncExternalStore(subscribe, client, server);
  const context = useContext(CompletionContext);
  if (!context?.available) return null;
  const date = context.completed.get(id);
  const notice = context.notice?.lesson === id ? context.notice : undefined;
  return <>
    {date ? <p>Completed on <time dateTime={date}>{date}</time> (school local).</p> : context.canWrite
      ? <button className="button secondary" type="button" onClick={() => context.mark(id)}
        aria-label={'Mark ' + title + ' complete'} disabled={!hydrated || Boolean(context.pendingLesson)}>
        {context.pendingLesson === id ? 'Saving…' : 'Mark complete'}</button>
      : context.readOnly ? <p>Not marked complete.</p> : null}
    {notice && <p role={notice.type === 'saved' ? 'status' : 'alert'} className={notice.type === 'saved' ? 'success' : 'alert'}>
      {notice.text}
    </p>}
  </>;
}
