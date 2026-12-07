import test from 'node:test';
import assert from 'node:assert/strict';
import {checkSeasonSnapshot,seasonDraftProposal,checkSeasonDetail,checkSeasonAccess} from '../site/cloud-season-planner.js';
const ctx={teamId:'example',season:'2027'};
const data=()=>({snapshot:{teamId:'example',seasonRef:'2027',revision:'a'.repeat(64),seasonRefs:['2027'],
 personIds:['p1','p2'],staffIds:['staff1']},
 players:[{personId:'p1',name:'Example Player'},{personId:'p2',name:''}],
 staff:[{staffId:'staff1',role:'team_manager',name:'Example Manager'}],drafts:[],trainingDefaults:{venue:'Field',start:'18:00',end:'19:00'}});
const values=()=>({targetSeasonRef:'2028',start:'',end:'',returning:[{personId:'p1',jerseyNo:'7'}],staff:[],keepTrainingDefaults:false});
test('connected review selects only explicit candidates and never asserts grants or eligibility',()=>{
 const d=data(),v=values(),r=seasonDraftProposal(d,ctx,v,'b'.repeat(32));
 assert.deepEqual(r.returning,[{personId:'p1',jerseyNo:'7'}]);
 assert.equal(r.sourceTeamId,'example');assert.equal(r.expectedRevision,'a'.repeat(64));
 assert.deepEqual(r.staff,[]);assert.equal(r.keepTrainingDefaults,false);
 assert.equal(Object.hasOwn(r,'activate'),false);assert.equal(Object.hasOwn(r,'grants'),false);
 r.returning[0].jerseyNo='8';assert.equal(v.returning[0].jerseyNo,'7');
});
test('incomplete, foreign or duplicate snapshots are rejected',()=>{
 assert.throws(()=>checkSeasonSnapshot(data(),{...ctx,teamId:'foreign'}));
 for(const patch of [{players:[]},{staff:[{staffId:'staff1',role:'platform_owner',name:'x'}]},
 {drafts:[{targetSeasonRef:'2028',returningPlayers:0,selectedAppointments:0}]}])
 assert.throws(()=>checkSeasonSnapshot({...data(),...patch},ctx));
});
test('invalid or stale review inputs never reach the save path',()=>{
 for(const patch of [{targetSeasonRef:'2027'},{start:'2028-02-30'},
 {returning:[{personId:'foreign',jerseyNo:'7'}]},{returning:[{personId:'p1',jerseyNo:'7'},{personId:'p2',jerseyNo:'7'}]},
 {staff:['foreign']}])assert.throws(()=>seasonDraftProposal(data(),ctx,{...values(),...patch},'b'.repeat(32)));
});

test('saved plan detail fails closed for mismatched counts, unavailable selections and self-review',()=>{
 const p={requestId:'b'.repeat(32),targetSeasonRef:'2028',returningPlayers:1,selectedAppointments:0};
 const d={...p,reviewRevision:'a'.repeat(64),reviewState:'pending',canReview:true,proposedByMe:false,start:'',end:'',
  keepTrainingDefaults:false,trainingDefaults:{venue:'',start:'',end:''},returning:[{personId:'p1',jerseyNo:'7',name:'Example',available:true}],staff:[]};
 assert.equal(checkSeasonDetail(d,p),d);
 for(const patch of [{requestId:'c'.repeat(32)},{returning:[]},{proposedByMe:true},{reviewState:'reviewed'},
 {returning:[{...d.returning[0],available:false}]}])assert.throws(()=>checkSeasonDetail({...d,...patch},p));
});

test('grant decisions reconcile selected people, staff and explicit omission',()=>{
 const d={requestId:'b'.repeat(32),reviewRevision:'a'.repeat(64),returning:[{personId:'p1'}],staff:[{staffId:'g1',role:'team_coach'}]};
 const v={requestId:d.requestId,planRevision:d.reviewRevision,returningWithoutGrant:0,candidates:[
  {sourceGrantId:'g1',role:'team_coach',name:'Coach',personId:null,accessRevision:'c'.repeat(64),state:'pending',canReview:false},
  {sourceGrantId:'g2',role:'team_player',name:'Player',personId:'p1',accessRevision:'d'.repeat(64),state:'omitted',canReview:false}]};
 assert.equal(checkSeasonAccess(v,d),v);
 for(const patch of [{returningWithoutGrant:1},{candidates:v.candidates.slice(1)},
 {candidates:[{...v.candidates[0],state:'omitted'},v.candidates[1]]},
 {candidates:[v.candidates[0],{...v.candidates[1],personId:'foreign'}]}])
 assert.throws(()=>checkSeasonAccess({...v,...patch},d));
});
