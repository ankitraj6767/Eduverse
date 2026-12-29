import assert from 'node:assert/strict';
import test from 'node:test';
import {CANTEEN_CONFIGURE,CANTEEN_DRAFT,CANTEEN_PUBLISH,canteenDateAllowed,canteenGrants,canteenLastDay,canteenMenu,
  canteenMenuDraft,canteenNewCategory,canteenPath,menuTargetAllowed,parseCanteenMenuPage,sameCanteenReview} from '../lib/staff-canteen-contracts.ts';

const id='bda0b535-3670-4830-87f9-efe6c106b116';
const today='2090-01-10',timezone='Asia/Kolkata';
const menu={id,state:'DRAFT',revision:2,categoryLabel:'Fictional lunch',servingOn:'2090-01-11',startsAt:'11:20',
  endsAt:'13:35',timezone,foods:['Fictional soup','Fictional bread']};
test('canteen grants are independent and known draft and publication transitions are distinct',()=>{
  const cap={canRead:true,canConfigureCategories:true,canDraft:true,canPublish:true,schoolToday:today,timezone,guidance:'Food names only'};
  const draft=canteenGrants([CANTEEN_DRAFT],cap);
  const publish=canteenGrants([CANTEEN_PUBLISH],cap);
  assert.deepEqual(draft,{canRead:false,canConfigureCategories:false,canDraft:true,canPublish:false});
  assert.equal(canteenGrants([CANTEEN_CONFIGURE],cap).canRead,false);
  assert.equal(menuTargetAllowed(draft,'DRAFT','WITHDRAWN'),true);
  assert.equal(menuTargetAllowed(draft,'DRAFT','PUBLISHED'),false);
  assert.equal(menuTargetAllowed(draft,'PUBLISHED','WITHDRAWN'),false);
  assert.equal(menuTargetAllowed(publish,'PUBLISHED','WITHDRAWN'),true);
  assert.equal(menuTargetAllowed(publish,'WITHDRAWN','PUBLISHED'),false);
});
test('school-local dates are bounded and wall time and names are canonical without browser timezone guess',()=>{
  assert.equal(canteenLastDay(today),'2090-04-10');
  assert.equal(canteenLastDay('9999-12-31'),'9999-12-31');
  assert.equal(canteenDateAllowed('2090-04-10',today),true);
  assert.equal(canteenDateAllowed('2090-04-11',today),false);
  assert.equal(canteenMenuDraft.safeParse(menu).success,true);
  for(const patch of [{startsAt:'2:00'},{startsAt:'23:50',endsAt:'00:10'},{foods:['Rice',' rice ']},{foods:['Dish\nExtras']}]){
    assert.equal(canteenMenuDraft.safeParse({...menu,...patch}).success,false);
  }
  assert.deepEqual(canteenNewCategory.parse({code:' school_lunch ',label:'Lunch'}),{code:'SCHOOL_LUNCH',label:'Lunch'});
  assert.throws(()=>canteenPath(id,'../../menus'));
});
test('review includes saved serving name, original timezone, ordered foods, exact dates and revision',()=>{
  const original=canteenMenu.parse({...menu,actor:'private',price:99});
  assert.equal('actor' in original,false);
  assert.equal('price' in original,false);
  assert.equal(sameCanteenReview(original,{...original,revision:3}),false);
  assert.equal(sameCanteenReview(original,{...original,timezone:'Europe/London'}),false);
  assert.equal(sameCanteenReview(original,{...original,startsAt:'11:25'}),false);
  assert.equal(sameCanteenReview(original,{...original,foods:[...original.foods].reverse()}),false);
});

test('canteen list confirmation distinguishes verified empty from malformed or out-of-order data',()=>{
  const second={...menu,id:'cda0b535-3670-4830-87f9-efe6c106b116'};
  assert.deepEqual(parseCanteenMenuPage([]),[]);
  assert.deepEqual(parseCanteenMenuPage([menu,second]),[menu,second]);
  assert.deepEqual(parseCanteenMenuPage([second],id),[second]);
  for(const raw of [null,{},[null],[{...menu,state:'UNKNOWN'}],[menu,menu],[second,menu],Array(22).fill(menu)]){
    assert.equal(parseCanteenMenuPage(raw),null);
  }
  assert.equal(parseCanteenMenuPage([menu],id),null);
  assert.equal(parseCanteenMenuPage([menu],second.id),null);
  assert.equal(parseCanteenMenuPage([],'invalid'),null);
});
