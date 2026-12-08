# Implementation sequence — Life Simulator psychology inside The Sims 4

M0 [DONE, portable only] Original source export (Godot v20), 103+3 fields,
19 simultaneous emotions, 13 memory kinds, nine worldview axes, seven values.
TS4 Python kernel, private local state, bounded and validated APIs.

M0b [DONE, portable only] Additional independent explicit
willingness-to-understand, perspective-taking and empathic-concern axes;
identity.libido and identity.drive_dysregulation, asexual/aromantic flags;
6 independent dynamic body/intimate meters: general arousal, positive
arousal, stress, perceived threat, adult sexual arousal and sexual preoccupation.
Verified adult opt-in, safe-profile editor and import. No arousal-to-consent.

M0c [DONE, portable only] Panic module with multi-signal onset, episode
duration, cooldown, recovery, calming/support choices, and private high-distress
urge indicator. SH is NOT an autonomous action; optional off-screen narrative
requires explicit mature opt-in and verified game event. Default muted, full
requires adult gate. No graphical content, injury mechanics, coercion or rewards.

M1 [MOCK TESTED ONLY] `.ts4script` console bootstrap and verified-completed
interaction adapter. 60 offline unit tests, including 8-character/7-day private-state stress. Real Sims4 launch, patch compatibility,
actual SimInfo age, interaction callback hooks and persistent game service
access **NOT TESTED**. Obtain a current install to confirm.

M1b [IMPLEMENTED IN SOURCE / GAME TEST PENDING] S4CL listener for
`S4CLInteractionOutcomeEvent.is_success()`, validated exact tuning IDs,
real SimInfo actor+target, unique completion token, private emotional memory
updates. `PsychologicalAutonomy` selects limited safe follow-up actions
from personality, memory, emotions and trust, then calls S4CL's
`CommonSimInteractionUtils.queue_super_interaction` with explicit verified
IDs. All actions OFF by default/after each restart, configurable and bounded.
Mock integration tests verify S4CL-shaped dispatch; actual game has NOT
been run. See docs/s4cl-autonomy-alpha04.md for CLI testing and safeguards.

M2 [PARTIALLY IMPLEMENTED / ACTUAL GAME TEST PENDING] Hook first actual TS4 *completed* dialogue event into
VerifiedSocialEventBridge and translate per-person response into game buff
and relationship changes. Reference tested S4CL
`S4CLInteractionOutcomeEvent` and `is_success()` (documented online),
but do not claim actual event handlers are installed. Ensure unique event ID,
no double event/simulation
and no fabricated NPC action. Social scores must modulate real autonomous
interaction choice without overriding consent or game authority.

M3 [PENDING] Real in-game slider editor (not companion HTML), sectioned
tabs for all 113 configurable fields plus 19 emotions and 6 meters,
plus panic episode display, private support choices and sensitive-topic filter,
Apply/Cancel/Undo, restrictions on minors, screen-reader/accessibility.
Source of truth Game SimInfo actual age and secure save identity.

M4 [PENDING] Full long-term social context, trust, grievances, apologies,
perceived vs real rejection, helping, conflicting values, worldview shifts,
FCCS interactions and unique private memory; bounded CPU work.

M5 [PENDING] Mood dysregulation, neurodivergence, addiction, anxiety,
somatic arousal, sexuality/romance and other mental systems with independent
symptom, predisposition, cognition and environment dimensions. Medical
conditions aren't inherently personality types; no real-world diagnoses.

M6 [PENDING] Native TS4 save-slot binding, migrations, conflict handling,
testing with 2–8 adult characters, game patch update, logging and rollback.

M7 [PENDING] Ship stable real-world-tested TS4 mod only after complete
gameplay acceptance test; no claim of gameplay fidelity based on unit tests.

The Sims4 will supply its engine, routing, animation and objects; no Godot
render/physics engine copied. Do not redistribute copyrighted game assets.