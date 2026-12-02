'use client';
import {createContext,useActionState,useContext,useRef,useState,useSyncExternalStore,type ReactNode} from 'react';
import {canteenCategoryInput,canteenDateAllowed,canteenLastDay,canteenMenuDraft,canteenNewCategory,canteenPath,
  sameCanteenContents,type CanteenCapability,type CanteenCategory,type CanteenCategoryContext,type CanteenDraft,type CanteenMenu,
  type CanteenMenuTarget,type CanteenScope} from '../../../../lib/staff-canteen-contracts';
import styles from '../homework/homework.module.css';
import {changeMenuState,saveCategory,saveMenuDraft,saveMenuDraftFromPublished,type CanteenSave} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const locked=(result:CanteenSave)=>['saved','stale','uncertain'].includes(result.kind);

type ReviewPhase='ready'|'pending'|'settled';
type ExactMenuReview={phase:ReviewPhase;run:(before:CanteenSave,action:()=>Promise<CanteenSave>)=>Promise<CanteenSave>};
const ExactMenuReviewContext=createContext<ExactMenuReview|null>(null);

export function CanteenExactMenuReview({children}:{children:ReactNode}){
  const current=useRef<ReviewPhase>('ready');
  const [phase,setPhase]=useState<ReviewPhase>('ready');
  const update=(next:ReviewPhase)=>{current.current=next;setPhase(next);};
  const run:ExactMenuReview['run']=async(before,action)=>{
    if(current.current!=='ready'||locked(before))return before;
    // All actions on this mounted revision share the exact same reservation.
    // The ref changes before the first await, even before controls repaint.
    update('pending');
    let result:CanteenSave|undefined;
    try{
      result=await action();
      return result;
    }finally{
      update(!result||locked(result)?'settled':'ready');
    }
  };
  return <ExactMenuReviewContext.Provider value={{phase,run}}>
    {phase==='pending'&&<p role="status">Checking this reviewed menu change. Other actions on this revision are paused.</p>}
    {phase==='settled'&&<p className="hint">The menu details below are from before the action. Reload the exact menu before making another change.</p>}
    {children}
  </ExactMenuReviewContext.Provider>;
}


function status(result:CanteenSave){
  return <>
    {result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>}
    {result.receipt&&<p className="hint">Receipt: {result.receipt.id} · Revision {result.receipt.revision}</p>}
  </>;
}

