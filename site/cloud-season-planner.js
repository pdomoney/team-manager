// Connected adaptation of the original app.js rolloverForm / rolloverReview.
// The existing model owns season naming and status terminology. The server
// owns scope, candidate lists, revision and persistence. No legacy vault write.
import {SEASON_STATUS,nextSeasonName} from './model.js';
const labels={team_coach:'Head Coach',team_manager:'Team Manager',team_assistant:'Assistant Coach'};
const labelPlayer=p=>p.name||'Player reference '+p.personId;
const labelStaff=p=>(labels[p.role]||'Staff')+(p.name?' · '+p.name:' · Name not recorded');
const fail=code=>Object.assign(Error(code),{code});
const id=/^[A-Za-z0-9][A-Za-z0-9:_-]{0,99}$/;
const year=/^20\d{2}$/;
const number=/^(?:0|[1-9]\d{0,2})$/;
const distinct=a=>new Set(a).size===a.length;
const sameIds=(ids,rows,key)=>Array.isArray(ids)&&Array.isArray(rows)&&
 ids.length===rows.length&&distinct(ids)&&ids.every(v=>typeof v==='string'&&id.test(v))&&
 rows.every(v=>v&&typeof v.name==='string'&&ids.includes(v[key]))&&distinct(rows.map(v=>v[key]));
