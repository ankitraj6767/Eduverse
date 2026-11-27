import type {Metadata} from 'next';
import {eventCapacityId,eventCapacityPath} from '../../../../lib/event-capacity-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {eventCapacityAccess} from './access';

export const metadata:Metadata={title:'Event seat capacity',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function EventCapacityLanding({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<{event?:string|string[]}>}){
  const {school}=await eventCapacityAccess((await params).schoolId);
  const raw=(await searchParams).event;
  const event=eventCapacityId.safeParse(raw);
  const path=eventCapacityPath(school.id);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School calendar" title="Event seat capacity">
    <p className="lead">Use the exact known ID of a published event. This workspace does not list attendees, change calendar records or send notices.</p>
    <section className="panel" aria-labelledby="capacity-find-title">
      <h2 id="capacity-find-title">Open a published event</h2>
      <form action={path} method="get" className={styles.form}>
        <label>Known event ID<input name="event" maxLength={36} autoComplete="off" required defaultValue={event.success?event.data:undefined}/></label>
        <button type="submit" className="button secondary">Check event ID</button>
      </form>
      {raw!==undefined&&!event.success&&<p role="alert">Enter the exact published event UUID.</p>}
      {event.success&&<p><a className="button secondary" href={eventCapacityPath(school.id,event.data)}>Open exact event capacity</a></p>}
    </section>
  </HomeworkFrame>;
}
