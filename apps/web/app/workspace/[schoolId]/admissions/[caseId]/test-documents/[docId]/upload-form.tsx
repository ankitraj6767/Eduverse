'use client';

import { useRef, useState, useSyncExternalStore, type FormEvent } from 'react';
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
export function SyntheticUploadForm({ url, docId, statusUrl }: { url: string; docId: string; statusUrl: string }) {
  const hydrated = useSyncExternalStore(subscribe, () => true, () => false);
  const started = useRef(false);
  const [result, setResult] = useState('');
  const [state, setState] = useState<'ready' | 'busy' | 'done'>('ready');
  async function upload(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!hydrated || started.current || state !== 'ready') return;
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
    // Close the event-to-render gap before reading the file or sending any request.
    started.current = true;
    setState('busy');
    setResult('');
    try {
      if (!matchesDocumentSignature(mime.data, new Uint8Array(await file.slice(0, 8).arrayBuffer()))) {
        setResult('The file bytes do not match the selected PDF, PNG, or JPEG type.');
        started.current = false;
        setState('ready');
        return;
      }
      const response = await fetch(url, {
        method: 'PUT', mode: 'same-origin', credentials: 'same-origin', cache: 'no-store', redirect: 'error',
        headers: { 'Content-Type': mime.data, [DOCUMENT_CONFIRM_HEADER]: 'yes' },
        body: file, signal: AbortSignal.timeout(30_000),
      });
      if (response.status === 201) {
        const receipt = documentUploadReceipt.parse(await response.json());
        if (receipt.id !== docId) throw new Error('Unexpected document receipt');
        form.reset();
        setState('done');
        setResult('Test file received. The slot is awaiting a scan verdict; it is not available to download.');
      } else {
        // Only explicit body/type rejections allow a correction in this mounted slot.
        const correctable = response.status === 400 || response.status === 413 || response.status === 415;
        if (correctable) started.current = false;
        else form.reset();
        setState(correctable ? 'ready' : 'done');
        setResult(statusMessage[response.status] ?? 'Upload could not be confirmed. Refresh the slot before trying again.');
      }
    } catch {
      form.reset();
      setState('done');
      setResult('Upload could not be confirmed. Refresh the slot before trying again.');
    }
  }
  return <form className="attendance-roster synthetic-document-upload" aria-label="Upload test file" onSubmit={upload}>
    <fieldset disabled={!hydrated || state !== 'ready'}>
      <p><label>Choose test PDF, PNG, or JPEG (up to 10 MiB) <input name="file" type="file" accept="application/pdf,image/png,image/jpeg" required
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
    <p><a href={statusUrl} aria-describedby={state === 'done' ? 'test-file-upload-result' : undefined}>Refresh slot status</a></p>
  </form>;
}
