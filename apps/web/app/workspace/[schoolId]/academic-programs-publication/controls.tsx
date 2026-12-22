'use client';

import {useActionState} from 'react';
import {applyReviewedProgramsPublication,type ProgramsPublicationResult} from './actions';
import type {ProgramsPublicationAction} from '../../../../lib/academic-programs-publication-contracts';

const results={
  reload:'This action is no longer available as reviewed. Reload this page before deciding again.',
  uncertain:'The change could not be confirmed. Reload this page to check its current status. Nothing was retried.',
  published:'The reviewed draft was published and the publication was confirmed.',
  withdrawn:'The reviewed publication was withdrawn and the withdrawal was confirmed.',
};

export function ProgramsPublicationControl({school,ticket,action}:{school:string,ticket:string,action:ProgramsPublicationAction}) {
  const [state,submit,pending]=useActionState(applyReviewedProgramsPublication.bind(null,school,ticket),{kind:'idle'} as ProgramsPublicationResult);
  if(state.kind!=='idle')return <p role="status">{results[state.kind]} <a
    href={'/workspace/'+school+'/academic-programs-publication'}>Reload publication review</a></p>;
  const publish=action==='publish';
  return <form action={submit}>
    <label><input required type="checkbox" name="confirmed" value="yes" disabled={pending}/> {publish
      ?'I reviewed this draft and confirm making it public.'
      :'I reviewed the current published revision and confirm withdrawing it.'}</label>
    <p><button className="button" disabled={pending}>{publish?'Publish reviewed draft':'Withdraw published revision'}</button></p>
  </form>;
}
