# Living costs, bills and debt

Status: implemented 25 November 2026 (`scripts/sim/household_bills.gd`, `scripts/sim/bills_hooks.gd`, `tests/test_bills.tscn`).

Careers (K1) pay wages into the household budget (`LotGrid.funds`). This system is the other side of the ledger: living costs, unpaid bills with lasting consequences, loans and a limited safety net. All amounts are integer crowns (kr) and every constant is game balance, not real-world data.

## Architecture

- **`HouseholdBills`** (`household_bills.gd`) is pure data, stored in `HouseholdDynamics.bills` and saved as `dynamics.bills` (version 1). It knows nothing about nodes; money moves through a *wallet* object (`funds` + `adjust_funds()`), which is `LotGrid` in the game and a fake wallet in unit tests. `advance(now, wallet, adults, employed)` processes each new game day and returns events.
- **`BillsHooks`** (`bills_hooks.gd`) applies the events to characters (stress, moodlets, memories, relationships, seized items) and handles player/AI money actions.
- Runs only on the authority (offline or server). `main.bills_enabled` defaults to the same value as `careers_enabled` (on in the real game and on a dedicated server, opt-in for isolated headless tests via `cfg["bills"]`). `main.bills_ai` can switch off AI money decisions (tests).

## Costs

| Item | When | Amount |
|---|---|---|
| Rent | every Monday, due in 5 days | 3 200 kr / week |
| Energy | every Monday, due in 5 days | 350 kr + 30 kr per weighted hour of appliance use (TV 1×, stove 1.5×, treadmill 1×, shower 1.2×), max 6 000 kr |
| Food | daily | 85 kr per adult |

Appliance use is measured from what characters actually do (`note_usage` every 10 game minutes). The first partial week after the anchor day is not billed retroactively.

**Autopay** pays due bills from the shared budget in priority order: rent → energy → reconnection fee → debt collection → corner-shop tab. Partial payments are allowed. The `pay_bills` action pays everything open, including bills not yet due.

## Escalation

- **Corner-shop tab:** when food cannot be paid, it goes on a tab (due in 7 days). Above 1 500 kr the shop stops giving credit: the pantry is empty and the stove cannot be used ("nothing to cook with"). Snacks from the fridge (leftovers) still work.
- **Reminder:** 7 days overdue adds a one-time 10 % late fee computed from the amount still owed.
- **Power cut:** energy 10 days overdue cuts the power. TV, stove and treadmill are blocked (AI does not pick them, player commands are refused with a reason, running uses are cancelled); the shower works but is cold. A 500 kr reconnection fee is added; power returns once energy and the fee are paid.
- **Eviction notice:** rent 14 days overdue. Strong stress and a memory for all adults.
- **Early warning:** while energy or rent is overdue, the private HUD shows how many days remain before the power cut or the eviction notice.
- **Bailiff:** rent 28 days overdue (or debt collection 7 days overdue) → every 7 days the most valuable purchased item that is not in use is seized and sold; proceeds go to that debt. Default furniture is never seized.

## Loans

- **Bank:** only with a job (career), 5 000 kr, repay 5 600 kr in 8 weekly instalments by direct debit. A missed instalment adds 150 kr; three in a row turn the remaining debt into a household *debt collection* bill and the bank refuses new loans for 90 days.
- **Loan shark:** any adult, 2 000 kr, **secret** (private HUD line only for the borrower; the budget ledger records a neutral `cash_in` without a name). Weekly demand: 25 % of the debt (min 300 kr); 20 % weekly interest capped at 4× the principal. If the demand is not met the pressure escalates: threatening phone call → visit at home (takes what cash it finds; everyone at home learns about the hidden debt) → takes belongings. Paying the weekly demand lowers the stage. No physical violence is modelled or described – intimidation and loss of property only.
- **Confession** (`confess_debt`): telling the partner (or the adults at home) hurts the relationship less than being found out.

## Safety net

- **Unemployment benefit** (`apply_benefits`, only without a job): 1 400 kr per week for 6 weeks, then a 28-day gap before a new claim. Ends when the character gets a job. Applying carries a small stigma moodlet (queues, forms, looks); each payment gives a small relief moodlet.

## Psychology and relationships

- Daily financial stress (`mental.on_stressor("life")`) and a "money" moodlet scaled by personal strain: household strain (overdue debt vs. weekly costs, power cut, eviction notice, empty pantry, debt collection) plus the character's own loans.
- **Career link (28 Nov 2026, `main.career_economy_enabled`, on in the real game and on a server, off in isolated tests):** the same single channel uses `pressure = debt ⊕ outlook`, where the outlook (`scripts/sim/career_economy.gd`) adds how long the budget lasts on current career income + benefit, unpaid sick days, warnings and unemployment. Still one stressor and one `penize` moodlet; `personal_strain` itself (input of hustle/gambling) is unchanged. See [career-economy.md](career-economy.md).
- **Arguments about money:** under household strain ≥ 0.25, adults near each other can get a "money" friction (same pipeline as noise/bathroom/dishes: complaint, grudge, stress; one per pair per day).
- Discovery of a hidden debt: relationship −6 (partner −12), grudge, memory, and a cold-war note for the partner. Confession: −2 / −4.

## AI

At most one money decision per character per day (`ai_choice`): confess a secret debt (honest characters, rarely), apply for benefits when unemployed and under pressure (depression's initiation barrier makes paperwork harder), take a bank loan in a crisis, rarely go to a loan shark (more likely for impulsive or dishonest characters), repay loans when there is a reserve of two weeks of costs. Money pressure never forces any harmful action.

## Multiplayer and security

- Money actions carry `money: true`; the server validates them in `NetSession.handle_command` via `main.bills_command_block` using its own state (job from `Career`, age from the character record, funds from the lot). `BillsHooks.finished` re-validates when the action completes.
- Only the budget (`funds`) is in the public lot snapshot. Bills/loans are not replicated; HUD lines are part of the owner's private relationship lines (currently offline/host only, like careers).
- Save section is validated strictly (exact keys, types, ranges, one open bill per kind, one loan per person and kind, size limits); invalid or future versions are discarded as a whole. Expired records are pruned.

## Balance check

A single adult on the lowest wage (850 kr per shift, five shifts a week) stays out of overdue debt for four weeks without a loan; with no income at all the starting budget of 15 000 kr lasts until about day 35. These are tested, not tuned to real-world prices.

## Tests

`tests/test_bills.tscn` (144 checks): costs and autopay, payment order, tab and empty pantry, reminder fee, power cut, eviction notice, bailiff, bank loan lifecycle and default, loan shark escalation/secrecy/interest cap, benefits, rewind and catch-up cap, strain, AI decisions, strict snapshot with 22 invalid variants and a 300-mutation fuzz, and a real-world scene (server refusals, player actions, power cut blocking appliances, loan shark visit revealing the debt, bailiff seizing an item, money friction, confession and repayment, save/load, performance).

See also [gambling.md](gambling.md): online bets are paid from the same budget and hidden gambling losses raise the chance of being found out when bills are overdue.

See also [grey-economy.md](grey-economy.md): fines that the budget cannot cover become a `fine` bill (bailiff 28 days after the due date), and a cash-in-hand job while on benefit can get the benefit revoked (`revoke_benefits`).
