# Gambling with real money

Status: implemented 26 November 2026 (`scripts/sim/gambling.gd`, `scripts/sim/gambling_hooks.gd`, `tests/test_gambling.tscn`).

Before this step the "Bets online" action (`gamble`) was only a behavioural addiction in `Substances` (craving, tolerance, dependence) and money was abstract (`money_worry`). Since the household has a real budget (`LotGrid.funds`, see [household-bills.md](household-bills.md)), bets now cost real money and have lasting social consequences.

## Design rules

- Adults only, and only when the "addiction" content topic is enabled (server-side check; the AI does nothing when it is off).
- No tips, odds or "systems" anywhere in the UI. The HUD shows balances and consequences only.
- The game never rewards gambling: every bet has a negative expected value (about −10 %).
- A way out is always open: confessing, self-exclusion, cutting down and seeking help.

## Architecture

- **`GamblingLedger`** (`gambling.gd`) is pure data in `HouseholdDynamics.gambling`, saved as `dynamics.gambling` (version 1, strict `validate_snapshot`). Randomness comes in from outside (the character's RNG); money moves through the same wallet interface as `HouseholdBills`.
- **`GamblingHooks`** (`gambling_hooks.gd`) applies effects to characters and handles the player/AI actions.
- Active only on the authority and only together with bills (`main.gambling_active()`); without a budget, `gamble` falls back to the old behavioural-only path.

## Mechanics

| Part | Behaviour (game balance values) |
| --- | --- |
| Stake | 200 kr base + 800 kr × dependence + 50 % of the loss being chased × dependence; capped at 25–75 % of the household budget (by dependence) and 5 000 kr; minimum 100 kr |
| Outcome | 40 % win (2×), 1.2 % big win (8×), otherwise loss; 30 % of losses are "near misses" |
| Daily limit | 8 bets per person per day (operator limit; also protects the server from command spam) |
| Ledger privacy | Stakes and payouts are recorded in the household ledger as neutral `cash_out` / `cash_in` with no name |
| Chasing | Net losses accumulate as `chase` ("I have to win it back"); with dependence it raises the next stake and adds craving after a loss; it fades by 15 % for each day without a bet |
| Hidden losses | Net losses the household does not know about (`hidden`); reduced by wins, never below zero |
| Big win | Counts double towards dependence (`Substances.on_use` with 2× weight) and leaves a lasting memory |

### Discovery, confession, self-exclusion

- Once per day in the evening (from 18:00, when people are home and awake) each adult with hidden losses of at least 1 000 kr has a chance of being found out: 6 % + up to 30 % by size relative to weekly household costs + 20 % when bills are overdue (max 75 %). It only happens when another adult is at home and awake.
- Being found out: everyone at home loses relationship and gains a grievance (partner more; partner also logs an argument in the cold-war tracker). The gambler feels shame and stress.
- `confess_gambling` (player action, AI for honest characters): the partner (or other adults at home) learns the amount; it hurts less than being found out. It needs someone awake to listen.
- `self_exclude` (register of excluded persons): no bets for 60 days, chasing is written off, a sense of control (`mastery`) and hope. The first bet within 30 days after the exclusion ends counts as a relapse (shame and the "failure" inner voice; no punishment).
- AI: at most one exit decision per day. Honest characters sometimes confess large hidden losses; self-exclusion only after the problem is known, more likely with stronger dependence, less likely with impulsivity or depression (which blocks paperwork).

## Integration points

- `SimAgent._begin_acting`: a blocked bet (excluded, daily limit, empty budget) is abandoned with a line.
- `SimAgent._finish`: `gamble` is resolved by `GamblingHooks.finished` instead of the generic `Substances.on_use`, so a blocked bet never feeds the addiction model.
- `SimAgent.psyche_gate("substance:gambling")` returns 0 when a bet is impossible, so neither the planner nor the HUD offers it.
- `NetSession.handle_command` validates `gamble`, `confess_gambling` and `self_exclude` on the server through `main.gambling_command_block`.
- HUD lines (weekly/total balance, hidden amount, chasing, exclusion countdown, post-exclusion warning) are part of the owner's private relationship lines.

## Tests

`tests/test_gambling.tscn` (128 checks): action catalogue, house edge over 20 000 bets, stake rules, bookkeeping and daily limit, discovery/confession/self-exclusion/relapse, AI exit choices, HUD wording (no odds), strict snapshot with 17 malformed variants and 300 random mutations, and a scene with a real world: server rejections, a bet paid from the budget with an anonymous ledger entry, addiction counted exactly once, an empty budget closing the gate, evening discovery at home, confession, the register blocking even a direct command, content off, owner-only HUD, save/load and performance.

## Not yet

- A physical gambling hall / slot machine in the city (bets are online for now).
- Gambling debts to third parties beyond the existing loan shark.
- Therapy specific to gambling (generic "seek help" applies).

## Gossip (28 November 2026)

A discovered gambling secret makes the people who found out witnesses of a true `gambling` rumour. It exists only while the addiction topic is enabled, says no detail when spoken aloud and never earns the teller a mood bonus. A confession creates no rumour. If the rumour reaches an adult at home while losses are still hidden, the losses can come out at once. See [relationships.md](relationships.md#money-secret-gossip-28-november-2026).