export function CategoryForm({school,prior}:{school:string;prior:CanteenCategory|null}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [code,setCode]=useState('');
  const [label,setLabel]=useState(prior?.label??'');
  const [enabled,setEnabled]=useState(prior?.enabled?'enabled':'disabled');
  const [checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<CanteenSave,FormData>(async(_before,form)=>{
    const next=await saveCategory(school,prior,form);setChecked(false);return next;
  },{kind:'idle'});
  const create=canteenNewCategory.safeParse({code,label});
  const edit=canteenCategoryInput.safeParse({label,enabled,expectedRevision:String(prior?.revision)});
  const valid=prior?edit.success&&(edit.data.label!==prior.label||edit.data.enabled!==prior.enabled):create.success;
  return <form action={submit} className={styles.form} aria-label={prior?'Review category settings for '+prior.label:'Review a new meal category'}>
    <fieldset className={styles.form} disabled={!ready||busy||locked(result)}>
      {!prior&&<label>Category code<input name="code" maxLength={32} required value={code} onChange={e=>{setCode(e.target.value);setChecked(false);}}/></label>}
      <label>Category label<input name="label" maxLength={100} required value={label} onChange={e=>{setLabel(e.target.value);setChecked(false);}}/></label>
      {prior&&<label>New drafts and publication<select name="enabled" value={enabled} onChange={e=>{setEnabled(e.target.value);setChecked(false);}}>
        <option value="enabled">Enabled</option><option value="disabled">Disabled</option>
      </select></label>}
      {valid&&<>
        <p className={styles.instructions}>{prior&&edit.success?
          'Review '+prior.code+' revision '+prior.revision+': '+prior.label+' to '+edit.data.label+', new drafting and publication '+enabled+'.':
          create.success?'Review new meal category '+create.data.code+': '+create.data.label+'.':''}</p>
        <p>Changing a category does not change previously published menu snapshots.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={checked} required
          onChange={e=>setChecked(e.target.checked)}/> I confirm this exact meal category change.</label>
      </>}
      <button type="submit" className="button primary" disabled={!valid||!checked}>{busy?'Checking…':prior?'Save reviewed category settings':'Create reviewed meal category'}</button>
    </fieldset>
    {status(result)}
    {locked(result)&&<p><a href={canteenPath(school)}>Reload meal categories</a></p>}
  </form>;
}

export function CanteenMenuDraftForm({scope,category,prior,caps,canRead,foodSource}:{scope:CanteenScope;category:CanteenCategoryContext;
  caps:CanteenCapability;canRead:boolean}&({prior:CanteenMenu;foodSource?:never}|{prior:null;foodSource?:CanteenMenu})){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [day,setDay]=useState(prior?.servingOn??'');
  const [startsAt,setStart]=useState(prior?.startsAt??'');
  const [endsAt,setEnd]=useState(prior?.endsAt??'');
  const [foodsText,setFoods]=useState((prior??foodSource)?.foods.join('\n')??'');
  const [preview,setPreview]=useState<CanteenDraft|null>(null);
  const [checked,setChecked]=useState(false);
  const sharedReview=useContext(ExactMenuReviewContext);
  const [result,submit,busy]=useActionState<CanteenSave,FormData>(async(before,form)=>{
    const save=async()=>{
      const next=foodSource?await saveMenuDraftFromPublished(scope,category,foodSource,caps.timezone,preview,form):
        await saveMenuDraft(scope,category,prior,caps.timezone,preview,form);
      setChecked(false);return next;
    };
    return sharedReview?sharedReview.run(before,save):locked(before)?before:save();
  },{kind:'idle'});
  const reviewLocked=Boolean(sharedReview&&sharedReview.phase!=='ready');
  const valid=canteenMenuDraft.safeParse({servingOn:day,startsAt,endsAt,foods:foodsText.split(/\r?\n/)});
  const repeatedDay=Boolean(foodSource&&day===foodSource.servingOn);
  const canPreview=valid.success&&!repeatedDay&&canteenDateAllowed(valid.data.servingOn,caps.schoolToday)&&
    (!prior||prior.timezone!==caps.timezone||prior.categoryLabel!==category.label||!sameCanteenContents(prior,valid.data));
  return <>
    {!preview&&<fieldset className={styles.form} disabled={!ready||busy||reviewLocked||locked(result)}>
      <legend>{prior?'Edit exact draft schedule':'Draft food names and service time'}</legend>
      <p>{caps.guidance}</p>
      {foodSource&&<p>Food names start from the published menu for {foodSource.servingOn}. Review and adjust the names, then choose a different date and enter new times below.</p>}
      {prior?<p>Serving date is fixed at {prior.servingOn}; only draft times and food names can change.</p>:
        <label>Serving date<input type="date" min={caps.schoolToday} max={canteenLastDay(caps.schoolToday)} required value={day} onChange={e=>setDay(e.target.value)}/></label>}
      {repeatedDay&&<p role="alert">Choose a different serving date from the source menu.</p>}
      <label>Serving start<input type="time" required value={startsAt} onChange={e=>setStart(e.target.value)}/></label>
      <label>Serving end<input type="time" required value={endsAt} onChange={e=>setEnd(e.target.value)}/></label>
      <label>Food names, one per line<textarea rows={5} required maxLength={971} value={foodsText} onChange={e=>setFoods(e.target.value)}/></label>
      <p className="hint">Enter up to 12 different plain food names. These are school-local times ({caps.timezone}), not the time on your device.
        Use a later end time on the same date. The server rejects missing or ambiguous local hours and checks the actual duration.</p>
      {prior&&prior.timezone!==caps.timezone&&<p>The draft was saved under {prior.timezone}. Saving a reviewed edit uses the current school timezone, {caps.timezone}.</p>}
      <button type="button" className="button primary" disabled={!canPreview} onClick={()=>{
        if(valid.success){setChecked(false);setPreview(valid.data);}
      }}>Review menu draft</button>
    </fieldset>}
    {preview&&<form action={submit} className={styles.form} aria-label="Save reviewed menu draft">
      <fieldset className={styles.form} disabled={!ready||busy||reviewLocked||locked(result)}>
        <legend>Review exact menu draft</legend>
        <p className={styles.instructions}>{category.label} ({category.id}) · {preview.servingOn} · {preview.startsAt} to {preview.endsAt} ({caps.timezone})
          {prior?' · Current revision '+prior.revision:''}</p>
        <ul>{preview.foods.map(food=><li key={food}>{food}</li>)}</ul>
        {foodSource&&<p>Only the food names started from the source. The published menu for {foodSource.servingOn} stays unchanged.</p>}
        <p>Saving does not publish the menu or send a notice.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" checked={checked} required
          onChange={e=>setChecked(e.target.checked)}/> I confirm this exact category, school-local schedule and list of food names.</label>
        <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':'Save reviewed menu draft'}</button>
        <button type="button" className="button secondary" onClick={()=>{setChecked(false);setPreview(null);}}>Back to editing</button>
      </fieldset>
      {status(result)}
      {result.receipt&&canRead&&<p><a href={canteenPath(scope.schoolId,scope.categoryId,result.receipt.id)}>Open saved menu draft</a></p>}
      {locked(result)&&!result.receipt&&<p><a href={canteenPath(scope.schoolId,scope.categoryId,prior?.id)}>
        {foodSource?'Check this category before trying again':'Verify this category or menu first'}</a></p>}
    </form>}
  </>;
}

export function CanteenTransitionForm({scope,category,menu,target}:{scope:CanteenScope;category:CanteenCategoryContext;menu:CanteenMenu;target:CanteenMenuTarget}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const sharedReview=useContext(ExactMenuReviewContext);
  const [result,submit,busy]=useActionState<CanteenSave,FormData>(async(before,form)=>{
    const save=async()=>{
      const next=await changeMenuState(scope,category,menu,form);setChecked(false);return next;
    };
    return sharedReview?sharedReview.run(before,save):save();
  },{kind:'idle'});
  const publish=target==='PUBLISHED',label=publish?'Publish reviewed menu':menu.state==='DRAFT'?'Abandon reviewed draft':'Withdraw reviewed published menu';
  return <form action={submit} className={styles.form} aria-label={label}>
    <fieldset className={styles.form} disabled={!ready||busy||(sharedReview!==null&&sharedReview.phase!=='ready')||locked(result)}>
      <legend>{label}</legend>
      <input type="hidden" name="target" value={target}/>
      <p className={styles.instructions}>Menu {menu.id} · Revision {menu.revision} · {menu.servingOn} · {menu.startsAt} to {menu.endsAt} ({menu.timezone}).</p>
      <p>{publish?'Publish the displayed food names and schedule to active school members only. The current category name '+category.label+
        ' is captured when publishing. A different staff member from the author and last editor must publish. No notice is sent.':
        'Withdrawal is permanent. A withdrawn menu is not visible to members. It does not send a notice.'}</p>
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
        onChange={e=>setChecked(e.target.checked)}/> I confirm this exact menu, current revision and school-local schedule.</label>
      <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':label}</button>
    </fieldset>
    {status(result)}
    {locked(result)&&<p><a href={canteenPath(scope.schoolId,scope.categoryId,menu.id)}>Reload exact menu</a></p>}
  </form>;
}
