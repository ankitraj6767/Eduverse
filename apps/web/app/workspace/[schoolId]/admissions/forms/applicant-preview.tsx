import {applicantQuestionLabels} from '../../../../../lib/applicant-question-labels';
import type {ManagedForm} from '../../../../../lib/managed-admission-form-contracts';
import styles from './forms.module.css';

export function SavedApplicantPreview({item,qualifiedTitle}:{item:ManagedForm;qualifiedTitle?:string}) {
  if(item.enabled)return null;
  const prefix='applicant-preview-'+item.id,labels=applicantQuestionLabels(item.questions);
  return <details className={styles.status}>
    <summary aria-label={qualifiedTitle?'Preview applicant layout for '+qualifiedTitle:undefined}>Preview applicant layout</summary>
    <section className={'academic-form '+styles.preview} aria-labelledby={prefix+'-heading'}>
      <h4 id={prefix+'-heading'}>{item.title}: private applicant preview</h4>
      <p className="hint">This shows the saved form fields and choices. Intake is closed and no application can be submitted here.</p>
      {item.guidance&&<p>{item.guidance}</p>}
      <fieldset disabled className="academic-fields" aria-label="Applicant information preview">
        <div><label htmlFor={prefix+'-name'}>Applicant name</label>
          <input id={prefix+'-name'} type="text" disabled autoComplete="off"/></div>
        {item.questions.map(({key,options,required},index)=><div key={key}>
          <label htmlFor={prefix+'-q-'+key}>{labels[index]}</label>
          <select id={prefix+'-q-'+key} disabled required={required} defaultValue="">
            <option value="">Select an option</option>
            {options.map(value=><option key={value} value={value}>{value}</option>)}
          </select>
          <ol className={styles.messages} aria-label={'Choices for '+labels[index]}>
            {options.map(value=><li key={value}>{value}</li>)}
          </ol>
        </div>)}
      </fieldset>
    </section>
  </details>;
}
