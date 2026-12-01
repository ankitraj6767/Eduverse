import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {exactStockThreshold} from '../../../../../lib/stock-alert-api';
import {stockAlertId,stockAlertPath} from '../../../../../lib/stock-alert-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {schoolStockAlertAccess} from '../access';
import {ReviewedStockThreshold} from '../threshold-form';

export const metadata:Metadata={title:'Exact low-stock cutoff',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function StockThreshold({params,searchParams}:{params:Promise<{schoolId:string;itemId:string}>;
  searchParams?:Promise<{view?:string|string[]}>}){
  const {schoolId,itemId}=await params,id=stockAlertId.safeParse(itemId);
  if(!id.success)notFound();
  const {school,token}=await schoolStockAlertAccess(schoolId,'canManage');
  const row=await academicView(exactStockThreshold(token,school.id,id.data));
  // Presentation only. The existing exact threshold read does not prove item status.
  const readOnly=(await searchParams)?.view==='read-only';
  const format=new Intl.NumberFormat('en');
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Exact low-stock cutoff" caption="Private threshold configuration">
    <p><a href={stockAlertPath(school.id)}>Back to low-stock alerts</a></p>
    <section className={'panel '+styles.panel} aria-label="Current exact threshold">
      <h2>Current configuration</h2>
      <p className={styles.instructions}>Stock item reference: {row.itemId}.</p>
      <p>{row.threshold===null?'No active cutoff.':'Cutoff: '+format.format(row.threshold)+'.'} Revision {row.revision}.</p>
      <p>Zero triggers an alert only when none remain. Disabling the cutoff stops this item from appearing. Retired items keep their configuration history but cannot be changed.</p>
    </section>
    {readOnly?<p>Read-only view. No changes are offered here.</p>:row.revision<Number.MAX_SAFE_INTEGER?<section className={'panel '+styles.panel} aria-label="Review a cutoff change">
      <h2>Review and confirm a change</h2>
      <ReviewedStockThreshold key={row.itemId+':'+row.revision} school={school.id} row={row}/>
    </section>:<p>The last available revision was used. No changes are available.</p>}
  </HomeworkFrame>;
}
