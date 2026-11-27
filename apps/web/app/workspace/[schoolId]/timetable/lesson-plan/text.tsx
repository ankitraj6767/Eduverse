import type {LessonPlanInput} from '../../../../../lib/dated-lesson-plan-contracts';
import styles from './lesson.module.css';

export function LessonPlanText({text}:{text:LessonPlanInput}){
  return <div className={styles.text}>
    <p><strong>Objective:</strong> {text.objective}</p>
    <ol aria-label="Ordered activities">{text.activities.map((activity,index)=><li key={index}>{activity}</li>)}</ol>
    {text.wrapUp&&<p><strong>Wrap-up:</strong> {text.wrapUp}</p>}
  </div>;
}
