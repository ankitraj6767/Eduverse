'use client';

import { useActionState, useEffect, useState } from 'react';
import type { ModuleSetting } from '../../../../lib/school-modules';
import { changeModule, type ModuleState } from './actions';

export function ModuleForm({ school, module, label }: {school: string; module: ModuleSetting; label: string}) {
  const [state, act, sending] = useActionState<ModuleState, FormData>(
    async (previous, form) => previous.kind === 'uncertain' ? previous : changeModule(school, module.key, previous, form),
    {kind: 'idle'},
  );
  const [ready, setReady] = useState(false);
  useEffect(() => setReady(true), []);
  const saved = state.setting && state.setting.revision > module.revision ? state.setting : module;
  const current = saved.enabled ? 'true' : 'false';
  const mustReload = state.kind === 'conflict' || state.kind === 'uncertain';
  return <section className="panel" aria-labelledby={'title-' + module.key}>
    <h2 id={'title-' + module.key}>{label}</h2>
    <p className="hint">Turning a module off blocks access for this school. Existing records are kept.</p>
    <form action={act} className="academic-form">
      <input type="hidden" name="revision" value={saved.revision} />
      <fieldset className="academic-fields" disabled={!ready || sending || mustReload} aria-label={label + ' options'}>
        <div><label htmlFor={'config-' + module.key}>{label} status</label>
          <select key={saved.revision} id={'config-' + module.key} name="enabled" defaultValue={current}>
            <option value="true">Enabled</option><option value="false">Disabled</option>
          </select></div>
      </fieldset>
      <button type="submit" disabled={!ready || sending || mustReload} className="button">
        {sending ? 'Saving…' : 'Save ' + label.toLowerCase() + ' settings'}
      </button>
      {state.message && <p className={state.kind === 'success' ? 'success' : 'alert'}
        role={state.kind === 'success' ? 'status' : 'alert'}>{state.message}</p>}
      {mustReload && <button type="button" className="button secondary" onClick={() => window.location.reload()}>Reload settings</button>}
    </form>
    {!mustReload&&!sending&&<p><a className="button secondary" href={'/workspace/'+school+'/modules/reviewed-change?'+new URLSearchParams({module:module.key})}>
      Review exact {label.toLowerCase()} toggle
    </a></p>}
  </section>;
}
