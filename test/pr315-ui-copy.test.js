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
