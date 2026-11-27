'use client';
import {useActionState,useState} from 'react';
import {stockAlertPath,stockThresholdInput,type StockThresholdReceipt} from '../../../../lib/stock-alert-contracts';
import styles from '../homework/homework.module.css';
import {saveReviewedStockThreshold,type ThresholdSave} from './actions';

export function ReviewedStockThreshold({school,row}:{school:string;row:StockThresholdReceipt}){
  const [mode,setMode]=useState('');
  const [value,setValue]=useState('');
  const [consent,setConsent]=useState(false);
  const [state,submit,busy]=useActionState<ThresholdSave,FormData>(async(_prior,form)=>{
    const result=await saveReviewedStockThreshold(school,row,form);setConsent(false);return result;
  },{kind:'idle'});
  const target=stockThresholdInput.safeParse(mode==='set'?{mode,value}:{mode});
  const update=target.success&&target.data!==row.threshold;
  const finished=state.kind==='changed'||state.kind==='saved';
  return <form className={styles.form} action={submit} aria-label="Review exact low-stock threshold">
    <fieldset className={styles.form} disabled={busy||finished}>
      <label>Threshold action<select name="mode" required value={mode} onChange={event=>{
        setMode(event.target.value);setConsent(false);
      }}>
        <option value="">Choose an action</option><option value="set">Set a numeric cutoff</option>
        <option value="disable">Disable the cutoff</option>
      </select></label>
      {mode==='set'&&<label>Cutoff (whole units)<input type="text" name="threshold" inputMode="numeric" maxLength={10} required value={value}
        onChange={event=>{setValue(event.target.value);setConsent(false);}}/></label>}
      {mode==='set'&&value&&!target.success&&<p>Enter a whole number from 0 to 1,000,000,000.</p>}
      {target.success&&<p className={styles.instructions}><strong>Review:</strong> {target.data===null?'Disable the cutoff':
        'Set the cutoff to '+target.data.toLocaleString('en')} for item {row.itemId}, revision {row.revision}.</p>}
      {target.success&&!update&&<p>This would not change the current configuration.</p>}
      {update&&<label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={consent}
        onChange={event=>setConsent(event.target.checked)}/> I confirm this exact item, revision and cutoff change.</label>}
      <button className="button primary" type="submit" disabled={!update||!consent}>{busy?'Checking…':
        mode==='disable'?'Disable reviewed cutoff':'Save reviewed cutoff'}</button>
    </fieldset>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {finished&&<p><a href={stockAlertPath(school,row.itemId)}>Reload exact configuration</a></p>}
  </form>;
}
