import test from 'node:test';
import assert from 'node:assert/strict';
import {buildTeamReport,reportPeriod,reportSections,ownerSections,reportCsv,visibleCount,visibleRate} from '../site/cloud-report-model.js';
import {validateReportRequest,projectReportResult,handleStage5Reports} from '../worker/stage5-reports.js';
const ctx={teamId:'team-a',season:'2027',club:'Fictional club',sport:'oztag'};
function snapshot(){
 const d={scope:'team',teamId:ctx.teamId,season:ctx.season,sport:ctx.sport,asOf:'2027-03-20T12:00:00Z',today:'2027-03-20',
 members:[{personId:'p1',name:'=FORMULA',status:'active',nameReason:'verified'},{personId:'p2',name:'',status:'inactive',nameReason:'unverified'}],
 sessions:[{id:'t1',kind:'training',date:'2027-03-01',status:'completed',version:0,title:'Training'},{id:'t2',kind:'training',date:'2027-03-02',status:'planned',version:0,title:'Missing roll'},{id:'t3',kind:'training',date:'2027-03-03',status:'cancelled',version:0,title:'Cancelled'},
 {id:'m1',kind:'match',date:'2027-03-04',status:'completed',version:0,title:'Cup match'},{id:'m2',kind:'match',date:'2027-03-05',status:'planned',version:0,title:'No result'},{id:'t4',kind:'training',date:null,status:'planned',version:0,title:'Undated'}],
 attendance:[{sessionId:'t1',personId:'p1',status:'late'},{sessionId:'t1',personId:'p2',status:'excused'}],availability:[{sessionId:'t1',personId:'p1',response:'yes'}],
 duties:[{id:'d1',sessionId:'t1',personId:'p1',name:'Helper',status:'confirmed',response:'yes',type:'support'}],
 competitions:[{id:'cup',name:'Cup',format:'tournament',season:'2027',division:'Mixed',status:'entered',start:'2027-03-01',end:'2027-03-05'}],
 fixtures:[{sessionId:'m1',competitionId:'cup'}],matches:[{sessionId:'m1',reason:'published',homeScore:0,awayScore:0,startingIds:['p1'],playedMs:{p1:120000}},{sessionId:'m2',reason:'unlinked',homeScore:null,awayScore:null,startingIds:[],playedMs:{}}],
 selections:[{sessionId:'m1',reason:'published',personIds:['p1','p2']}],jerseys:[],plays:[{id:'p',state:'published',name:'Play'}],assignments:[{sessionId:'t1',playId:'p',reason:'current'},{sessionId:'t2',playId:'p',reason:'revision-changed'}],
 adoptions:[{playId:'p',catalogueVersion:1,date:'2027-03-01'}],messages:[]};
 d.counts=Object.fromEntries(Object.entries(d).filter(([k,v])=>Array.isArray(v)&&k!=='matches').map(([k,v])=>[k,v.length]));
 return d;
}
test('report distinguishes missing, cancelled, historical marks, genuine zero result and actual playing time',()=>{
 const d=snapshot(),r=buildTeamReport(d,ctx,reportPeriod(d));
 assert.equal(r.squad,1);assert.equal(r.held,1);assert.equal(r.unknown,1);assert.equal(r.cancelled,1);assert.equal(r.marked,2);assert.equal(r.present,1);
 assert.equal(r.results.drawn,1);assert.equal(r.results.scored,0);assert.equal(r.results.withResult,1);
 assert.equal(r.players.find(x=>x.name==='=FORMULA').minutes,2);
 assert.equal(r.players.find(x=>x.name.startsWith('Player reference')).selected,1);
 assert.equal(r.completedDuties,0);assert.equal(r.confirmedDuties,1);assert.equal(r.assignmentReasons['revision-changed'],1);
 assert.equal(r.coverage.eligible,r.coverage.shown+Object.values(r.coverage.excluded).reduce((a,b)=>a+b,0));
 assert.equal(visibleRate(1,2),'Suppressed');assert.equal(visibleRate(0,0),'Not recorded');assert.equal(visibleCount(2),'Under 5');
 const csv=reportCsv(reportSections(r),{scope:'Team A',period:'Season',asOf:d.asOf});
 assert(csv.includes("\"'=FORMULA\""));assert(csv.includes('Not recorded'));assert(!csv.includes('personId'));
});
test('competition period uses explicit fixture link and date filtering; no inferred matches',()=>{
 const d=snapshot(),r=buildTeamReport(d,ctx,reportPeriod(d,'event',{competitionId:'cup'}));
 assert.equal(r.matches.length,1);assert.equal(r.coverage.excluded['outside-competition'],1);
 const range=buildTeamReport(d,ctx,reportPeriod(d,'custom',{from:'2027-03-02',to:'2027-03-03'}));
 assert.equal(range.marked,0);assert.equal(range.results.withResult,0);assert.equal(range.unknown,1);
 assert.throws(()=>reportPeriod(d,'custom',{from:'2027-02-30',to:'2027-03-01'}));
 assert.throws(()=>buildTeamReport(d,{...ctx,teamId:'other'},reportPeriod(d)));
 d.counts.sessions+=1;assert.throws(()=>buildTeamReport(d,ctx,reportPeriod(d)));
});
test('empty team does not report a fabricated attendance percentage or match result',()=>{
 const d=snapshot();for(const k of Object.keys(d.counts)){d[k]=[];d.counts[k]=0;}d.matches=[];
 const r=buildTeamReport(d,ctx,reportPeriod(d));
 assert.equal(r.marked,0);assert.equal(r.results.withResult,0);
 const rows=reportSections(r)[0].rows;
 assert(rows.some(x=>x[1]==='Not recorded'));assert(rows.some(x=>x[1]==='No results entered'));
});
const team={action:'team.read',teamId:'team-a',role:'team_coach'};
test('report input and output contracts reject role escalation, forged actor and cross-team result',()=>{
 assert(validateReportRequest(team));
 assert.equal(validateReportRequest({...team,actor:'forged'}),null);
 assert.equal(validateReportRequest({...team,role:'team_player'}),null);
 assert.equal(validateReportRequest({action:'owner.read',teamId:'team-a'}),null);
 const d=snapshot();d.members[0].email='hidden@example.test';
 const projected=projectReportResult({ok:true,code:'ready',data:d},team);
 assert.equal(projected.members[0].email,undefined);
 assert.equal(projectReportResult({ok:true,code:'ready',data:{...d,teamId:'other'}},team),null);
 d.counts.sessions++;assert.equal(projectReportResult({ok:true,code:'ready',data:d},team),null);
});
test('Worker uses verified identity, closed endpoint and no-store response',async()=>{
 const env={STAGE4_TACTICS_MODE:'enabled',STAGE3D3_REGISTRATION_MODE:'required',STAGE3D3_EXISTING_SHARED_WORKER_MODE:'preserve-legacy-pages',STAGE3D4_OWNER_ADMIN_MODE:'enabled',SUPABASE_URL:'https://fictional.supabase.co',SUPABASE_PUBLISHABLE_KEY:'sb_publishable_FictionalKey1234',SUPABASE_SERVICE_ROLE_KEY:'fictional.jwt.service_only'};
 const request=(body,auth=true)=>new Request('https://example.test/api/stage5/v1/reports',{method:'POST',headers:{'Content-Type':'application/json',...(auth?{Authorization:'Bearer fictional.signed.token'}:{})},body:JSON.stringify(body)});
 let called=0;
 const fetcher=async(url,init)=>{called++;if(url.endsWith('/auth/v1/user'))return {ok:true,json:async()=>({id:'11111111-1111-4111-8111-111111111111',email_confirmed_at:'yes'})};
 const p=JSON.parse(init.body);assert.equal(p.p_actor,'11111111-1111-4111-8111-111111111111');assert.equal(p.p_team,'team-a');
 return {ok:true,json:async()=>({ok:true,code:'ready',data:snapshot()})};};
 assert.equal((await handleStage5Reports(request(team,false),env,fetcher)).status,401);assert.equal(called,0);
 const r=await handleStage5Reports(request(team),env,fetcher);assert.equal(r.status,200);assert.equal(r.headers.get('cache-control'),'no-store');assert.equal(called,2);
});

