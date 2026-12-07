import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const root=new URL('../',import.meta.url);
const manifest=JSON.parse(readFileSync(new URL('test/fixtures/pr315-ui-copy.json',root),'utf8'));
const gitBlob=s=>{const b=Buffer.from(s,'utf8');return createHash('sha1').update('blob '+b.length+'\0').update(b).digest('hex');};
test('PR315 replaces only reviewed UI copy and preserves all other accepted source bytes',()=>{
 assert.equal(manifest.baseline,'c313fc19d04b67b0e80900393047315f23a069d8');
 assert.equal(manifest.files.length,12);
 assert.equal(manifest.files.reduce((n,f)=>n+f.edits.length,0),95);
 for(const f of manifest.files){
  assert.match(f.path,/^site\/(?:cloud-[a-z0-9-]+\.(?:html|js)|app\.js)$/);
  let src=readFileSync(new URL(f.path,root),'utf8');
  // Phase 4 owner-approved successor contract: reverse exactly the three
  // reviewed integration insertions, then run the unchanged PR315 proof.
  // Every other byte and all 95 historical copy replacements remain pinned.
  if(f.path==='site/cloud-management-experience.js'){
   for(const insertion of ["import {renderConnectedSeasonPlanner} from './cloud-season-planner.js';\n","      if(section==='Seasons')await renderConnectedSeasonPlanner({ctx,loading,query,ensure,ui,refresh:()=>open('Seasons')});\n","        button('Manage seasons',()=>void open('Seasons'),actions(c));\n"]){
    assert.equal(src.split(insertion).length,2,'Unexpected Phase 4 integration diff');
    src=src.replace(insertion,'');
   }
  }
  if(f.path==='site/cloud-team.js'){
   const added="    const history=card('Previous seasons of this team');\n    info('Only explicitly linked seasons that you have permission to view are shown. Previous seasons open read-only.',history);\n    const historyOut=h('div',{parent:history});\n    const loadHistory=button('Show previous seasons',async()=>{\n      if(!current()||loadHistory.disabled)return;\n      loadHistory.disabled=true;historyOut.replaceChildren();\n      try{\n        const list=await reportRead(ctx,current,{action:'history.list'});if(!current())return;\n        if(list?.scope!=='history'||list.teamId!==ctx.teamId||!Array.isArray(list.seasons)||\n          list.seasons.some(s=>s.sport!==ctx.sport||s.season>=ctx.season))throw Error('report-scope');\n        if(!list.seasons.length){info('No authorised previous seasons are available.',historyOut);return;}\n        const select=selectField(historyOut,'Previous season','historySeason',[['','Choose season'],...list.seasons.map(s=>[s.teamId,s.season])]);\n        const out=h('div',{parent:historyOut});\n        const view=button('Open previous season',async()=>{\n          if(!current()||view.disabled)return;\n          out.replaceChildren();const old=list.seasons.find(s=>s.teamId===select.value);if(!old)return;\n          view.disabled=true;select.disabled=true;\n          try{\n            const second=await reportRead(ctx,current,{action:'history.read',historyTeamId:old.teamId});if(!current())return;\n            const historicalContext={...ctx,teamId:old.teamId,season:old.season};\n            const oldReport=buildTeamReport(second,historicalContext,reportPeriod(second));\n            const activeReport=buildTeamReport(snapshot,ctx,reportPeriod(snapshot));\n            const meta={scope:teamDisplayName(ctx)+' · '+old.season+' (read-only)',period:'Whole season',asOf:second.asOf};\n            const sections=reportSections(oldReport);\n            info('Read-only season · '+old.season,out);\n            reportExportControls(out,sections,meta,current);\n            for(const section of sections)reportTable(section,out);\n            const comparison={title:'Whole-season comparison (same team)',head:['Season','Squad','Training held','Attendance of marked records','Results','Completed duties'],\n              rows:[oldReport,activeReport].map(r=>[r.season,visibleCount(r.squad),visibleCount(r.held),visibleRate(r.present,r.marked),\n                r.results.withResult?[r.results.won,r.results.drawn,r.results.lost].map(visibleCount).join(' / '):'Not recorded',visibleCount(r.completedDuties)])};\n            reportTable(comparison,out);\n          }catch(e){if(current())info(reportError(e),out);}\n          finally{if(current()){view.disabled=false;select.disabled=false;}}\n        },actions(historyOut));\n      }catch(e){if(current())info(reportError(e),historyOut);}\n      finally{if(current())loadHistory.disabled=false;}\n    },actions(history));\n";
   const revised="async function reportRead(context,current,history=null){\n  if(!current())throw Object.assign(Error(),{code:'scope-denied'});\n  const body=context.kind==='platform'?{action:'owner.read'}:{action:history?.action||'team.read',teamId:context.teamId,role:roleForAction(context,'report.summary'),...(history?.action==='history.read'?{historyTeamId:history.historyTeamId}:{})};", prior="async function reportRead(context,current){\n  if(!current())throw Object.assign(Error(),{code:'scope-denied'});\n  const body=context.kind==='platform'?{action:'owner.read'}:{action:'team.read',teamId:context.teamId,role:roleForAction(context,'report.summary')};";
   assert.equal(src.split(added).length,2,'Unexpected historical report integration');
   assert.equal(src.split(revised).length,2,'Unexpected historical report request contract');
   src=src.replace(added,'').replace(revised,prior);
  }
  for(const [before,after] of [...f.edits].reverse()){
   assert.notEqual(before,after);
   assert.equal(src.split(after).length,2,'Missing or ambiguous reviewed copy: '+f.path+' '+after);
   src=src.replace(after,before);
  }
  assert.equal(gitBlob(src),f.baselineBlob,'Unexpected non-copy change: '+f.path);
 }
});
test('legal acknowledgement and commercial contribution consent stay exact',()=>{
 const registration=readFileSync(new URL('site/cloud-registration.html',root),'utf8');
 for(const text of ['I have read and accept the linked application terms.','I have read and acknowledge the linked privacy notice.','Optional: I would like to receive non-essential marketing communications.'])assert(registration.includes(text));
 const team=readFileSync(new URL('site/cloud-team.js',root),'utf8');
 assert(team.includes('I authored this exact published revision, have permission to share it with the Platform Owner for review and possible free or commercial distribution, and have removed all personal and confidential information. Existing team copies may remain if I later withdraw future use. Submit?'));
 assert(team.includes('Not recorded is not zero.'));
 assert(team.includes('Saving a draft removes the previous publication.'));
});
