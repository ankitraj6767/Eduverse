import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import type {applyReviewedProgramsPublication} from '../app/workspace/[schoolId]/academic-programs-publication/actions.ts';

const school='044cc0f1-3614-486a-9085-a8dd7f303002',origin='http://127.0.0.1:3024';
const exact={expectedPublicationRevision:2,expectedDraftRevision:5};
const requireNode=createRequire(import.meta.url);
function fixture(){
  const config={origin,permissions:['website.pages.publish'],ticket:true,stale:false,verified:true};
  const calls:string[]=[];
  let reads=0;
  const file=new URL('../app/workspace/[schoolId]/academic-programs-publication/actions.ts',import.meta.url);
  const {outputText}=ts.transpileModule(readFileSync(file,'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS}});
  const exports:{applyReviewedProgramsPublication?:typeof applyReviewedProgramsPublication}={};
  const dependencies:Record<string,unknown>={
    'next/headers':{headers:async()=>new Headers({origin:config.origin})},
    '../../../../lib/api':{ApiError:class {},memberships:async(token:string,opts:unknown)=>{
      assert.equal(token,'synthetic-publisher');assert.deepEqual(opts,{requireCompleteResponse:true});
      calls.push('membership');return [{id:school,permissions:config.permissions}];}},
    '../../../../lib/auth':{appOrigin:()=>origin,key:()=>new Uint8Array(32),sessionToken:async()=>{calls.push('session');return 'synthetic-publisher';}},
    '../../../../lib/contracts':{schoolIdSchema:requireNode('zod').z.uuid()},
    '../../../../lib/academic-programs-publication-api':{
      readProgramsPublication:async(token:string,id:string)=>{
        assert.equal(token,'synthetic-publisher');assert.equal(id,school);calls.push('read');reads++;
        return reads===1?{selection:config.stale?{...exact,expectedDraftRevision:6}:exact}
          :{publicationRevision:3,publishedDraftRevision:config.verified?5:6};
      },
      changeProgramsPublication:async(token:string,id:string,action:string,review:unknown)=>{
        assert.equal(token,'synthetic-publisher');assert.equal(id,school);assert.equal(action,'publish');
        assert.deepEqual(review,exact);calls.push('write');return {publicationRevision:3,publishedDraftRevision:5};
      },
    },
    '../../../../lib/academic-programs-publication-contracts':{
      ACADEMIC_PROGRAMS_PUBLISH:'website.pages.publish',selectProgramsPublication:(view:{selection:unknown})=>view.selection,
    },
    '../../../../lib/academic-programs-publication-ticket':{openProgramsPublication:async()=>{
      calls.push('ticket');return config.ticket?{action:'publish',review:exact}:null;
    }},
  };
  compileFunction(outputText,['require','exports'])((name:string)=>{
    assert.ok(Object.hasOwn(dependencies,name),name);return dependencies[name];
  },exports);
  return {config,calls,submit:(confirmed:string[]=['yes'])=>{
    const form=new FormData();confirmed.forEach(value=>form.append('confirmed',value));
    return exports.applyReviewedProgramsPublication!(school,'synthetic-review-ticket',{kind:'idle'},form);
  }};
}
test('publication rejects a missing or repeated confirmation and requires same origin before any access',async()=>{
  const f=fixture();
  assert.deepEqual(await f.submit([]),{kind:'reload'});
  assert.deepEqual(await f.submit(['yes','yes']),{kind:'reload'});
  f.config.origin='http://127.0.0.1:3000';
  assert.deepEqual(await f.submit(),{kind:'reload'});
  assert.deepEqual(f.calls,[]);
});
test('publication rejects selected school/session ticket failure, draft-only grant, and stale exact review without writes',async()=>{
  for(const [override,expected] of [
    [{ticket:false},['session','ticket']],
    [{permissions:['website.pages.draft']},['session','ticket','membership']],
    [{stale:true},['session','ticket','membership','read']],
  ] as const){
    const f=fixture();Object.assign(f.config,override);
    assert.deepEqual(await f.submit(),{kind:'reload'});assert.deepEqual(f.calls,expected);
  }
});
test('publication writes exactly once and treats an unexpected fresh pointer as unconfirmed',async()=>{
  for(const verified of [true,false]){
    const f=fixture();f.config.verified=verified;
    assert.deepEqual(await f.submit(),{kind:verified?'published':'uncertain'});
    assert.deepEqual(f.calls,['session','ticket','membership','read','write','read']);
  }
});
