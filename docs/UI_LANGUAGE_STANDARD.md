# Team Manager UI language standard

**Adopted for PR315.** Approved by the product owner on the PR314 baseline. Inspired by ASD-STE100 Simplified Technical English; this is a product-specific writing convention, not a claim of formal ASD-STE100 compliance or an implementation of its controlled dictionary.

## Purpose
Help coaches, managers, players, volunteers and owners use the application without technical knowledge. Keep the accepted screen structure and sporting language.

## Writing rules
- Use Australian English. Use familiar words. Keep the same word for the same function.
- Aim for no more than 20 words in a procedural instruction and 25 words in a description. Use one action per sentence. Break long instructions into separate sentences when useful. Names, exact legal text and necessary security explanations may need exceptions.
- Start an instruction with an action: Select, Enter, Review, Save, Approve, Publish, Copy, Download, Print, Confirm, Return, Refresh, Sign in or Sign out. Use Drag for diagram actions. Do not confuse select with drag.
- Name the object and its location where needed. Use the actual button or screen label. Do not say "click here" without context.
- Use active sentences when the actor is known. Do not invent an actor or a successful outcome.
- Error: state the problem, known effect and next safe action. If the outcome is uncertain, say it is not confirmed; refresh and check before retrying. Do not promise recovery or access that the app cannot verify.
- Loading, no records, unavailable, unauthorised and failed checks are distinct states. Do not confuse zero with not recorded. Do not describe suppressed counts as zero.
- Before a consequential action, state its effect and scope, including who can see the result. Keep clear the distinction between saving a draft, approval, publication, withdrawal, prepared and sent. Manual WhatsApp sharing remains manual.
- Keep independent identity checks, adult-only scope, current policy acknowledgement, exact-team permission, official competition boundaries and template contribution consent explicit. Do not simplify away a warning or change legal acknowledgement text.
- Prefer text changes in existing components. Do not change selectors, DOM IDs, form fields, role identifiers, storage keys, API contracts, calculations, designs or navigation for a copy-only release.

## Product terminology
| Use | Avoid in ordinary instructions |
| --- | --- |
| Team, club, season, squad | Working context, roster projection |
| Approved role, permission | Grant, server grant |
| Player, Coach, Head Coach, Assistant Coach, Team Manager, Volunteer, Platform Owner | Internal role codes |
| Sign in, sign out, account | Authentication, session token |
| Version of a play or fixture | Revision identifier (retain technical version where needed for review) |
| Current published play, draft, play workspace | E5 implementation details (retain E5 where identifying a supported file format) |
| Attendance, availability, roll call, fixture, try, interchange | Generic technical substitutes |
| No records, not recorded, hidden counts | Null, suppressed cohort, missing projection |
| Competition organiser | Provider/authority jargon when organiser is the actual authority |

## Examples
| Before | After |
| --- | --- |
| Select a team chip to open only the functions approved for that team. | Select a team to view the functions you can use. |
| This record changed on another device. Refresh to review the latest version before trying again. | Another device changed this record. Refresh the page. Review the changes and try again. |
| Report evidence did not reconcile. No partial results are shown. | The report data did not pass its checks. No partial results are shown. |
| The play workspace could not start. Return to plays and try again. No changes were saved. | Could not open the play workspace. No changes were saved. Return to Plays and try again. |

## Review and testing
Review the copy with a representative Coach, Manager, Player and Volunteer. Check the Platform Owner separately. Verify mobile and desktop navigation, wrapping, keyboard access and the existing positive and negative journeys. Check that every changed instruction has the same supported effect and permissions. Where a browser test checks a revised message, update the expected wording, not the behavioural assertion. Preserve necessary legal wording, warnings and source-specific sports terminology. Use judgement rather than claiming formal compliance from a word count.

PR315: 95 reviewed replacements across 12 UI source files. The reviewed copy fixture and test reconstruct the exact PR314 Git blobs; all non-copy bytes must match. This is an immutable PR315 regression record, not a demand to revert future authorised UI edits. Future changes to these files should extend/rebase this test through an explicitly reviewed new copy contract, not silently change the PR315 baseline. The original play workspace shares app.js with the legacy view; only nine instructional strings in the play editor are changed there. Existing release-builder copy anchors, labels and legal consent are unchanged. The legacy application is not comprehensively rewritten. No production migration or deployment is authorised by this development commit.
