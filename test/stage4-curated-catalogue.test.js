import test from 'node:test';
import assert from 'node:assert/strict';
import worker from '../worker/index.js';
import {handleCuratedCatalogue,validateCuratedRequest} from '../worker/stage4-curated-catalogue.js';
const env={STAGE4_TACTICS_MODE:'enabled',STAGE3D3_REGISTRATION_MODE:'required',STAGE3D3_EXISTING_SHARED_WORKER_MODE:'preserve-legacy-pages',STAGE3D4_OWNER_ADMIN_MODE:'enabled',SUPABASE_URL:'https://fictional.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_FictionalKey1234',SUPABASE_SERVICE_ROLE_KEY:'fictional.jwt.service_only'};
const actor='11111111-1111-4111-8111-111111111111',cid='catalogue-'+'a'.repeat(32),tid='template-'+'b'.repeat(32);
const play={id:'step',name:'Step',sport:'Oztag',players:{LM:[24,46]},moves:[]};
const request=(body,auth=true)=>new Request('https://example.test/api/stage4/v1/catalogue',{method:'POST',headers:{'Content-Type':'application/json',...(auth?{Authorization:'Bearer fictional.signed.token'}:{})},body:JSON.stringify(body)});
const ok=x=>({ok:true,json:async()=>x});
const owner=(action,input={})=>({action,input});
const team=(action,input={})=>({action,input,teamId:'team-a',role:'team_coach'});
test('explicit input contracts reject forged actor, source payload, entitlement and missing consent',()=>{
 const valid=owner('owner.save',{catalogueId:cid,expectedVersion:0,sourceId:tid,sourceType:'owner',sourceVersion:1,sport:'oztag',state:'free',tags:['ruck'],shortlisted:true,rightsConfirmed:true});
 assert(validateCuratedRequest(valid));
 for(const invalid of [{...valid,actor},{...valid,input:{...valid.input,reviewedPlay:play}},{...valid,input:{...valid.input,rightsConfirmed:false}},{...valid,input:{...valid.input,tags:['a','a']}},team('team.read',{catalogueId:cid,expectedVersion:1,entitlement:true}),team('team.submit',{contributionId:'contribution-'+'a'.repeat(32),playId:'play-a',revisionId:'rev-a',consentVersion:'none'})])assert.equal(validateCuratedRequest(invalid),null);
});
test('trusted source snapshot required for curation and actor derives from provider identity',async()=>{
 const calls=[];
 const transport=async(url,init)=>{
  assert.equal(init.redirect,'manual');
  if(url.endsWith('/auth/v1/user'))return ok({id:actor,email_confirmed_at:'yes'});
  const p=JSON.parse(init.body);calls.push(p);assert.equal(p.p_actor,actor);
  return p.p_action==='owner.source'?ok({ok:true,code:'ready',play}):ok({ok:true,code:'ready',version:1});
 };
 const r=await handleCuratedCatalogue(request(owner('owner.save',{catalogueId:cid,expectedVersion:0,sourceId:tid,sourceType:'owner',sourceVersion:1,sport:'oztag',state:'free',tags:[],shortlisted:false,rightsConfirmed:true})),env,transport);
 assert.equal(r.status,200);assert.equal(calls.length,2);assert.deepEqual(calls[1].p_input.reviewedPlay,play);
});
test('premium denial and unsafe payload prevent copy; team list omits private provenance',async()=>{
 const calls=[];
 const transport=async(url,init)=>{
  if(url.endsWith('/auth/v1/user'))return ok({id:actor,email_confirmed_at:'yes'});
  calls.push(JSON.parse(init.body));
  return ok({ok:false,code:'premium-locked'});
 };
 const r=await handleCuratedCatalogue(request(team('team.copy',{catalogueId:cid,expectedVersion:1,mutationId:'synthetic-copy-0001'})),env,transport);
 assert.equal(r.status,403);assert.equal(calls.length,1);assert.equal((await r.json()).code,'premium-locked');
 const list=await handleCuratedCatalogue(request(team('team.list')),env,async url=>url.endsWith('/auth/v1/user')?ok({id:actor,email_confirmed_at:'yes'}):ok({ok:true,code:'ready',records:[{catalogueId:cid,name:'Step',state:'premium',version:1,authorRef:actor,play}],submissions:[]}));
 assert.equal(list.status,200);const row=(await list.json()).records[0];assert.equal(row.authorRef,undefined);assert.equal(row.play,undefined);
 const unsafe=await handleCuratedCatalogue(request(team('team.copy',{catalogueId:cid,expectedVersion:1,mutationId:'synthetic-copy-0001'})),env,async url=>url.endsWith('/auth/v1/user')?ok({id:actor,email_confirmed_at:'yes'}):ok({ok:true,code:'ready',play:{...play,phone:'private'}}));
 assert.equal(unsafe.status,403);
});
test('modern production landing, old bookmark, explicit legacy and callback compatibility',async()=>{
 const paths=[];const e={...env,ASSETS:{fetch:async r=>{paths.push(new URL(r.url).pathname);return new Response('static');}}};
 for(const path of ['/','/index','/index.html']){
  const r=await worker.fetch(new Request('https://example.test'+path+'?from=bookmark'),e);
  assert.equal(r.status,302);assert.equal(r.headers.get('Location'),'/cloud-access?from=bookmark');assert.equal(r.headers.get('Cache-Control'),'no-store');
 }
 const head=await worker.fetch(new Request('https://example.test/',{method:'HEAD'}),e);assert.equal(head.status,302);
 for(const path of ['/legacy','/cloud-access.html','/cloud-team','/cloud-e5-workspace','/data/manifest.json'])assert.equal((await worker.fetch(new Request('https://example.test'+path),e)).status,200);
 assert.deepEqual(paths,['/','/cloud-access.html','/cloud-team','/cloud-e5-workspace','/data/manifest.json']);
 assert.equal((await worker.fetch(request(owner('owner.list'),false),e)).status,401);
 const historic={ASSETS:e.ASSETS};assert.equal((await worker.fetch(new Request('https://example.test/'),historic)).status,200);
 assert.equal((await worker.fetch(request(owner('owner.list')),historic)).status,503);
});
