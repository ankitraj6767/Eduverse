'use client';

import { useLayoutEffect } from 'react';

/** A history snapshot never substitutes for a current membership and child-link read. */
export function LinkedChildrenHistoryGuard() {
  useLayoutEffect(() => {
    const privateView = document.getElementById('content');
    const checking = document.getElementById('checking-linked-children-access');
    if (!privateView || !checking) return;

    const conceal = () => {
      privateView.inert = true;
      privateView.hidden = true;
      // An author stylesheet's display rule must not reveal a retained snapshot.
      privateView.style.setProperty('display', 'none', 'important');
      checking.hidden = false;
    };
    const beforeHistorySave = (event: PageTransitionEvent) => {
      if (event.persisted) conceal();
    };
    let reloadRequested = false;
    const restore = (event: PageTransitionEvent) => {
      if (!event.persisted || reloadRequested) return;
      reloadRequested = true;
      conceal();
      // Exact same school and page, through normal server authorization.
      window.location.reload();
    };
    window.addEventListener('pagehide', beforeHistorySave);
    window.addEventListener('pageshow', restore);
    return () => {
      window.removeEventListener('pagehide', beforeHistorySave);
      window.removeEventListener('pageshow', restore);
    };
  }, []);
  return null;
}
