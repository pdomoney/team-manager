import test from 'node:test';
import assert from 'node:assert/strict';
import {validateStage3D5,isStage3D5Read} from '../src/stage3d5-management-contract.js';
const envelope={teamId:'synthetic-team',role:'team_coach',action:'season.read',input:{}};
const proposal={sourceTeamId:'synthetic-team',sourceSeasonRef:'2027',targetSeasonRef:'2028',
 start:'',end:'',expectedRevision:'a'.repeat(64),requestId:'b'.repeat(32),returning:[],staff:[],keepTrainingDefaults:false};
test('connected planning accepts only the selected coach or manager team',()=>{
 assert.ok(validateStage3D5(envelope));
 assert.ok(validateStage3D5({...envelope,role:'team_manager'}));
 assert.equal(isStage3D5Read('season.read'),true);
 assert.equal(isStage3D5Read('season.plan'),false);
 for(const role of ['team_player','team_assistant','team_volunteer','platform_owner'])assert.equal(validateStage3D5({...envelope,role}),null);
 assert.equal(validateStage3D5({...envelope,input:{teamId:'other-team'}}),null);
});
test('draft input validates exactly and cannot activate or approve anything',()=>{
 const value={...envelope,action:'season.plan',input:proposal};
 assert.ok(validateStage3D5(value));
 assert.equal(validateStage3D5({...value,teamId:'other-team'}),null);
 assert.equal(validateStage3D5({...value,input:{...proposal,activate:true}}),null);
 assert.equal(validateStage3D5({...value,action:'season.activate'}),null);
});

test('saved plan detail and independent review accept only exact scoped fields',()=>{
 const input={requestId:'b'.repeat(32)};
 const request={...envelope,action:'season.detail',input};
 assert.ok(validateStage3D5(request));assert.equal(isStage3D5Read('season.detail'),true);
 assert.equal(validateStage3D5({...request,input:{...input,reviewer:'forged'}}),null);
 const review={...request,action:'season.review',input:{...input,expectedRevision:'a'.repeat(64),confirmed:true}};
 assert.ok(validateStage3D5(review));assert.equal(isStage3D5Read('season.review'),false);
 for(const patch of [{confirmed:false},{expectedRevision:'bad'},{activate:true},{roleGrants:[]}])
  assert.equal(validateStage3D5({...review,input:{...review.input,...patch}}),null);
 assert.equal(validateStage3D5({...review,role:'team_player'}),null);
});

test('grant review requests cannot supply new roles, accounts or activation instructions',()=>{
 const input={requestId:'b'.repeat(32)};
 assert.ok(validateStage3D5({...envelope,action:'season.access.read',input}));
 assert.equal(isStage3D5Read('season.access.read'),true);
 const r={...envelope,action:'season.access.review',input:{...input,sourceGrantId:'grant-a',expectedRevision:'a'.repeat(64),decision:'approve',confirmed:true}};
 assert.ok(validateStage3D5(r));assert.equal(isStage3D5Read('season.access.review'),false);
 for(const patch of [{accountId:'x'},{role:'team_coach'},{activate:true},{decision:'grant'},{confirmed:false}])
  assert.equal(validateStage3D5({...r,input:{...r.input,...patch}}),null);
});
