// Phase 4: pure planning contract. This validates input and a reviewed snapshot;
// it does not authenticate an actor, approve access, issue jerseys or save data.
const ID = /^[A-Za-z0-9][A-Za-z0-9:_-]{0,99}$/;
const YEAR = /^20\d{2}$/;
const REVISION = /^[a-f0-9]{64}$/;
const REQUEST = /^[a-f0-9]{32}$/;
const NUMBER = /^(?:0|[1-9]\d{0,2})$/;
const own = v => v !== null && typeof v === 'object' &&
  [Object.prototype, null].includes(Object.getPrototypeOf(v));
const exact = (v, keys) => own(v) && Object.keys(v).length === keys.length &&
  keys.every(k => Object.hasOwn(v,k));
const matches = (v, re) => typeof v === 'string' && re.test(v);
const distinct = a => new Set(a).size === a.length;
const ids = (a, max) => Array.isArray(a) && a.length <= max &&
  Array.from(a).every(x => matches(x,ID)) && distinct(a);
const date = v => {
  if (v === '') return true;
  if (!matches(v,/^20\d{2}-\d{2}-\d{2}$/)) return false;
  const d = new Date(v+'T00:00:00Z');
  return Number.isFinite(+d) && d.toISOString().slice(0,10) === v;
};
const deny = code => ({ok:false,code});

// Input is a proposal, not an instruction to create a team or grant roles.
// Every identifier, snapshot revision and permission must be rechecked inside
// the future transactional service. Staff IDs describe reviewed appointments,
// never a grant to clone. New people use independently verified intake later.
export function validateSeasonRollover(input) {
  if (!exact(input,['sourceTeamId','sourceSeasonRef','targetSeasonRef','start','end',
    'expectedRevision','requestId','returning','staff','keepTrainingDefaults']) ||
    !matches(input.sourceTeamId,ID) || !matches(input.sourceSeasonRef,YEAR) ||
    !matches(input.targetSeasonRef,YEAR) || input.targetSeasonRef <= input.sourceSeasonRef ||
    !date(input.start) || !date(input.end) ||
    (input.start && input.end && input.end < input.start) ||
    !matches(input.expectedRevision,REVISION) || !matches(input.requestId,REQUEST) ||
    typeof input.keepTrainingDefaults !== 'boolean' || !ids(input.staff,100) ||
    !Array.isArray(input.returning) || input.returning.length > 500 ||
    !Array.from(input.returning).every(p=>exact(p,['personId','jerseyNo']) && matches(p.personId,ID) &&
      (p.jerseyNo==='' || matches(p.jerseyNo,NUMBER)))) return deny('invalid-request');
  const people = input.returning.map(p=>p.personId);
  const numbers = input.returning.map(p=>p.jerseyNo).filter(n=>n!=='');
  if (!distinct(people) || !distinct(numbers)) return deny('duplicate-selection');
  return {ok:true,code:'valid-proposal',plan:{...input,
    returning:input.returning.map(p=>({...p})),staff:[...input.staff]}};
}

// Only a server-authorised, bounded planning snapshot may be supplied here.
// No names, contact details, health information, grants or historical events
// are needed. The return is an independent draft and never implies eligibility.
export function reviewSeasonRollover(input,snapshot) {
  const checked = validateSeasonRollover(input);
  if (!checked.ok) return checked;
  if (!exact(snapshot,['teamId','seasonRef','revision','seasonRefs','personIds','staffIds']) ||
    !matches(snapshot.teamId,ID) || !matches(snapshot.seasonRef,YEAR) ||
    !matches(snapshot.revision,REVISION) || !Array.isArray(snapshot.seasonRefs) ||
    snapshot.seasonRefs.length>100 || !Array.from(snapshot.seasonRefs).every(s=>matches(s,YEAR)) ||
    !distinct(snapshot.seasonRefs) || !snapshot.seasonRefs.includes(snapshot.seasonRef) ||
    !ids(snapshot.personIds,500) || !ids(snapshot.staffIds,100)) return deny('invalid-snapshot');
  const p = checked.plan;
  if (snapshot.teamId!==p.sourceTeamId || snapshot.seasonRef!==p.sourceSeasonRef)
    return deny('scope-denied');
  if (snapshot.revision!==p.expectedRevision) return deny('stale-version');
  if (snapshot.seasonRefs.includes(p.targetSeasonRef)) return deny('season-exists');
  const people=new Set(snapshot.personIds),staff=new Set(snapshot.staffIds);
  if (p.returning.some(x=>!people.has(x.personId)) || p.staff.some(x=>!staff.has(x)))
    return deny('selection-unavailable');
  return {ok:true,code:'ready-for-review',plan:p,summary:{
    status:'planned',returningPlayers:p.returning.length,
    notSelectedPlayers:snapshot.personIds.length-p.returning.length,
    selectedAppointments:p.staff.length,keepTrainingDefaults:p.keepTrainingDefaults,
    newRoleGrants:0,jerseysIssued:0,recordsCopied:0}};
}
