import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {key,sessionToken} from '../../../../lib/auth';
import {getStockCapability} from '../../../../lib/stock-register-api';
import {stockRegisterUrl} from '../../../../lib/stock-register-contracts';
import {sealStockRegister} from '../../../../lib/stock-register-ticket';
import {listSchoolLowStock,StockLowPageUnavailable} from '../../../../lib/stock-alert-api';
import {STOCK_ALERT_PAGE,stockAlertPath,stockAlertQuery} from '../../../../lib/stock-alert-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {schoolStockAlertAccess} from './access';

export const metadata:Metadata={title:'Internal low-stock alerts',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function SchoolLowStock({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const filter=stockAlertQuery.safeParse(await searchParams);
  if(!filter.success)notFound();
  const {school,token,grants}=await schoolStockAlertAccess((await params).schoolId);
  const {after,item}=filter.data;
  if(item){
    if(!grants.canManage)notFound();
    redirect(stockAlertPath(school.id,item));
  }
  if(after&&!grants.canRead)notFound();
  const all=grants.canRead?await academicView(listSchoolLowStock(token,school.id,after)).catch((error:unknown)=>{
    if(error instanceof StockLowPageUnavailable)return null;
    throw error;
  }):[];
  const rows=all?.slice(0,STOCK_ALERT_PAGE)??[],next=all!==null&&all.length>STOCK_ALERT_PAGE&&rows.at(-1)?.itemId;
  const canReadStock=grants.canRead&&rows.length>0&&school.permissions.includes('inventory.stock.read')&&
    await getStockCapability(token,school.id).then(caps=>caps.canRead).catch(()=>false)&&await sessionToken()===token;
  const stockLinks=canReadStock ? await Promise.all(rows.map(async ({itemId})=>{
    const [history,current]=await Promise.all([
      sealStockRegister(key(),token,school.id,{kind:'ledger',item:itemId}),
      sealStockRegister(key(),token,school.id,{kind:'code-item',item:itemId}),
    ]);
    return {history:stockRegisterUrl(school.id,history),current:stockRegisterUrl(school.id,current)};
  })) : [];
  const format=new Intl.NumberFormat('en');
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Internal low-stock alerts" caption="Private inventory cutoffs">
    <p className="lead">These alerts are visible only in Eduverse. They do not send notifications, place orders or change stock quantities.</p>
    {grants.canRead&&<section className={'panel '+styles.panel} aria-labelledby="low-stock-queue">
      <h2 id="low-stock-queue">Items at or below their cutoff</h2>
      <p>Only active items with a configured cutoff appear. An item still appears when its quantity equals the cutoff. Results may change between pages as stock is updated.</p>
      {all===null?<>
        <p role="alert">Could not verify this low-stock page. No items were shown.</p>
        <p><a href={stockAlertPath(school.id,undefined,after)}>Check this low-stock page again</a></p>
      </>:rows.length?<ul className={styles.items}>{rows.map((row,index)=><li className={styles.item} key={row.itemId}>
        <h3>{row.label}</h3><p>{row.code} · {row.unitLabel}</p>
        <dl>
          <dt className="hint">On hand</dt><dd>{format.format(row.quantity)}</dd>
          <dt className="hint">Low-stock cutoff</dt><dd>{format.format(row.threshold)}</dd>
        </dl>
        <p>{row.quantity===0&&<><strong>Out of stock</strong><span aria-hidden="true"> · </span>{' '}</>}
          {row.quantity===row.threshold ? 'At cutoff' : format.format(row.threshold-row.quantity)+' below cutoff'}</p>
        {stockLinks[index]&&<>
          <p><a href={stockLinks[index].history} aria-label={'Review movement history for '+row.code}>Review movement history</a></p>
          <p><a href={stockLinks[index].current} aria-label={'Check current stock (read only) for '+row.code}>Check current stock (read only)</a></p>
        </>}
        {grants.canManage&&<a href={stockAlertPath(school.id,row.itemId)} aria-label={'Configure cutoff for '+row.code}>Configure cutoff</a>}
      </li>)}</ul>:<p>{after?'No more low-stock alerts on this page.':'No active items with a configured cutoff are at or below it.'}</p>}
      {all!==null&&(after||next)&&<nav className="pagination" aria-label="Low-stock alert pages">
        {after&&<a href={stockAlertPath(school.id)}>First page</a>}
        {next&&<a href={stockAlertPath(school.id,undefined,next)}>Next page</a>}
      </nav>}
    </section>}
    {grants.canManage&&<section className={'panel '+styles.panel} aria-labelledby="known-stock-item">
      <h2 id="known-stock-item">Configure a known item</h2>
      <p>Use only an exact stock item ID already provided for this school. This is not an item search.</p>
      {!grants.canRead&&<p>Your account can configure a known item’s cutoff but cannot see the low-stock queue.</p>}
      <form action={stockAlertPath(school.id)} method="get" className={styles.form} aria-label="Open a known item threshold">
        <label>Known stock item ID<input name="item" required maxLength={36}
          pattern="[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}"
          autoComplete="off"/></label>
        <div><button type="submit" className="button secondary">Open exact configuration</button></div>
      </form>
    </section>}
  </HomeworkFrame>;
}
