/** Only the current document's ordinary authorized reload can reveal a retained private view again. */
export function installPrivateHistoryConcealment(view: Window, doc: Document, statusId: string) {
  const content = doc.getElementById('content');
  const checking = doc.getElementById(statusId);
  if (!content || !checking) return;

  const conceal = () => {
    content.inert = true;
    content.hidden = true;
    content.style.setProperty('display', 'none', 'important');
    checking.hidden = false;
  };
  const save = (event: PageTransitionEvent) => { if (event.persisted) conceal(); };
  let reloadRequested = false;
  const restore = (event: PageTransitionEvent) => {
    if (!event.persisted || reloadRequested) return;
    reloadRequested = true;
    conceal();
    view.location.reload();
  };
  view.addEventListener('pagehide', save);
  view.addEventListener('pageshow', restore);
  return () => {
    view.removeEventListener('pagehide', save);
    view.removeEventListener('pageshow', restore);
  };
}
