'use client';

import { useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore, type FormEvent } from 'react';
import {
  DOCUMENT_BYTES, DOCUMENT_CONFIRM_HEADER, documentMime, documentUploadReceipt, matchesDocumentSignature,
} from '../../../../../../../lib/admission-document-content-contracts';

const subscribe = () => () => {};
const statusMessage: Partial<Record<number, string>> = {
  400: 'The test file body was invalid or incomplete. Choose the test file again.',
  401: 'Sign in again before uploading.',
  403: 'You no longer have permission to upload to this test slot.',
  404: 'This test slot is no longer available.',
  409: 'The slot is no longer pending. Refresh its status before trying again.',
  413: 'The test file exceeds 10 MiB.',
  415: 'The file does not match a supported PDF, PNG, or JPEG.',
};
type Slot = { url: string; docId: string; statusUrl: string };
type Attempt = { controller: AbortController; deadline?: ReturnType<typeof setTimeout> };

export function SyntheticUploadForm(slot: Slot) {
  // A reused view must not inherit another slot's form, file or request state.
  return <ExactSlotUpload key={JSON.stringify([slot.url, slot.docId, slot.statusUrl])} {...slot} />;
}

function ExactSlotUpload({ url, docId, statusUrl }: Slot) {
  const hydrated = useSyncExternalStore(subscribe, () => true, () => false);
  const started = useRef(false);
  const mounted = useRef(false);
  const active = useRef<Attempt | null>(null);
  const uploadField = useRef<HTMLInputElement>(null);
  const refreshLink = useRef<HTMLAnchorElement>(null);
  const focusOnResult = useRef<{form: HTMLFormElement; target: 'file' | 'refresh'} | null>(null);
  const [result, setResult] = useState('');
  const [state, setState] = useState<'ready' | 'busy' | 'done'>('ready');
  useLayoutEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
      const request = active.current;
      active.current = null;
      focusOnResult.current = null;
      if (request?.deadline !== undefined) clearTimeout(request.deadline);
      request?.controller.abort();
    };
  }, []);
  useEffect(() => {
    const focus = focusOnResult.current;
    if (!focus || state === 'busy' || !result) return;
    focusOnResult.current = null;
    const target = focus.target === 'file' ? uploadField.current : refreshLink.current;
    const { ownerDocument } = focus.form;
    // Disabling the busy fieldset can drop focus to the body. Do not pull
    // someone back from another control while the transfer was pending.
    if (target && focus.form.contains(target) &&
        (ownerDocument.activeElement === ownerDocument.body || focus.form.contains(ownerDocument.activeElement))) target.focus();
  }, [result, state]);
  async function upload(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!hydrated || !mounted.current || started.current || state !== 'ready') return;
    const form = e.currentTarget;
    const fields = new FormData(form);
    const file = fields.get('file');
    const mime = file instanceof File && documentMime.safeParse(file.type);
    if (!(file instanceof File) || !mime || !mime.success || !file.size || file.size > DOCUMENT_BYTES) {
      setResult('Choose a nonempty PDF, PNG, or JPEG of at most 10 MiB.');
      return;
    }
    if (fields.get('synthetic') !== 'yes') {
      setResult('Confirm that the selected file contains no real personal information.');
      return;
    }
    const startedInsideForm = form.contains(form.ownerDocument.activeElement);
    const request: Attempt = { controller: new AbortController() };
    const current = () => mounted.current && active.current === request;
    function finish(outcome: 'ready' | 'done', message: string) {
      if (!current()) return;
      if (startedInsideForm) focusOnResult.current = { form, target: outcome === 'ready' ? 'file' : 'refresh' };
      setResult(message);
      setState(outcome);
    }
    // Close the event-to-render gap before reading the file or sending any request.
    started.current = true;
    active.current = request;
    setState('busy');
    setResult('');
    try {
      const prefix = new Uint8Array(await file.slice(0, 8).arrayBuffer());
      if (!current()) return;
      if (!matchesDocumentSignature(mime.data, prefix)) {
        started.current = false;
        finish('ready', 'The file bytes do not match the selected PDF, PNG, or JPEG type.');
        return;
      }
      request.deadline = setTimeout(() => request.controller.abort(), 30_000);
      const response = await fetch(url, {
        method: 'PUT', mode: 'same-origin', credentials: 'same-origin', cache: 'no-store', redirect: 'error',
        headers: { 'Content-Type': mime.data, [DOCUMENT_CONFIRM_HEADER]: 'yes' },
        body: file, signal: request.controller.signal,
      });
      if (!current() || request.controller.signal.aborted) {
        void response.body?.cancel().catch(() => {});
        if (!current()) return;
        throw new Error('Upload confirmation timed out');
      }
      if (response.status === 201) {
        const body: unknown = await response.json();
        if (!current()) return;
        if (request.controller.signal.aborted) throw new Error('Upload confirmation timed out');
        const receipt = documentUploadReceipt.parse(body);
        if (receipt.id !== docId) throw new Error('Unexpected document receipt');
        form.reset();
        finish('done', 'Test file received. The slot is awaiting a scan verdict; it is not available to download.');
      } else {
        // Only explicit body/type rejections allow a correction in this mounted slot.
        const correctable = response.status === 400 || response.status === 413 || response.status === 415;
        if (correctable) started.current = false;
        else form.reset();
        finish(correctable ? 'ready' : 'done',
          statusMessage[response.status] ?? 'Upload could not be confirmed. Refresh the slot before trying again.');
      }
    } catch {
      if (!current()) return;
      form.reset();
      finish('done', 'Upload could not be confirmed. Refresh the slot before trying again.');
    } finally {
      if (request.deadline !== undefined) clearTimeout(request.deadline);
      if (active.current === request) active.current = null;
    }
  }
  return <form className="attendance-roster synthetic-document-upload" aria-label="Upload test file" onSubmit={upload}>
    <fieldset disabled={!hydrated || state !== 'ready'}>
      <p><label>Choose test PDF, PNG, or JPEG (up to 10 MiB) <input ref={uploadField} name="file" type="file" accept="application/pdf,image/png,image/jpeg" required
        aria-describedby={state === 'ready' && result ? 'test-file-upload-result' : undefined}
        onChange={(event) => {
          const confirmation = event.currentTarget.form?.querySelector<HTMLInputElement>('input[name="synthetic"]');
          if (confirmation) confirmation.checked = false;
        }} /></label></p>
      <p><label className="role-checkbox"><input name="synthetic" type="checkbox" value="yes" required />
        I checked this file. It is synthetic and contains no real personal information.
      </label></p>
      <button className="button primary" type="submit">{state === 'busy' ? 'Uploading test file…' : 'Upload to this exact slot'}</button>
    </fieldset>
    {result && <p id="test-file-upload-result" role="status">{result}</p>}
    <p><a ref={refreshLink} href={statusUrl} aria-describedby={state === 'done' ? 'test-file-upload-result' : undefined}>Refresh slot status</a></p>
  </form>;
}
