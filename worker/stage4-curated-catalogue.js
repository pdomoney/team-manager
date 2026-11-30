// Same Worker, verified provider account and private service-only RPC.
import {adminHeaders,isApprovedProjectConfig} from './supabase-admin-key.js';
import {validConnectedE5Play} from '../site/cloud-e5-payload.js';
import {starterPlays} from '../site/play-starters.js';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ID=/^[A-Za-z0-9][A-Za-z0-9:_-]{0,99}$/;
const CID=/^catalogue-[a-f0-9]{32}$/;
const SID=/^contribution-[a-f0-9]{32}$/;
const sports=new Set(['oztag','rugby-league','league-tag']);
const states=new Set(['draft','free','premium','withdrawn']);
const object=x=>x&&typeof x==='object'&&!Array.isArray(x)&&Object.getPrototypeOf(x)===Object.prototype;
const integer=(x,min=0,max=100)=>Number.isSafeInteger(x)&&x>=min&&x<=max;
const exact=(o,keys)=>object(o)&&Object.keys(o).sort().join(',')===keys.split(',').filter(Boolean).sort().join(',');
const fields={
 'owner.list':'','owner.source':'sourceId,sourceType,sourceVersion','owner.read':'catalogueId,expectedVersion',
 'owner.history':'catalogueId','owner.save':'catalogueId,expectedVersion,sourceId,sourceType,sourceVersion,sport,state,tags,shortlisted,rightsConfirmed',
 'owner.update':'catalogueId,expectedVersion,state,tags,shortlisted','team.list':'',
 'team.read':'catalogueId,expectedVersion','team.copy':'catalogueId,expectedVersion,mutationId',
 'team.submit':'contributionId,playId,revisionId,consentVersion','team.withdraw':'sourceId'
};
const response=(value,status=200)=>new Response(JSON.stringify(value),{status,headers:{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'}});
const deny=(code,status=403)=>response({ok:false,code},status);
const errorCodes=new Set(['invalid-request','scope-denied','role-denied','stale-version','ineligible-source','already-submitted','catalogue-full','premium-locked','mutation-id-reused','account-inactive','invalid-play','invalid-mutation','resource-out-of-scope']);
export function validateCuratedRequest(v){
 if(!object(v)||!Object.hasOwn(fields,v.action))return null;
 const owner=v.action.startsWith('owner.');
 if(!exact(v,owner?'action,input':'action,input,teamId,role')||!exact(v.input,fields[v.action]))return null;
 if(!owner&&(!ID.test(v.teamId||'')||!['team_coach','team_assistant'].includes(v.role)))return null;
 const p=v.input;
 if('catalogueId' in p&&!CID.test(p.catalogueId||''))return null;
 if('expectedVersion' in p&&!integer(p.expectedVersion,v.action==='owner.save'?0:1))return null;
 if('sourceType' in p&&(!['owner','contribution','starter'].includes(p.sourceType)||!ID.test(p.sourceId||'')||!integer(p.sourceVersion,1,999999999)))return null;
 if('sport' in p&&!sports.has(p.sport))return null;
 if('state' in p&&(!states.has(p.state)||!Array.isArray(p.tags)||p.tags.length>12||
  p.tags.some(t=>typeof t!=='string'||!t.trim()||t.trim()!==t||t.length>40||/[\u0000-\u001f\u007f]/.test(t))||
  new Set(p.tags).size!==p.tags.length||typeof p.shortlisted!=='boolean'))return null;
 if(v.action==='owner.save'&&(p.rightsConfirmed!==true||p.state==='withdrawn'))return null;
 if(v.action==='team.copy'&&!/^[A-Za-z0-9][A-Za-z0-9_-]{15,79}$/.test(p.mutationId||''))return null;
 if(v.action==='team.submit'&&(!SID.test(p.contributionId||'')||!ID.test(p.playId||'')||!ID.test(p.revisionId||'')||p.consentVersion!=='explicit-contribution-v1'))return null;
 if(v.action==='team.withdraw'&&!SID.test(p.sourceId||''))return null;
 return v;
}
async function upstream(fetchImpl,url,init){
 try{const r=await fetchImpl(url,{...init,redirect:'manual',cache:'no-store'});return r.ok?await r.json():null;}catch{return null;}
}
export async function handleCuratedCatalogue(request,env,fetchImpl=fetch){
 try{
  const url=new URL(request.url);
  if(url.pathname!=='/api/stage4/v1/catalogue'||url.search||url.hash||request.method!=='POST')return deny('not-found',404);
  if(env?.STAGE4_TACTICS_MODE!=='enabled'||env?.STAGE3D3_REGISTRATION_MODE!=='required'||
    env?.STAGE3D3_EXISTING_SHARED_WORKER_MODE!=='preserve-legacy-pages'||env?.STAGE3C_MODE==='management-only'||!isApprovedProjectConfig(env))return deny('service-unavailable',503);
  const origin=request.headers.get('Origin');
  if(origin&&origin!==url.origin)return deny('origin-denied');
  const token=request.headers.get('Authorization')||'';
  if(!/^Bearer [A-Za-z0-9._~-]{12,8192}$/.test(token))return deny('unauthenticated',401);
  if(request.headers.get('Content-Type')?.split(';')[0].trim()!=='application/json')return deny('invalid-request',400);
  const raw=await request.text();if(raw.length>4096)return deny('invalid-request',400);
  let v;try{v=validateCuratedRequest(JSON.parse(raw));}catch{return deny('invalid-request',400);}
  if(!v)return deny('invalid-request',400);
  if(v.action.startsWith('owner.')&&env.STAGE3D4_OWNER_ADMIN_MODE!=='enabled')return deny('scope-denied');
  const base=new URL(env.SUPABASE_URL).origin;
  const user=await upstream(fetchImpl,base+'/auth/v1/user',{method:'GET',headers:{apikey:env.SUPABASE_PUBLISHABLE_KEY,Authorization:token}});
  if(!UUID.test(user?.id||'')||!(user.email_confirmed_at||user.confirmed_at))return deny('unauthenticated',401);
  const rpc=(action,input)=>upstream(fetchImpl,base+'/rest/v1/rpc/tm_stage4_curated_catalogue',{
   method:'POST',headers:{...adminHeaders(env),'Content-Type':'application/json'},
   body:JSON.stringify({p_actor:user.id,p_team:v.teamId??null,p_role:v.role??null,p_action:action,p_input:input})
  });
  const p={...v.input};
  if(['owner.source','owner.save'].includes(v.action)){
   const source={sourceType:p.sourceType,sourceId:p.sourceId,sourceVersion:p.sourceVersion};
   if(p.sourceType==='starter'){
    const found=starterPlays().find(x=>x.id===p.sourceId&&x.rev===p.sourceVersion);
    if(!found)return deny('ineligible-source');
    source.reviewedPlay={...found,sport:'Oztag',set:'oztag'};
   }
   const preview=await rpc('owner.source',source);
   if(preview?.ok!==true)return deny(errorCodes.has(preview?.code)?preview.code:'scope-denied');
   if(!validConnectedE5Play(preview.play))return deny('ineligible-source');
   if(v.action==='owner.source')return response({ok:true,code:'ready',play:preview.play});
   p.reviewedPlay=preview.play;
  }
  // Validate exact stored E5 before copy. SQL independently rechecks the version.
  if(v.action==='team.copy'){
   const preview=await rpc('team.read',{catalogueId:p.catalogueId,expectedVersion:p.expectedVersion});
   if(preview?.ok!==true)return deny(errorCodes.has(preview?.code)?preview.code:'scope-denied',preview?.code==='stale-version'?409:403);
   if(!validConnectedE5Play(preview.play))return deny('ineligible-source');
  }
  const result=await rpc(v.action,p);
  if(!object(result)||typeof result.ok!=='boolean')return deny('service-unavailable',503);
  if(!result.ok)return deny(errorCodes.has(result.code)?result.code:'scope-denied',result.code==='stale-version'?409:403);
  if(result.code!=='ready')return deny('service-unavailable',503);
  if(v.action.endsWith('.read')){
   if(!validConnectedE5Play(result.play))return deny('ineligible-source');
   return response({ok:true,code:'ready',play:result.play});
  }
  if(v.action==='owner.list'||v.action==='team.list'||v.action==='owner.history'){
   if(!Array.isArray(result.records)||result.records.length>200)return deny('service-unavailable',503);
   const pick=(r,keys)=>Object.fromEntries(keys.filter(k=>Object.hasOwn(r,k)).map(k=>[k,r[k]]));
   if(!result.records.every(object))return deny('service-unavailable',503);
   const keys=['catalogueId','version','state','sport','name','category','tags','eligibility'];
   const ownerKeys=['sourceType','sourceId','sourceVersion','author','authorRef','shortlisted','approvedAt'];
   const records=result.records.map(r=>pick(r,v.action.startsWith('owner.')?[...keys,...ownerKeys]:keys));
   if(v.action==='owner.list'){
    if(!Array.isArray(result.sources)||result.sources.length>400||!result.sources.every(object))return deny('service-unavailable',503);
    return response({ok:true,code:'ready',records,sources:result.sources.map(r=>pick(r,['sourceType','sourceId','sourceVersion','name','category','sport','state','author','authorRef']))});
   }
   if(v.action==='team.list'){
    if(!Array.isArray(result.submissions)||result.submissions.length>200||!result.submissions.every(object))return deny('service-unavailable',503);
    return response({ok:true,code:'ready',records,submissions:result.submissions.map(r=>pick(r,['sourceId','playId','revisionId','name','state']))});
   }
   return response({ok:true,code:'ready',records});
  }
  if(v.action==='team.copy'&&!ID.test(result.playId||''))return deny('service-unavailable',503);
  return response({ok:true,code:'ready',...(v.action==='team.copy'?{playId:result.playId}:{}),...(integer(result.version,1)?{version:result.version}:{})});
 }catch{return deny('service-unavailable',503);}
}