test('history requests and results preserve current and historical exact scopes',()=>{
 const list={action:'history.list',teamId:'team-a',role:'team_coach'};
 const read={...list,action:'history.read',historyTeamId:'old-a'};
 assert.ok(validateReportRequest(list));assert.ok(validateReportRequest(read));
 for(const x of [{...read,historyTeamId:'team-a'},{...read,role:'team_player'},{...read,actor:'x'},{...list,historyTeamId:'old-a'}])
  assert.equal(validateReportRequest(x),null);
 const v={ok:true,code:'ready',data:{scope:'history',teamId:'team-a',seasons:[{teamId:'old-a',season:'2026',sport:'oztag',email:'private'}]}};
 assert.deepEqual(projectReportResult(v,list),{scope:'history',teamId:'team-a',seasons:[{teamId:'old-a',season:'2026',sport:'oztag'}]});
 assert.equal(projectReportResult({...v,data:{...v.data,teamId:'other'}},list),null);
 assert.equal(projectReportResult({ok:true,code:'ready',data:snapshot()},read),null);
 const d={...snapshot(),teamId:'old-a',season:'2026'};
 const projected=projectReportResult({ok:true,code:'ready',data:d},read);
 assert.equal(projected.teamId,'old-a');
 assert.equal(buildTeamReport(projected,{...ctx,teamId:'old-a',season:'2026'},reportPeriod(projected)).held,1);
});
test('PR314 report projection is reused byte-for-byte in private history helper',async()=>{
 const {readFile}=await import('node:fs/promises');
 const original=await readFile(new URL('../supabase/migrations/20261130020000_stage5_reports.sql',import.meta.url),'utf8');
 const candidate=await readFile(new URL('../supabase/migrations/20261207030000_phase4_season_history.sql',import.meta.url),'utf8');
 const start=' -- Refuse a partial report rather than silently truncating any source.\n';
 const block=original.slice(original.indexOf(start),original.indexOf('\nend;\n$$;',original.indexOf(start)));
 assert.ok(block.length>5000);
 assert.equal(candidate.split(block).length,2,'reuse exact report projection once');
});
