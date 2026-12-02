'use client';

import { useSyncExternalStore } from 'react';

const subscribe = () => () => {};
const browserReady = () => true;
const serverReady = () => false;

export function PrintClassTimetable() {
  const ready = useSyncExternalStore(subscribe, browserReady, serverReady);
  return <button type="button" className="button secondary" disabled={!ready}
    onClick={() => window.print()}>Print this class timetable</button>;
}
