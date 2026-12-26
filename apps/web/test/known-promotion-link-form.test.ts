import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import type {PromotionLinkResult} from '../lib/known-promotion-link.ts';

const external=createRequire(import.meta.url);
const stamp='2031-05-06T10:20:30.123456+05:30';
function delayed(){
  let resolve:(result:PromotionLinkResult)=>void=()=>{throw Error('fixture not started');};
  const promise=new Promise<PromotionLinkResult>(done=>{resolve=done;});
  return {promise,finish:resolve};
}
function mount(){
  const file=new URL('../app/workspace/[schoolId]/academics/placement-provenance/known-link-form.tsx',import.meta.url);
  const compiled=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX,esModuleInterop:true}});
  assert.deepEqual(compiled.diagnostics,[]);
  const states:unknown[]=[],refs:Array<{current:unknown}>=[],calls:string[]=[];
  let si=0,ri=0,mounted=false,cleanup:(()=>void)|undefined;
  let now=1_800_000_000_000,mono=0,visibility='visible',timerId=0;
  const events=new Map<string,()=>void>(),timers=new Map<number,{run:()=>void,at:number}>();
  const handlers=new Map<string,(event?:unknown)=>void>();
  const held=delayed();
  const exports={} as typeof import('../app/workspace/[schoolId]/academics/placement-provenance/known-link-form.tsx');
  const element=external('react/jsx-runtime');
  const capture=(type:unknown,props:Record<string,unknown>,key:unknown,kind:'jsx'|'jsxs')=>{
    if(type==='input')handlers.set(props.type==='checkbox'?'confirm':'target',props.onChange as (event?:unknown)=>void);
    if(type==='button')handlers.set(props.children==='Clear'?'clear':'verify',props.onClick as (event?:unknown)=>void);
    return element[kind](type,props,key);
  };
  const listen=(name:string,handler:()=>void)=>{events.set(name,handler);};
  const unlisten=(name:string,handler:()=>void)=>{if(events.get(name)===handler)events.delete(name);};
  compileFunction(compiled.outputText,['require','exports','window','document','Date','performance','setTimeout','clearTimeout'])((name:string)=>{
    if(name==='react')return {...external('react'),
      useState:(initial:unknown)=>{const index=si++;if(!(index in states))states[index]=initial;
        return [states[index],(next:unknown)=>{states[index]=next;}];},
      useRef:(initial:unknown)=>refs[ri++]??={current:initial},
      useEffect:(effect:()=>()=>void)=>{if(!mounted){mounted=true;cleanup=effect();}},
    };
    if(name==='react/jsx-runtime')return {...element,jsx:(type:unknown,p:Record<string,unknown>,key:unknown)=>capture(type,p,key,'jsx'),
      jsxs:(type:unknown,p:Record<string,unknown>,key:unknown)=>capture(type,p,key,'jsxs')};
    return external(name);
  },exports,{addEventListener:listen,removeEventListener:unlisten},
  {get visibilityState(){return visibility;},addEventListener:listen,removeEventListener:unlisten},
  {now:()=>now},{now:()=>mono},
  (run:()=>void,delay:number)=>{const id=++timerId;timers.set(id,{run,at:mono+delay});return id;},
  (id:number)=>timers.delete(id));
  const read=async(link:string)=>{calls.push(link);return held.promise;};
  const render=()=>{si=0;ri=0;handlers.clear();return renderToStaticMarkup(createElement(exports.KnownPromotionLinkForm,{read}));};
  const click=(name:string,event?:unknown)=>{const handle=handlers.get(name);assert.ok(handle);handle(event);};
  return {calls,timers,render,click,finish(value:PromotionLinkResult){held.finish(value);},prepare(){
    render();click('target',{currentTarget:{value:'https://fictional.example/opaque-synthetic-selection'}});
    render();click('confirm',{currentTarget:{checked:true}});render();
    const start=handlers.get('verify');assert.ok(start);start();return start;
  },hide(){visibility='hidden';events.get('visibilitychange')?.();},pagehide(){events.get('pagehide')?.();},
    unmount(){cleanup?.();},advanceWall(ms:number){now+=ms;},advance(ms:number,runTimers=true){mono+=ms;now+=ms;if(runTimers)for(const [id,t] of timers)if(t.at<=mono){timers.delete(id);t.run();}},
    observed(remainingMs=8_000):PromotionLinkResult{return {kind:'observed',promotionRecordedAt:stamp,deadline:now+remainingMs,remainingMs};}};
}
const settle=()=>new Promise<void>(resolve=>setImmediate(resolve));

test('mounted form retires late completion after clear, keyed remount/unmount, hidden or pagehide',async()=>{
  for(const lost of ['clear','unmount','hide','pagehide'] as const){
    const f=mount(),staleHandler=f.prepare();
    assert.equal(f.calls.length,1);
    if(lost==='clear'){f.render();f.click('clear');}
    else f[lost]();
    f.finish(f.observed());await settle();
    staleHandler();
    const rendered=lost==='unmount'?mount().render():f.render();
    assert.doesNotMatch(rendered,/Stored promotion record:|2031-05-06/);
    assert.equal(f.calls.length,1);assert.equal(f.timers.size,0);
  }
});
test('mounted result expires at server deadline less than sixty seconds, conservatively subtracting round-trip',async()=>{
  const f=mount();f.prepare();f.advance(1_000);f.finish(f.observed(4_000));await settle();
  assert.match(f.render(),/Stored promotion record:.*2031-05-06/);
  assert.equal(f.timers.size,1);
  // A delayed browser timer cannot extend a result on a forced subsequent render.
  f.advance(3_001,false);assert.doesNotMatch(f.render(),/Stored promotion record:|2031-05-06/);
  f.advance(0,true);assert.doesNotMatch(f.render(),/Stored promotion record:|2031-05-06/);
});

test('observed forward wall expiry sticks after rollback even with an unchanged monotonic clock and no fired timer',async()=>{
  const f=mount();const oldHandler=f.prepare();f.finish(f.observed(5_000));await settle();
  assert.match(f.render(),/Stored promotion record:.*2031-05-06/);
  assert.equal(f.timers.size,1);
  f.advanceWall(5_001);
  assert.doesNotMatch(f.render(),/Stored promotion record:|2031-05-06/);
  // Roll back before the original monotonic timeout. A retired result stays gone.
  f.advanceWall(-5_001);assert.doesNotMatch(f.render(),/Stored promotion record:|2031-05-06/);
  oldHandler();assert.equal(f.calls.length,1);assert.equal(f.timers.size,0);
});
