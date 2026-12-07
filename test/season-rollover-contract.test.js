import test from 'node:test';
import assert from 'node:assert/strict';
import {validateSeasonRollover,reviewSeasonRollover} from '../src/season-rollover-contract.js';
const proposal=()=>({sourceTeamId:'synthetic-team',sourceSeasonRef:'2027',targetSeasonRef:'2028',
 start:'2028-01-01',end:'2028-11-30',expectedRevision:'a'.repeat(64),requestId:'b'.repeat(32),
 returning:[{personId:'p1',jerseyNo:'7'}],staff:['staff1'],keepTrainingDefaults:true});
const snapshot=()=>({teamId:'synthetic-team',seasonRef:'2027',revision:'a'.repeat(64),
 seasonRefs:['2026','2027'],personIds:['p1','p2'],staffIds:['staff1','staff2']});
test('explicit selections create a detached planned proposal, not a grant or jersey issue',()=>{
 const p=proposal(),s=snapshot(),before=JSON.stringify([p,s]);
 const r=reviewSeasonRollover(p,s);
 assert.equal(r.ok,true);assert.equal(r.code,'ready-for-review');
 assert.deepEqual(r.summary,{status:'planned',returningPlayers:1,notSelectedPlayers:1,
 selectedAppointments:1,keepTrainingDefaults:true,newRoleGrants:0,jerseysIssued:0,recordsCopied:0});
 assert.equal(JSON.stringify([p,s]),before);r.plan.returning[0].jerseyNo='9';r.plan.staff.push('new');
 assert.equal(JSON.stringify([p,s]),before);
});
test('empty explicit selections do not silently carry any person or staff member',()=>{
 const p=proposal();p.returning=[];p.staff=[];p.keepTrainingDefaults=false;
 const r=reviewSeasonRollover(p,snapshot());assert.equal(r.ok,true);
 assert.equal(r.summary.returningPlayers,0);assert.equal(r.summary.notSelectedPlayers,2);
 assert.equal(r.summary.selectedAppointments,0);assert.equal(r.summary.keepTrainingDefaults,false);
});
test('unknown authority, activation, health and history fields are rejected',()=>{
 for(const patch of [{actorId:'owner'},{role:'team_manager'},{activate:true},{grants:[]},{sessions:[]},
 {returning:[{personId:'p1',jerseyNo:'7',medical:'private'}]}])
 assert.equal(validateSeasonRollover({...proposal(),...patch}).code,'invalid-request');
});
test('reject duplicate people, jersey numbers and staff identifiers',()=>{
 const p=proposal();p.returning.push({personId:'p1',jerseyNo:'8'});
 assert.equal(validateSeasonRollover(p).code,'duplicate-selection');
 p.returning[1]={personId:'p2',jerseyNo:'7'};
 assert.equal(validateSeasonRollover(p).code,'duplicate-selection');
 assert.equal(validateSeasonRollover({...proposal(),staff:['staff1','staff1']}).code,'invalid-request');
});
test('blank jersey preferences may repeat; numeric aliases and nonstrings are refused',()=>{
 const p=proposal();p.returning=[{personId:'p1',jerseyNo:''},{personId:'p2',jerseyNo:''}];
 assert.equal(validateSeasonRollover(p).ok,true);
 for(const jerseyNo of ['007','1000','-1',7,null]){
  p.returning[1].jerseyNo=jerseyNo;assert.equal(validateSeasonRollover(p).code,'invalid-request');
 }
});
test('validate real dates, order, season year, ids and exact revision/request formats',()=>{
 for(const patch of [{start:'2028-02-30'},{end:'2027-12-31'},{targetSeasonRef:'2027'},
 {targetSeasonRef:'2029/30'},{sourceTeamId:['synthetic-team']},{expectedRevision:'a'},{requestId:''}])
 assert.equal(validateSeasonRollover({...proposal(),...patch}).code,'invalid-request');
 assert.equal(validateSeasonRollover({...proposal(),start:'2028-02-29',end:''}).ok,true);
});
test('deny stale, foreign, existing or unavailable selections without partial output',()=>{
 for(const [patch,code] of [[{teamId:'other-team'},'scope-denied'],[{seasonRef:'2026'},'scope-denied'],
 [{revision:'c'.repeat(64)},'stale-version'],[{seasonRefs:['2027','2028']},'season-exists'],
 [{personIds:['p2']},'selection-unavailable'],[{staffIds:[]},'selection-unavailable']])
 assert.deepEqual(reviewSeasonRollover(proposal(),{...snapshot(),...patch}),{ok:false,code});
});
test('malformed or over-capacity inputs fail closed, never truncate',()=>{
 assert.equal(reviewSeasonRollover(proposal(),{...snapshot(),personIds:['p1','p1']}).code,'invalid-snapshot');
 assert.equal(reviewSeasonRollover(proposal(),{...snapshot(),seasonRefs:['2026']}).code,'invalid-snapshot');
 assert.equal(reviewSeasonRollover(proposal(),{...snapshot(),grants:[]}).code,'invalid-snapshot');
 assert.equal(validateSeasonRollover({...proposal(),returning:Array.from({length:501},(_,i)=>({personId:'p'+i,jerseyNo:''}))}).code,'invalid-request');
 assert.equal(validateSeasonRollover(null).code,'invalid-request');
 assert.equal(validateSeasonRollover({...proposal(),returning:Array(1)}).code,'invalid-request');
 assert.equal(validateSeasonRollover({...proposal(),staff:Array(1)}).code,'invalid-request');
 assert.equal(reviewSeasonRollover(proposal(),{...snapshot(),personIds:Array(1)}).code,'invalid-snapshot');
});
