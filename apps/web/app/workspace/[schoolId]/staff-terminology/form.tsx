'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {CLASS_TERMINOLOGY,SECTION_TERMINOLOGY,sameStaffTerminologyProfile,staffTerminologyPath,terminologyClassTerm,
  terminologyProfile,terminologySectionTerm,terminologyPreview,type StaffTerminologyLabels,type StaffTerminologyView}
  from '../../../../lib/staff-terminology-contracts';
import styles from '../homework/homework.module.css';
import {saveReviewedStaffTerminology,type TerminologySave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;

export function StaffTerminologyLabelsView({labels}:{labels:StaffTerminologyLabels}){
  return <dl className="summary-grid">
    <div><dt>One class</dt><dd>{labels.classSingular}</dd></div>
    <div><dt>Multiple classes</dt><dd>{labels.classPlural}</dd></div>
    <div><dt>One section</dt><dd>{labels.sectionSingular}</dd></div>
    <div><dt>Multiple sections</dt><dd>{labels.sectionPlural}</dd></div>
  </dl>;
}
export function StaffTerminologyForm({school,prior}:{school:string;prior:StaffTerminologyView}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [currentClass,setClass]=useState(prior.profile.classTerm);
  const [currentSection,setSection]=useState(prior.profile.sectionTerm);
  const [checking,setChecking]=useState(false);
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<TerminologySave,FormData>(async(_prior,form)=>{
    const next=await saveReviewedStaffTerminology(school,prior,form);setChecked(false);return next;
  },{kind:'idle'});
  const proposed={classTerm:currentClass,sectionTerm:currentSection};
  const usable=terminologyProfile.safeParse(proposed).success&&!sameStaffTerminologyProfile(proposed,prior.profile);
  const locked=['saved','stale','uncertain'].includes(result.kind);
  return <>
    {!checking&&<fieldset className={styles.form} disabled={!ready||busy||locked}>
      <legend>Choose approved staff display terms</legend>
      <label>Class term<select value={currentClass} onChange={event=>{
        const value=terminologyClassTerm.safeParse(event.target.value);if(value.success)setClass(value.data);
      }}>
        {terminologyClassTerm.options.map(value=><option value={value} key={value}>{CLASS_TERMINOLOGY[value][0]}</option>)}
      </select></label>
      <label>Section term<select value={currentSection} onChange={event=>{
        const value=terminologySectionTerm.safeParse(event.target.value);if(value.success)setSection(value.data);
      }}>
        {terminologySectionTerm.options.map(value=><option value={value} key={value}>{SECTION_TERMINOLOGY[value][0]}</option>)}
      </select></label>
      <button type="button" className="button primary" disabled={!usable}
        onClick={()=>{setChecked(false);setChecking(true);}}>Review exact terminology changes</button>
    </fieldset>}
    {checking&&<form action={submit} className={styles.form} aria-label="Save reviewed staff academic terminology">
      <fieldset className={styles.form} disabled={!ready||busy||locked}>
        <legend>Review exact staff display terms</legend>
        <input name="classTerm" type="hidden" value={currentClass}/>
        <input name="sectionTerm" type="hidden" value={currentSection}/>
        <p className={styles.instructions}>School locale {prior.schoolLocale} · Terminology revision {prior.revision} ·
          {' '}Store {CLASS_TERMINOLOGY[currentClass][0]} and {SECTION_TERMINOLOGY[currentSection][0]}.</p>
        <p>Effective staff academic labels for the current school locale:</p>
        <StaffTerminologyLabelsView labels={terminologyPreview(proposed,prior.appliesToLocale)}/>
        {!prior.appliesToLocale&&<p>These choices are retained, but will not replace the built-in labels in the current school locale.</p>}
        <p>Only approved text labels change on the staff Academics class screen. This does not translate content or rename records.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={checked} required
          onChange={event=>setChecked(event.target.checked)}/> I confirm these exact choices for this school locale and revision.</label>
        <button className="button primary" type="submit" disabled={!checked}>{busy?'Checking…':'Save reviewed display terms'}</button>
        <button className="button secondary" type="button" onClick={()=>{setChecked(false);setChecking(false);}}>Back to choices</button>
      </fieldset>
      {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
      {locked&&<p><a href={staffTerminologyPath(school)}>Reload exact staff terminology</a></p>}
    </form>}
  </>;
}
