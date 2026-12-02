'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {hostelInventoryPath,type HostelKind,type HostelRecord} from '../../../../lib/hostel-inventory-contracts';
import styles from '../homework/homework.module.css';
import {saveReviewedHostelInventory,type HostelSave} from './actions';

const subscribeToHydration=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;

export function HostelInventoryForm({school,parts,kind,row,includeInactive}:{school:string;parts:string[];kind:HostelKind;row?:HostelRecord;includeInactive:boolean}){
  // Native input can change before React attaches the exact review handlers.
  const ready=useSyncExternalStore(subscribeToHydration,clientReady,serverReady);
  const [state,submit,pending]=useActionState<HostelSave,FormData>(
    (_state,data)=>saveReviewedHostelInventory(school,parts,row?'update':'create',includeInactive,data),{kind:'idle'});
  const [confirmed,setConfirmed]=useState(false);
  const disabled=!ready||pending||state.kind==='reload'||state.kind==='saved';
  return <section className={'panel '+styles.panel} aria-label={row?'Update '+kind:'Add '+kind}>
    <h2>{row?'Update '+kind:'Add '+kind}</h2>
    {row?<p>Code <strong>{row.code}</strong> is permanent.</p>:<p>Use a permanent inventory code. Do not enter a person’s name.</p>}
    <form action={submit} className={styles.form}>
      <fieldset disabled={disabled} className={styles.form} onChange={event=>{
        const target=event.target;
        if(!(target instanceof HTMLInputElement)||target.name!=='confirmed')setConfirmed(false);
      }}>
        {!row&&<label>{kind==='building'?'Building':kind==='room'?'Room':'Bed'} code<input name="code" required maxLength={32} autoComplete="off"/></label>}
        {kind!=='bed'&&<label>Display label<input name="label" required maxLength={120} defaultValue={row&&'label' in row?row.label:undefined} autoComplete="off"/></label>}
        {kind==='room'&&<>
          <label>Floor label<input name="floorLabel" required maxLength={40} defaultValue={row&&'floorLabel' in row?row.floorLabel:undefined} autoComplete="off"/></label>
          <label>Bed capacity<input name="capacity" type="number" required min={1} max={30} step={1} defaultValue={row&&'capacity' in row?row.capacity:undefined}/></label>
          <p>Capacity cannot be lower than the number of active beds.</p>
        </>}
        {row&&<>
          <input type="hidden" name="expectedRevision" value={row.revision}/>
          {includeInactive?<label>Status<select name="active" defaultValue={row.active?'active':'inactive'}>
            <option value="active">Active</option><option value="inactive">Inactive</option>
          </select></label>:<><input type="hidden" name="active" value="active"/>
            <p><a href={hostelInventoryPath(school,parts,{includeInactive:true})}>Review status changes for this {kind}</a></p></>}
          {kind!=='bed'&&<p>Disabling this {kind} hides its descendants from active-only views, without changing their own status.</p>}
        </>}
        <label><input name="confirmed" value="yes" type="checkbox" required checked={confirmed} onChange={event=>setConfirmed(event.target.checked)}/> I reviewed and confirm these details for this exact {kind}.</label>
        <button type="submit" className="button" disabled={!confirmed}>{pending?'Saving…':row?'Save reviewed details':'Create active '+kind}</button>
      </fieldset>
      <p role={state.kind==='error'||state.kind==='reload'?'alert':'status'}>{state.message}</p>
      {(state.kind==='reload'||state.kind==='saved')&&<a href={hostelInventoryPath(school,parts,{includeInactive:includeInactive||Boolean(row)})}>Reload this inventory location</a>}
    </form>
  </section>;
}
