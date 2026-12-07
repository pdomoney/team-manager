// Service-only read operations. No client-provided identity or report writes.
import {adminHeaders,isApprovedProjectConfig} from './supabase-admin-key.js';
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ID=/^[A-Za-z0-9][A-Za-z0-9:_-]{0,99}$/;
const obj=x=>x&&typeof x==='object'&&!Array.isArray(x)&&Object.getPrototypeOf(x)===Object.prototype;
const reply=(value,status=200)=>new Response(JSON.stringify(value),{status,headers:{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'}});
const deny=(code,status=403)=>reply({ok:false,code},status);
const keys=(x,k)=>obj(x)&&Object.keys(x).sort().join(',')===k.split(',').sort().join(',');
export function validateReportRequest(v){
 if(v?.action==='owner.read'&&keys(v,'action'))return v;
 if(v?.action==='history.list'&&keys(v,'action,teamId,role')&&typeof v.teamId==='string'&&ID.test(v.teamId)&&['team_coach','team_manager'].includes(v.role))return v;
 if(v?.action==='history.read'&&keys(v,'action,teamId,role,historyTeamId')&&typeof v.teamId==='string'&&ID.test(v.teamId)&&
  typeof v.historyTeamId==='string'&&ID.test(v.historyTeamId)&&v.historyTeamId!==v.teamId&&['team_coach','team_manager'].includes(v.role))return v;
 if(v?.action==='team.read'&&keys(v,'action,teamId,role')&&typeof v.teamId==='string'&&ID.test(v.teamId)&&['team_coach','team_manager'].includes(v.role))return v;
 return null;
}
const teamFields=['scope','teamId','season','sport','asOf','today','counts','members','sessions','attendance','availability','duties','competitions','fixtures','matches','selections','jerseys','plays','assignments','adoptions','messages'];
const ownerMetrics=['activeAccounts','activeTeams','invitations','pendingInvitations','activatedInvitations','ownerTemplates','submittedContributions','withdrawnContributions','freeTemplates','premiumTemplates','templateAdoptions'];
const pick=(v,fields)=>Object.fromEntries(fields.map(k=>[k,v[k]]));
const rowFields={
 members:['personId','name','nameReason','status'],sessions:['id','kind','date','title','status','version'],
 attendance:['sessionId','personId','status'],availability:['sessionId','personId','response'],
 duties:['id','sessionId','personId','name','status','response','type'],
 competitions:['id','name','format','season','division','status','start','end'],fixtures:['competitionId','sessionId'],
 matches:['sessionId','reason','homeScore','awayScore','startingIds','playedMs'],selections:['sessionId','reason','personIds'],
 jerseys:['issueId','personId','season','jerseyNo','issuedAt','returnedAt'],plays:['id','state','name'],
 assignments:['sessionId','playId','reason'],adoptions:['playId','catalogueVersion','date'],messages:['id','date','status','channel','historyState']
};
const safeCount=x=>Number.isSafeInteger(x)&&x>=0;
export function projectReportResult(v,request){
 if(!obj(v)||!obj(v.data)||v.ok!==true||v.code!=='ready')return null;
 const d=v.data;
 if(request.action==='history.list'){
  if(d.scope!=='history'||d.teamId!==request.teamId||!Array.isArray(d.seasons)||d.seasons.length>100||
   d.seasons.some(s=>!obj(s)||typeof s.teamId!=='string'||!ID.test(s.teamId)||s.teamId===request.teamId||
    typeof s.season!=='string'||!/^20\d{2}$/.test(s.season)||typeof s.sport!=='string'||!/^[a-z][a-z0-9-]{1,30}$/.test(s.sport))||
   new Set(d.seasons.map(s=>s.teamId)).size!==d.seasons.length||new Set(d.seasons.map(s=>s.season)).size!==d.seasons.length)return null;
  return {scope:'history',teamId:d.teamId,seasons:d.seasons.map(s=>pick(s,['teamId','season','sport']))};
 }
 if(request.action==='history.read')return projectReportResult(v,{action:'team.read',teamId:request.historyTeamId,role:request.role});
 if(request.action==='owner.read'){
  if(d.scope!=='platform'||typeof d.asOf!=='string'||!obj(d.metrics)||!ownerMetrics.every(k=>safeCount(d.metrics[k])))return null;
  return {scope:d.scope,asOf:d.asOf,metrics:pick(d.metrics,ownerMetrics)};
 }
 if(d.scope!=='team'||d.teamId!==request.teamId||typeof d.today!=='string'||typeof d.asOf!=='string'||typeof d.season!=='string'||typeof d.sport!=='string'||!obj(d.counts))return null;
 const output=pick(d,teamFields);
 output.counts={};
 for(const [name,fields] of Object.entries(rowFields)){
  const rows=d[name];
  if(!Array.isArray(rows)||rows.length>20000||!rows.every(obj))return null;
  if(name!=='matches'){
   if(!safeCount(d.counts[name])||d.counts[name]!==rows.length)return null;
   output.counts[name]=d.counts[name];
  }
  output[name]=rows.map(row=>pick(row,fields));
 }
 if(output.sessions.filter(s=>s.kind==='match').length!==output.matches.length)return null;
 return output;
}
async function upstream(fetchImpl,url,init){
 try{const r=await fetchImpl(url,{...init,redirect:'manual',cache:'no-store'});return r.ok?await r.json():null;}catch{return null;}
}
export async function handleStage5Reports(request,env,fetchImpl=fetch){
 try{
  const url=new URL(request.url);
  if(url.pathname!=='/api/stage5/v1/reports'||url.search||url.hash||request.method!=='POST')return deny('not-found',404);
  if(env?.STAGE4_TACTICS_MODE!=='enabled'||env?.STAGE3D3_REGISTRATION_MODE!=='required'||
     env?.STAGE3D3_EXISTING_SHARED_WORKER_MODE!=='preserve-legacy-pages'||env?.STAGE3C_MODE==='management-only'||!isApprovedProjectConfig(env))return deny('service-unavailable',503);
  if(request.headers.get('Origin')&&request.headers.get('Origin')!==url.origin)return deny('origin-denied');
  const token=request.headers.get('Authorization')||'';
  if(!/^Bearer [A-Za-z0-9._~-]{12,8192}$/.test(token))return deny('unauthenticated',401);
  if(request.headers.get('Content-Type')?.split(';')[0].trim()!=='application/json')return deny('invalid-request',400);
  const raw=await request.text();if(raw.length>512)return deny('invalid-request',400);
  let input;try{input=validateReportRequest(JSON.parse(raw));}catch{return deny('invalid-request',400);}
  if(!input)return deny('invalid-request',400);
  if(input.action==='owner.read'&&env.STAGE3D4_OWNER_ADMIN_MODE!=='enabled')return deny('scope-denied');
  const base=new URL(env.SUPABASE_URL).origin;
  const user=await upstream(fetchImpl,base+'/auth/v1/user',{method:'GET',headers:{apikey:env.SUPABASE_PUBLISHABLE_KEY,Authorization:token}});
  if(!UUID.test(user?.id||'')||!(user.email_confirmed_at||user.confirmed_at))return deny('unauthenticated',401);
  const history=input.action.startsWith('history.');
  const result=await upstream(fetchImpl,base+'/rest/v1/rpc/'+(history?'tm_phase4_history_report':'tm_stage5_reports'),{method:'POST',headers:{...adminHeaders(env),'Content-Type':'application/json'},
   body:JSON.stringify({p_actor:user.id,p_team:input.teamId??null,p_role:input.role??null,p_action:input.action,...(history?{p_history:input.historyTeamId??null}:{})})});
  if(!obj(result))return deny('service-unavailable',503);
  if(result.ok!==true)return result.code==='report-capacity'?deny('report-capacity',422):deny('scope-denied');
  const data=projectReportResult(result,input);
  return data?reply({ok:true,code:'ready',data}):deny('service-unavailable',503);
 }catch{return deny('service-unavailable',503);}
}
