// Pure report projection. Preserve the original report calculations wherever
// their input semantics are supported by the cloud snapshot.
import {attendanceTrend,plannedVsActual,teamRecord,volunteerLoad} from './model.js';
import {originalJerseyReportFromCloud} from './cloud-original-model-adapter.js';
const DAY=/^\d{4}-\d{2}-\d{2}$/;
const date=x=>typeof x==='string'&&DAY.test(x)&&Number.isFinite(Date.parse(x+'T00:00:00Z'))&&new Date(x+'T00:00:00Z').toISOString().slice(0,10)===x;
const records=['members','sessions','attendance','availability','duties','competitions','fixtures','matches','selections','jerseys','plays','assignments','adoptions','messages'];
const unique=(rows,key)=>{const m=new Map();for(const row of rows){const id=key(row);if(!id||m.has(id))throw Error('ambiguous-report-record');m.set(id,row);}return m;};
const addDays=(d,n)=>{const x=new Date(d+'T00:00:00Z');x.setUTCDate(x.getUTCDate()+n);return x.toISOString().slice(0,10);};
const num=x=>Number.isSafeInteger(x)&&x>=0;
const text=x=>typeof x==='string'?x:'';
const attended=x=>x==='present'||x==='late';
export const visibleCount=n=>n===null||n===undefined?'Not recorded':n>0&&n<5?'Under 5':String(n);
export const visibleRate=(n,d)=>!d?'Not recorded':d<5||(n>0&&n<5)||(d-n>0&&d-n<5)?'Suppressed':Math.round(n/d*100)+'%';
export function reportPeriod(snapshot,kind='season',value={}){
 if(kind==='recent')return {kind,from:addDays(snapshot.today,-55),to:snapshot.today,label:'Last 8 weeks'};
 if(kind==='custom'){
  if(!date(value.from)||!date(value.to)||value.from>value.to)throw Error('invalid-report-period');
  return {kind,from:value.from,to:value.to,label:value.from+' to '+value.to};
 }
 if(kind==='event'){
  const comp=snapshot.competitions.find(c=>c.id===value.competitionId);
  if(!comp)throw Error('invalid-report-period');
  return {kind,competitionId:comp.id,from:comp.start||'',to:comp.end||comp.start||'',label:comp.name};
 }
 if(kind!=='season')throw Error('invalid-report-period');
 return {kind,from:'',to:'',label:'Whole season ('+snapshot.season+')'};
}
export function buildTeamReport(snapshot,context,period){
 if(snapshot?.scope!=='team'||snapshot.teamId!==context.teamId||snapshot.season!==context.season||!date(snapshot.today)||!snapshot.counts)throw Error('report-scope');
 for(const k of records)if(!Array.isArray(snapshot[k])||(k!=='matches'&&snapshot[k].length!==snapshot.counts[k]))throw Error('report-incomplete');
 const people=unique(snapshot.members,x=>x.personId), sessions=unique(snapshot.sessions,x=>x.id);
 const matchMap=unique(snapshot.matches,x=>x.sessionId), selectMap=unique(snapshot.selections,x=>x.sessionId);
 unique(snapshot.attendance,x=>x.sessionId+'|'+x.personId);unique(snapshot.availability,x=>x.sessionId+'|'+x.personId);
 if([...snapshot.attendance,...snapshot.availability].some(r=>!sessions.has(r.sessionId)||!people.has(r.personId)))throw Error('report-unlinked-record');
 if(snapshot.sessions.filter(s=>s.kind==='match').length!==matchMap.size||[...matchMap.keys()].some(k=>sessions.get(k)?.kind!=='match'))throw Error('report-incomplete');
 const linked=new Map();for(const f of snapshot.fixtures){if(!linked.has(f.sessionId))linked.set(f.sessionId,[]);linked.get(f.sessionId).push(f.competitionId);}
 const within=d=>date(d)&&(!period.from||d>=period.from)&&(!period.to||d<=period.to);
 const periodReason=s=>{
  if(!date(s.date))return 'undated';
  if(period.kind==='event'){
   if(s.kind==='match'){const links=linked.get(s.id)||[];if(!links.includes(period.competitionId))return 'outside-competition';if(links.length!==1)return 'ambiguous-link';}
   else if(!period.from||!period.to)return 'competition-dates-unavailable';
  }
  return within(s.date)?'included':'outside-period';
 };
 const chosen=snapshot.sessions.filter(s=>periodReason(s)==='included'), ids=new Set(chosen.map(s=>s.id));
 const byAttendance=new Map(),byRsvp=new Map();
 for(const a of snapshot.attendance){if(!['present','late','absent','excused'].includes(a.status))throw Error('report-invalid-attendance');if(!byAttendance.has(a.sessionId))byAttendance.set(a.sessionId,Object.create(null));byAttendance.get(a.sessionId)[a.personId]=a.status==='excused'?'apology':a.status;}
 for(const a of snapshot.availability){if(a.response===null)continue;if(!['yes','no','maybe'].includes(a.response))throw Error('report-invalid-rsvp');if(!byRsvp.has(a.sessionId))byRsvp.set(a.sessionId,Object.create(null));byRsvp.get(a.sessionId)[a.personId]=a.response;}
 const training=chosen.filter(s=>s.kind==='training').map(s=>({...s,cancelled:s.status==='cancelled',attendance:byAttendance.get(s.id)||{},rsvp:byRsvp.get(s.id)||{}}));
 // Only completed sessions or past sessions with evidence are treated as held.
 // A past planned session without a roll call has unknown occurrence.
 const past=training.filter(s=>s.date<=snapshot.today).sort((a,b)=>a.date.localeCompare(b.date)||a.id.localeCompare(b.id));
 const trend=attendanceTrend(past,snapshot.today);
 const recorded=trend.filter(s=>s.status==='recorded');
 const marked=recorded.reduce((n,s)=>n+s.marked,0), present=recorded.reduce((n,s)=>n+s.attended,0);
 const held=past.filter(s=>!s.cancelled&&(s.status==='completed'||Object.keys(s.attendance).length)).length;
 const unknown=past.filter(s=>!s.cancelled&&s.status!=='completed'&&!Object.keys(s.attendance).length).length;
 const pva=plannedVsActual(past,snapshot.today);
 const active=snapshot.members.filter(p=>p.status==='active');
 const labels=new Map(snapshot.members.map((p,i)=>[p.personId,p.name||'Player reference '+(i+1)]));
 const matches=chosen.filter(s=>s.kind==='match').map(s=>{
  const m=matchMap.get(s.id);if(!m)throw Error('report-incomplete');
  if(m.reason==='published'&&(!num(m.homeScore)||!num(m.awayScore)))throw Error('report-invalid-result');
  return {...s,reason:m.reason,source:m,status:s.status==='cancelled'?'cancelled':m.reason==='published'?'played':'scheduled',
   result:m.reason==='published'?{us:m.homeScore,them:m.awayScore}:{}};
 });
 const results=teamRecord(matches,snapshot.today);
 const completedMatches=matches.filter(m=>m.reason==='published');
 const selections=matches.map(m=>({match:m,selection:selectMap.get(m.id)})).filter(x=>x.match.status!=='cancelled'&&x.selection?.reason==='published'&&x.match.date<=snapshot.today);
 const participants=snapshot.members.filter(p=>p.status==='active'||past.some(s=>Object.hasOwn(s.attendance,p.personId)||Object.hasOwn(s.rsvp,p.personId))||
  selections.some(x=>x.selection.personIds.includes(p.personId))||completedMatches.some(m=>m.source.startingIds.includes(p.personId)||Object.hasOwn(m.source.playedMs,p.personId)));
 const players=participants.map(p=>{
  const a=past.filter(s=>!s.cancelled&&Object.hasOwn(s.attendance,p.personId)).map(s=>s.attendance[p.personId]);
  const r=chosen.filter(s=>s.status!=='cancelled'&&Object.hasOwn(byRsvp.get(s.id)||{},p.personId)).map(s=>byRsvp.get(s.id)[p.personId]);
  const starts=completedMatches.filter(m=>m.source.startingIds.includes(p.personId)).length;
  const times=completedMatches.map(m=>Object.hasOwn(m.source.playedMs,p.personId)?m.source.playedMs[p.personId]:null).filter(num);
  return {name:labels.get(p.personId),status:p.status,marked:a.length,attended:a.filter(attended).length,
   late:a.filter(x=>x==='late').length,excused:a.filter(x=>x==='apology').length,absent:a.filter(x=>x==='absent').length,
   replies:r.length,yes:r.filter(x=>x==='yes').length,no:r.filter(x=>x==='no').length,maybe:r.filter(x=>x==='maybe').length,
   selected:selections.length?selections.filter(x=>x.selection.personIds.includes(p.personId)).length:null,
   starts:completedMatches.length?starts:null,minutes:times.length?Math.round(times.reduce((n,x)=>n+x,0)/600)/100:null,
   heat:past.slice(-10).map(s=>s.cancelled?'cancelled':s.attendance[p.personId]||'not recorded')};
 });
 const includedDuties=snapshot.duties.filter(d=>ids.has(d.sessionId)&&sessions.get(d.sessionId).status!=='cancelled'&&['assigned','confirmed','completed'].includes(d.status));
 const dutyLabels=new Map();includedDuties.forEach((d,i)=>{if(!dutyLabels.has(d.personId))dutyLabels.set(d.personId,d.name||'Volunteer reference '+(i+1));});
 const tasks=includedDuties.map(d=>({date:sessions.get(d.sessionId).date,people:[{who:d.personId,status:d.status==='completed'?'done':d.response==='no'?'no':d.status==='confirmed'?'yes':'invited'}]}));
 const load=volunteerLoad({tasks},snapshot.today);
 const volunteerRows=Object.entries(load).map(([id,r])=>({name:dutyLabels.get(id),...r}));
 const compRows=snapshot.competitions.filter(c=>period.kind!=='event'||c.id===period.competitionId).map(c=>{
  const ms=matches.filter(m=>{const links=linked.get(m.id)||[];return links.length===1&&links[0]===c.id;});
  return {name:c.name,division:c.division,status:c.status,record:teamRecord(ms,snapshot.today)};
 });
 const periodAssignments=snapshot.assignments.filter(a=>ids.has(a.sessionId));
 const assignmentReasons={};periodAssignments.forEach(a=>{assignmentReasons[a.reason]=(assignmentReasons[a.reason]||0)+1;});
 const adoptionCount=snapshot.adoptions.filter(a=>within(a.date)).length;
 // Adoption is a date-based metric, not proof that a template was used in a tournament.
 const jersey=originalJerseyReportFromCloud({context,members:snapshot.members.map(p=>({...p,name:labels.get(p.personId)})),jerseys:snapshot.jerseys});
 const upcoming=chosen.filter(s=>s.status==='planned'&&s.date>=snapshot.today&&s.date<=addDays(snapshot.today,28)&&['training','match'].includes(s.kind));
 const loose=upcoming.map(s=>({title:s.title||s.kind,sessionId:s.id,date:s.date,missing:active.filter(p=>!byRsvp.get(s.id)?.[p.personId]).length,
  selection:s.kind==='match'&&selectMap.get(s.id)?.reason!=='published'})).filter(r=>r.missing||r.selection);
 const matchReasons={};matches.forEach(m=>{matchReasons[m.reason]=(matchReasons[m.reason]||0)+1;});
 const excluded={};snapshot.sessions.forEach(s=>{const k=periodReason(s);if(k!=='included')excluded[k]=(excluded[k]||0)+1;});
 return {scope:'team',teamId:snapshot.teamId,season:snapshot.season,sport:snapshot.sport,asOf:snapshot.asOf,period,
  squad:active.length,held,unknown,cancelled:past.filter(s=>s.cancelled).length,recorded:recorded.length,missing:trend.filter(s=>s.status==='missing').length,marked,present,trend,pva,players,heatDates:past.slice(-10).map(s=>s.date),
  results,matchReasons,matches:matches.map(m=>({title:m.title||'Match',date:m.date,reason:m.reason,score:m.reason==='published'?m.source.homeScore+'–'+m.source.awayScore:'Not recorded'})),
  selections:selections.length,compRows,volunteerRows,dutyCount:includedDuties.length,completedDuties:includedDuties.filter(d=>d.status==='completed').length,
  confirmedDuties:includedDuties.filter(d=>d.status==='confirmed').length,
  publishedPlays:snapshot.plays.filter(p=>p.state==='published'&&p.name).length,assignmentReasons,adoptionCount,
  jersey,loose,pendingMessages:snapshot.messages.filter(m=>within(m.date)&&m.status==='prepared'&&m.historyState==='active').length,
  coverage:{eligible:snapshot.sessions.length,shown:chosen.length,excluded,unnamed:snapshot.members.filter(p=>!p.name).length,
   omittedJerseys:jersey.omissions.length,attendanceDenominator:'Recorded marks only; historical eligible squad not captured'}};
}
// Shared display/export rows: suppression is applied before rendering or CSV.
export function reportSections(r){
 const c=visibleCount,rate=visibleRate;
 const rec=r.results;
 const stats=[['Current active squad',c(r.squad)],['Sessions held (evidenced)',c(r.held)],['Attendance of recorded marks',rate(r.present,r.marked)],
 ['Won – drawn – lost',rec.withResult?[rec.won,rec.drawn,rec.lost].map(c).join(' / '):'No results entered'],
 ['Completed duties',r.dutyCount?c(r.completedDuties)+' / '+c(r.dutyCount):'Not recorded']];
 const pva=Object.entries(r.pva.rows).map(([k,v])=>[({yes:'Attending',no:'Not attending',maybe:'Unsure',none:'No recorded reply'})[k],c(v.came),c(v.missed),rate(v.came,v.came+v.missed)]);
 return [
 {title:'At a glance',head:['Measure','Value'],rows:stats},
 {title:'Training turnout',head:['Date','Attendance','Recorded marks','State'],rows:r.trend.map(t=>[t.date,c(t.attended),c(t.marked),t.status])},
 {title:'Said they’d come, and did',head:['Reply','Came','Did not','Came %'],rows:r.pva.used?pva:[]},
 {title:'Player attendance and availability',head:['Player','Squad status','Attended / marked','Attendance','Late','Excused','Absent','Yes / maybe / no (recorded)'],
  rows:r.players.map(p=>[p.name,p.status,p.marked?p.attended+'/'+p.marked:'Not recorded',p.marked?Math.round(p.attended/p.marked*100)+'%':'Not recorded',p.marked?p.late:'Not recorded',p.marked?p.excused:'Not recorded',p.marked?p.absent:'Not recorded',p.replies?[p.yes,p.maybe,p.no].join(' / '):'Not recorded'])},
 {title:'Match performance summary',head:['Measure','Value'],rows:[['Published results',rec.withResult?c(rec.withResult):'Not recorded'],['Points for',rec.scoredGames?rec.scored:'Not recorded'],['Points against',rec.scoredGames?rec.conceded:'Not recorded'],['Points differential',rec.scoredGames?rec.diff:'Not recorded']]},
 {title:'Match results',head:['Date','Match','Result','Evidence'],rows:r.matches.map(m=>[m.date,m.title,m.score,m.reason])},
 {title:'Competition and tournament results',head:['Competition','Division','Entry','Fixtures','Won / drawn / lost','Points for / against'],rows:r.compRows.map(x=>[x.name,x.division,x.status,c(x.record.matches),x.record.withResult?[x.record.won,x.record.drawn,x.record.lost].map(c).join(' / '):'No results entered',x.record.scoredGames?x.record.scored+' / '+x.record.conceded:'Not recorded'])},
 {title:'Player selection and participation',head:['Player','Selected in current published squads','Starting appearances','Recorded minutes'],rows:r.players.map(p=>[p.name,p.selected??'Not recorded',p.starts??'Not recorded',p.minutes??'Not recorded'])},
 {title:'Tactics and plays',head:['Measure','Value'],rows:[['Current published play library (whole team)',c(r.publishedPlays)],['Template adoptions in date range (not match use)',c(r.adoptionCount)],...Object.entries(r.assignmentReasons).map(([k,v])=>['Session assignments: '+k,c(v)]),['Actual on-field play use','Not recorded']]},
 {title:'Volunteering',head:['Person','Completed','Upcoming confirmed','Upcoming invited','Declined','Past unmarked'],rows:r.volunteerRows.map(v=>[v.name,v.done,v.accepted,v.invited,v.declined,v.unmarked])},
 {title:'Jersey inventory (current season)',head:['Player','Squad','Jersey','Status'],rows:r.jersey.rows.map(p=>[p.name,p.inSquad?'Current':'Former',p.open.map(j=>j.number).join(', ')||p.number||'Not recorded',p.status])},
 {title:'Loose ends (next 28 days within selected period)',head:['Date','Session','Missing replies from current active squad','Selection'],rows:r.loose.map(x=>[x.date,x.title,c(x.missing),x.selection?'No current published squad':'—'])},
 {title:'Coverage and omissions',head:['Evidence','Value'],rows:[['Sessions in exact team',c(r.coverage.eligible)],['Sessions within period',c(r.coverage.shown)],...Object.entries(r.coverage.excluded).map(([k,v])=>['Excluded: '+k,c(v)]),
 ['Missing roll calls',c(r.missing)],['Past planned sessions with no evidence of occurrence',c(r.unknown)],['Cancelled training',c(r.cancelled)],['Roll calls used',c(r.recorded)],['Attendance denominator',r.coverage.attendanceDenominator],
 ['RSVP + roll call sessions',c(r.pva.used)],['RSVP but no roll call',c(r.pva.noRoll)],['Roll call but no RSVP',c(r.pva.noRsvp)],['Unverified/ambiguous display names',c(r.coverage.unnamed)],
 ['Unlinked jersey issues',c(r.coverage.omittedJerseys)],...Object.entries(r.matchReasons).map(([k,v])=>['Match records: '+k,c(v)]),
 ['Confirmed but not completed duties',c(r.confirmedDuties)],['Prepared messages not confirmed sent',c(r.pendingMessages)],['Position usage','Not recorded: starting IDs do not identify positions']]}
 ];
}
const ownerLabels={activeAccounts:'Active accounts',activeTeams:'Active teams',invitations:'Invitations recorded',pendingInvitations:'Pending invitations',activatedInvitations:'Activated invitations',ownerTemplates:'Active owner-authored templates',submittedContributions:'Submitted contributions',withdrawnContributions:'Withdrawn contributions',freeTemplates:'Current free templates',premiumTemplates:'Current premium templates (locked)',templateAdoptions:'Template adoptions'};
export function ownerSections(snapshot){
 if(snapshot?.scope!=='platform'||!snapshot.metrics||!Object.keys(ownerLabels).every(k=>num(snapshot.metrics[k])))throw Error('report-scope');
 return [{title:'Platform operational counts (current snapshot)',head:['Measure','Value'],rows:Object.entries(ownerLabels).map(([k,l])=>[l,visibleCount(snapshot.metrics[k])])}];
}
export function csvCell(v){let s=String(v??'');if(/^[\s\u0000-\u001f]*[=+\-@]/.test(s)||/^[\t\r\n]/.test(s))s="'"+s;return '"'+s.replaceAll('"','""')+'"';}
export function reportCsv(sections,metadata){
 const rows=[['Scope',metadata.scope],['Period',metadata.period],['As of',metadata.asOf]];
 for(const s of sections)rows.push([], [s.title],s.head,...s.rows);
 return rows.map(r=>r.map(csvCell).join(',')).join('\r\n')+'\r\n';
}
export function reportText(sections,metadata){
 return [metadata.scope+' — '+metadata.period,'As of '+metadata.asOf,...sections.flatMap(s=>[s.title,...s.rows.map(row=>row.join(' · '))])].join('\n');
}