export function checkSeasonSnapshot(data,ctx){
 const s=data?.snapshot;
 if(!s||s.teamId!==ctx.teamId||s.seasonRef!==ctx.season||!year.test(s.seasonRef)||
  typeof s.revision!=='string'||!/^[a-f0-9]{64}$/.test(s.revision)||
  !Array.isArray(s.seasonRefs)||!distinct(s.seasonRefs)||s.seasonRefs.some(v=>typeof v!=='string'||!year.test(v))||
  !s.seasonRefs.includes(s.seasonRef)||!sameIds(s.personIds,data.players,'personId')||
  !sameIds(s.staffIds,data.staff,'staffId')||data.staff.some(v=>!Object.hasOwn(labels,v.role))||
  !Array.isArray(data.drafts)||data.drafts.length!==s.seasonRefs.length-1||
  !distinct(data.drafts.map(d=>d?.targetSeasonRef))||
  data.drafts.some(d=>!d||typeof d.requestId!=='string'||!/^[a-f0-9]{32}$/.test(d.requestId)||d.targetSeasonRef===s.seasonRef||!s.seasonRefs.includes(d.targetSeasonRef)||
   !Number.isSafeInteger(d.returningPlayers)||d.returningPlayers<0||
   !Number.isSafeInteger(d.selectedAppointments)||d.selectedAppointments<0)||
  !data.trainingDefaults||['venue','start','end'].some(k=>typeof data.trainingDefaults[k]!=='string'))
  throw fail('service-unavailable');
 return data;
}
export function seasonDraftProposal(data,ctx,values,requestId){
 const s=checkSeasonSnapshot(data,ctx).snapshot;
 const date=v=>{if(v==='')return true;if(typeof v!=='string'||!/^20\d{2}-\d{2}-\d{2}$/.test(v))return false;
   const d=new Date(v+'T00:00:00Z');return Number.isFinite(+d)&&d.toISOString().slice(0,10)===v;};
 if(typeof values.targetSeasonRef!=='string'||!year.test(values.targetSeasonRef)||
  values.targetSeasonRef<=s.seasonRef||s.seasonRefs.includes(values.targetSeasonRef)||
  !date(values.start)||!date(values.end)||(values.start&&values.end&&values.end<values.start)||
  typeof requestId!=='string'||!/^[a-f0-9]{32}$/.test(requestId)||
  !Array.isArray(values.returning)||!Array.isArray(values.staff)||
  typeof values.keepTrainingDefaults!=='boolean'||
  values.returning.some(p=>!p||!s.personIds.includes(p.personId)||typeof p.jerseyNo!=='string'||p.jerseyNo!==''&&!number.test(p.jerseyNo))||
  values.staff.some(x=>!s.staffIds.includes(x))||!distinct(values.staff)||
  !distinct(values.returning.map(p=>p.personId))||
  !distinct(values.returning.map(p=>p.jerseyNo).filter(Boolean)))throw fail('invalid-request');
 return {sourceTeamId:s.teamId,sourceSeasonRef:s.seasonRef,targetSeasonRef:values.targetSeasonRef,
  start:values.start,end:values.end,expectedRevision:s.revision,requestId,
  returning:values.returning.map(p=>({personId:p.personId,jerseyNo:p.jerseyNo})),
  staff:[...values.staff],keepTrainingDefaults:values.keepTrainingDefaults};
}
export function checkSeasonDetail(d,p){
 if(!d||d.requestId!==p.requestId||d.targetSeasonRef!==p.targetSeasonRef||
  !/^[a-f0-9]{64}$/.test(d.reviewRevision||'')||
  !['pending','reviewed','stale','selection-unavailable','proposer-unavailable'].includes(d.reviewState)||
  typeof d.canReview!=='boolean'||typeof d.proposedByMe!=='boolean'||
  d.canReview&&(d.proposedByMe||!['pending','stale'].includes(d.reviewState))||
  typeof d.start!=='string'||typeof d.end!=='string'||typeof d.keepTrainingDefaults!=='boolean'||
  !d.trainingDefaults||['venue','start','end'].some(k=>typeof d.trainingDefaults[k]!=='string')||
  !Array.isArray(d.returning)||d.returning.length!==p.returningPlayers||
  d.returning.some(x=>!x||typeof x.name!=='string'||typeof x.personId!=='string'||!id.test(x.personId)||
   typeof x.available!=='boolean'||typeof x.jerseyNo!=='string'||x.jerseyNo!==''&&!number.test(x.jerseyNo))||
  !distinct(d.returning.map(x=>x.personId))||
  !Array.isArray(d.staff)||d.staff.length!==p.selectedAppointments||
  d.staff.some(x=>!x||typeof x.name!=='string'||typeof x.staffId!=='string'||!id.test(x.staffId)||
   typeof x.available!=='boolean'||x.available&&!Object.hasOwn(labels,x.role))||
  !distinct(d.staff.map(x=>x.staffId))||
  d.canReview&&[...d.returning,...d.staff].some(x=>!x.available))throw fail('service-unavailable');
 return d;
}
export function checkSeasonAccess(value,detail){
 if(!value||value.requestId!==detail.requestId||value.planRevision!==detail.reviewRevision||
  !Array.isArray(value.candidates)||value.candidates.length>600||
  !Number.isSafeInteger(value.returningWithoutGrant)||value.returningWithoutGrant<0||
  !distinct(value.candidates.map(x=>x?.sourceGrantId))||
  value.candidates.some(x=>!x||typeof x.sourceGrantId!=='string'||!id.test(x.sourceGrantId)||
   typeof x.name!=='string'||!['team_coach','team_manager','team_assistant','team_player'].includes(x.role)||
   (x.role==='team_player'?typeof x.personId!=='string'||!detail.returning.some(p=>p.personId===x.personId):
    x.personId!==null||!detail.staff.some(p=>p.staffId===x.sourceGrantId&&p.role===x.role))||
   typeof x.accessRevision!=='string'||!/^[a-f0-9]{64}$/.test(x.accessRevision)||
   !['pending','approved','omitted','stale'].includes(x.state)||typeof x.canReview!=='boolean'||
   x.canReview&&!['pending','stale'].includes(x.state)||x.state==='omitted'&&x.role!=='team_player')||
  value.candidates.filter(x=>x.role!=='team_player').length!==detail.staff.length||
  value.candidates.filter(x=>x.role==='team_player').length+value.returningWithoutGrant!==detail.returning.length)
  throw fail('service-unavailable');
 return value;
}
async function showAccessReviews({d,ctx,query,ensure,ui,refresh,parent}){
 const {card,info,button,actions,message}=ui;
 const value=checkSeasonAccess(await query(ctx,'season.access.read',{requestId:d.requestId}),d);
 if(!ensure(ctx))return;
 const c=card('Review next-season access',parent);
 info('Review each account separately. These decisions do not give anyone access now.',c);
 info(value.returningWithoutGrant+' returning players have no current grant available to review.',c);
 const stateLabels={pending:'Needs review',approved:'Approved for later activation',omitted:'No access selected',stale:'Needs a new review'};
 for(const item of value.candidates){
  const row=card((item.role==='team_player'?'Player':labels[item.role])+' · '+(item.name||'Grant reference '+item.sourceGrantId),c);
  info(stateLabels[item.state],row);
  if(!item.canReview){if(['pending','stale'].includes(item.state))info('A different authorised Coach or Manager must review this access.',row);continue;}
  const a=actions(row);
  const decide=async decision=>{
   if(!ensure(ctx)||!confirm((decision==='approve'?'Approve this access decision':'Do not give this player new-season access')+'? This does not activate the season.'))return;
   for(const b of a.querySelectorAll('button'))b.disabled=true;
   try{
    const result=await query(ctx,'season.access.review',{requestId:d.requestId,sourceGrantId:item.sourceGrantId,
     expectedRevision:item.accessRevision,decision,confirmed:true});
    if(!ensure(ctx))return;
    if(result?.sourceGrantId!==item.sourceGrantId||result.requestId!==d.requestId||
     result.accessRevision!==item.accessRevision||result.state!==(decision==='approve'?'approved':'omitted'))throw fail('service-unavailable');
    message('Access decision saved. No access has been granted.');
    await refresh();
   }catch(e){
    if(ensure(ctx)){message(e?.code==='stale-version'?'The access record changed. Refresh the plan.':'The app could not confirm the decision. Refresh the plan.',true);
     button('Refresh Seasons',()=>void refresh(),actions(row));}
   }
  };
  button('Approve access decision',()=>void decide('approve'),a,{primary:true});
  if(item.role==='team_player')button('Do not carry access',()=>void decide('omit'),a);
 }
}
async function showSavedPlan({p,ctx,query,ensure,ui,refresh,parent}){
 const {card,info,button,actions,message}=ui;
 const d=checkSeasonDetail(await query(ctx,'season.detail',{requestId:p.requestId}),p);
 if(!ensure(ctx))return;
 const detail=card('Review saved season plan',parent);
 info(d.targetSeasonRef+' · '+SEASON_STATUS.planned,detail);
 if(d.start||d.end)info([d.start,d.end].filter(Boolean).join(' to '),detail);
 const states={pending:'Needs independent review.',reviewed:'Plan reviewed. Access is not approved.',
 stale:'The review is no longer current.', 'selection-unavailable':'A selected player or staff member is no longer available.',
 'proposer-unavailable':'The person who made this plan is no longer authorised.'};
 info(states[d.reviewState],detail);
 info('Returning players: '+d.returning.length,detail);
 for(const x of d.returning)info(labelPlayer(x)+(x.jerseyNo?' · #'+x.jerseyNo:'')+(x.available?'':' · No longer available'),detail);
 info('Staff selections: '+d.staff.length,detail);
 for(const x of d.staff)info(labelStaff(x)+(x.available?'':' · No longer available'),detail);
 info(d.keepTrainingDefaults?'Keep the training venue and times.':'Start with blank training settings.',detail);
 if(d.keepTrainingDefaults)info([d.trainingDefaults.venue,d.trainingDefaults.start,d.trainingDefaults.end].filter(Boolean).join(' · ')||'No training settings recorded.',detail);
 if(d.proposedByMe&&d.reviewState!=='reviewed')info('A different authorised Coach or Manager must review this plan.',detail);
 info('Review confirms the plan only. It does not start the season, approve access or issue jerseys.',detail);
 const a=actions(detail);
 button('Close review',()=>void refresh(),a);
 if(d.reviewState==='reviewed'){
  const access=button('Review access permissions',async()=>{
   if(!ensure(ctx)||access.disabled)return;
   access.disabled=true;
   try{await showAccessReviews({d,ctx,query,ensure,ui,refresh,parent:detail});}
   catch{if(ensure(ctx)){message('Access review is not available. Refresh the plan and check current permissions.',true);access.disabled=false;}}
  },a);
 }
 if(d.canReview){
  const save=button('Confirm plan review',async()=>{
   if(!ensure(ctx)||save.disabled)return;
   for(const b of a.querySelectorAll('button'))b.disabled=true;
   try{
    const result=await query(ctx,'season.review',{requestId:d.requestId,expectedRevision:d.reviewRevision,confirmed:true});
    if(!ensure(ctx))return;
    if(result?.requestId!==d.requestId||result.reviewRevision!==d.reviewRevision||result.reviewState!=='reviewed')throw fail('service-unavailable');
    message('Plan review saved. The season is not active.');
    await refresh();
   }catch(e){
    if(!ensure(ctx))return;
    message(e?.code==='stale-version'?'The plan changed. Refresh Seasons and review it again.':'The app could not confirm the review. Refresh Seasons before you try again.',true);
    button('Refresh Seasons',()=>void refresh(),actions(detail));
   }
  },a,{primary:true});
 }
}
export async function renderConnectedSeasonPlanner({ctx,loading,query,ensure,ui,refresh}){
 const {h,card,info,button,actions,form,field,message}=ui;
 const data=checkSeasonSnapshot(await query(ctx,'season.read'),ctx);
 if(!ensure(ctx))return;
 loading.remove();
 const current=card('Current season');
 info(ctx.season+' · '+SEASON_STATUS.active,current);
 info('Your current team and all its records stay active until you approve a new season.',current);
 const drafts=card('Planned seasons');
 if(!data.drafts.length)info('No season plans.',drafts);
 for(const p of data.drafts){
  info(p.targetSeasonRef+' · '+SEASON_STATUS.planned+' · '+p.returningPlayers+' returning players · '+p.selectedAppointments+' staff selections',drafts);
  const b=button('Review '+p.targetSeasonRef+' plan',async()=>{
   if(!ensure(ctx)||b.disabled)return;
   b.disabled=true;
   try{await showSavedPlan({p,ctx,query,ensure,ui,refresh,parent:drafts});}
   catch{if(ensure(ctx)){message('The app could not open the plan. Refresh Seasons and try again.',true);b.disabled=false;}}
  },actions(drafts));
 }
 const c=card('Create next season');
 info('Select the players and staff for the next season. No access permissions or jerseys are issued by this plan.',c);
 const next=nextSeasonName(ctx.season);
 const chosen=[];
 let staffInputs=[];
 let reviewCard=null;
 const f=form(c,async values=>{
  if(!ensure(ctx)||reviewCard)return;
  let draft;
  try{
   draft=seasonDraftProposal(data,ctx,{targetSeasonRef:String(values.get('targetSeasonRef')||''),
    start:String(values.get('start')||''),end:String(values.get('end')||''),
    returning:chosen.filter(p=>p.check.checked).map(p=>({personId:p.personId,jerseyNo:p.jersey.value.trim()})),
    staff:staffInputs.filter(p=>p.check.checked).map(p=>p.staffId),
    keepTrainingDefaults:values.get('keepTrainingDefaults')==='yes'},crypto.randomUUID().replaceAll('-',''));
  }catch{message('Check the season dates, selected players and jersey numbers. Use a different number for each player.',true);return;}
  f.hidden=true;
  reviewCard=card('Check before creating',c);
  info(draft.targetSeasonRef+' · '+SEASON_STATUS.planned,reviewCard);
  info('Returning players: '+draft.returning.length,reviewCard);
  for(const p of draft.returning)info(labelPlayer(data.players.find(x=>x.personId===p.personId))+(p.jerseyNo?' · #'+p.jerseyNo:''),reviewCard);
  info('Players staying in the current season: '+(data.players.length-draft.returning.length),reviewCard);
  info('Staff selections: '+draft.staff.length,reviewCard);
  for(const staffId of draft.staff)info(labelStaff(data.staff.find(x=>x.staffId===staffId)),reviewCard);
  info(draft.keepTrainingDefaults?'Keep training venue and times.':'Start with blank training settings.',reviewCard);
  info('Training sessions, matches, results, replies, duties and messages stay in the current season.',reviewCard);
  info('This saves a plan only. It does not start a season or approve access.',reviewCard);
  const a=actions(reviewCard);
  button('Back',()=>{reviewCard.remove();reviewCard=null;f.hidden=false;},a);
  const save=button('Save season plan',async()=>{
   if(!ensure(ctx)||save.disabled)return;
   for(const b of a.querySelectorAll('button'))b.disabled=true;
   try{
    const result=await query(ctx,'season.plan',draft);
    if(!ensure(ctx))return;
    if(result?.requestId!==draft.requestId||result.targetSeasonRef!==draft.targetSeasonRef||result.status!=='planned')throw fail('service-unavailable');
    message('Season plan saved. The current season is unchanged.');
    await refresh();
   }catch(e){
    if(!ensure(ctx))return;
    message(e?.code==='stale-version'?'The current team changed. Refresh Seasons and review your selections.':
      e?.code==='already-assigned'?'A plan for this season may already exist. Refresh Seasons and review the list.':
      'The app could not confirm the save. Refresh Seasons before you try again.',true);
    // Do not invite another write with a new request ID after an uncertain result.
    button('Refresh Seasons',()=>void refresh(),actions(reviewCard));
   }
  },a,{primary:true});
 });
 h('h4',{text:'1. The season',parent:f});
 field(f,'Season year','targetSeasonRef',{value:year.test(next)?next:'',max:4});
 field(f,'Starts','start',{type:'date',required:false});
 field(f,'Ends','end',{type:'date',required:false});
 h('h4',{text:'2. Who carries over',parent:f});
 info('Select each returning player. Leave other players in the current season’s records.',f);
 for(const p of data.players){
  const row=h('div',{className:'cloud-list-item',parent:f});
  const l=h('label',{className:'cloud-checkbox-row',parent:row});
  const check=h('input',{attrs:{type:'checkbox',value:p.personId},parent:l});
  h('span',{text:labelPlayer(p),parent:l});
  const jersey=field(row,'Jersey number for '+labelPlayer(p),'jersey-'+p.personId,{required:false,max:3});
  chosen.push({personId:p.personId,check,jersey});
 }
 if(!data.players.length)info('No active players in this season.',f);
 info('Use the approved player intake process for new players. A plan does not create accounts.',f);
 h('h4',{text:'3. Staff and training',parent:f});
 for(const p of data.staff){
  const l=h('label',{className:'cloud-checkbox-row',parent:f});
  const check=h('input',{attrs:{type:'checkbox',value:p.staffId},parent:l});
  h('span',{text:labelStaff(p),parent:l});
  staffInputs.push({staffId:p.staffId,check});
 }
 if(!data.staff.length)info('No current staff selections available.',f);
 const l=h('label',{className:'cloud-checkbox-row',parent:f});
 const keep=h('input',{attrs:{type:'checkbox',name:'keepTrainingDefaults',value:'yes'},parent:l});
 keep.checked=true;
 h('span',{text:'Keep the training venue and times',parent:l});
 const d=data.trainingDefaults;
 if(d.venue||d.start||d.end)info([d.venue,d.start,d.end].filter(Boolean).join(' · '),f);
 h('button',{className:'btn cloud-btn primary',text:'Review',attrs:{type:'submit'},parent:f});
}
