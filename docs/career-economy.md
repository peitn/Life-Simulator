# Kariéry × ekonomika domácnosti × psychika (28. 11. 2026)

Kód: `scripts/sim/career_economy.gd` (CareerEconomy, čistá funkce), napojení v `scripts/sim/bills_hooks.gd`
(`linked`, `pressure_of`, `_daily_psych`, `private_lines`), přepínač v `main.gd` (`career_economy_enabled`),
ztlumení mostu v `scripts/sim/household_dynamics.gd` (`economy_psyche_muted`). Test: `tests/test_career_economy.tscn`.

## 1. Co bylo propojené už předtím (nic z toho se nezdvojuje)

| Vazba | Kde |
|---|---|
| Mzda za směnu → rozpočet domácnosti `LotGrid.funds` (kniha parcely, druh `wage`) | `CareerHooks._apply_shift` |
| Nájem, energie, jídlo, splátky, pokuty ← z téhož rozpočtu | `HouseholdBills.advance` / autoplatba |
| Banka jen se zaměstnáním, podpora jen bez něj | `HouseholdBills.command_block` (job z `Career`) |
| Denní finanční stres (`on_stressor("life")`) + moodlet `penize` z **dluhu po splatnosti**, odpojeného proudu, výzvy, prázdné spíže, vymáhání a vlastních půjček | `BillsHooks._daily_psych`, `HouseholdBills.personal_strain` |
| Vyhazov = jednorázová životní událost (stres 25, moodlet `vyhazov`, vzpomínka) | `CareerHooks._apply_fired` |
| Psychika → práce: deprese, stres > 45, únava a vyhoření snižují pracovní kapacitu (výkon) | `Career.capacity` |
| Šedá ekonomika a hazard čtou finanční tlak `personal_strain` jako vstup svých (vlastních) bran | `HustleHooks.ai_choice`, `GamblingHooks` |

**Chybělo:** tlak reagoval až na dluh *po splatnosti*. Ztráta práce, nemocenská (neodpracovaná směna = žádná mzda)
nebo výtky se do finančního tlaku nepromítly, dokud rozpočet nespadl na nulu a účty nezačaly být po splatnosti.
A izolovaný most fiktivní ekonomiky (`--economy-psyche`) by při zapnutých herních účtech přidal **druhý** podobný
finanční stresor.

## 2. Co je nové

1. **Výhled financí (`CareerEconomy.breakdown`)** – čistá funkce nad existujícím stavem (Career, HouseholdBills,
   `lot.funds`), bez vlastního stavu, bez RNG, nic neukládá a nevybírá žádnou akci:
   * *rezerva*: čistý týdenní schodek = náklady účtů (`weekly_cost`) − očekávaný příjem (mzda × směny oboru týdně
     za každého zaměstnaného dospělého + podpora z úřadu práce); kolik týdnů rozpočet vydrží, pod `safe_weeks` tlačí,
   * *ušlá mzda*: nemocenské dny za posledních 7 dní (jen pracovní dny oboru) vůči týdenním nákladům,
   * *výtky*: počet výtek × podíl vlastní mzdy na příjmu domácnosti (ohrožený příjem),
   * *nezaměstnanost*: dospělý bez práce a bez podpory,
   * ušlou mzdu, výtky a nezaměstnanost tlumí *pohodlí rezervy* (`funds / (safe_weeks × náklady)`): bohatá
     domácnost se jednoho dne nemoci nebojí.
2. **Jediný kanál**: `pressure = dluh + výhled · (1 − dluh)` (dluh = dosavadní `personal_strain`). Výsledek je vždy
   0..1, nikdy menší než dluh a nikdy větší než prostý součet (při nenulovém dluhu i výhledu menší). `BillsHooks._daily_psych` ho použije místo
   `personal_strain` – **stejný** stresor `life` (`STRAIN_STRESS` × tlak × citlivost povahy, tedy denně nejvýš 8 bodů
   jako dřív), **stejný** moodlet `penize` (nové popisky „Peníze: musíme šetřit“ / „Bojím se, jak s penězi vyjdeme“,
   když tlačí jen výhled). Žádný nový stresor ani moodlet.
3. **Most fiktivní ekonomiky se ztlumí**, když jsou zapnuté herní účty: `main` nastaví
   `dynamics.economy_psyche_muted = bills_enabled` (jen když most existuje). Most dál běží jako pískoviště (stav,
   save, `view`), ale jeho stres/nálada (`financni_starost`) se neaplikují. Bez účtů (laboratoř, izolované testy)
   funguje beze změny.
4. **HUD**: soukromý řádek „Výhled financí (práce a účty): klidný / trochu napjatý / napjatý / kritický“ – jen
   slovy, bez čísel; viditelnost stejná jako u ostatních řádků účtů (offline / host).

### Zvolená varianta a proč

Varianta **(b)**: herní „ekonomika“ je tenká vrstva nad stávajícím systémem (`lot.funds` + kniha parcely + Career +
HouseholdBills), ne izolovaná `Economy`. Důvody: `Economy` má vlastní agenty, vlastní zůstatky v krejcarech, vlastní
RNG a hash-řetězovou knihu, která roste v saveu lineárně (viz `economy_psyche_bridge.md` bod 6); napojit ji na
skutečné mzdy a účty by znamenalo dvě účetní knihy téže domácnosti a riziko rozjetí. Jeden zdroj pravdy o penězích
domácnosti ve hře je `LotGrid.funds`. Izolovaná ekonomika zůstává laboratorní nástroj.

### Burza: zůstává jen v laboratoři

`StockMarket` obchoduje za agenty `Economy` (jejich zůstatky, jejich portfolia, vlastní RNG cen, likvidita
a dividendy v jejich knize). Investice z `lot.funds` by vyžadovala nový tok peněz mezi dvěma knihami, nové síťové
příkazy (nákup/prodej s validací), replikaci portfolia, nový save a nový zdroj stresu z poklesů. To čistě udělat
nejde bez druhé knihy peněz domácnosti, takže burza zůstává lab-only (`tools/lab`, `--economy-psyche`).

### Zpětná vazba psychika → práce: nepřidávána

Už existuje: finanční stres zvyšuje `mental.stress` a ten (nad 45) spolu s depresí a únavou snižuje
`Career.capacity`, tedy výkon a přes výkon šéfa i riziko výtek. Nový přímý efekt by tuto vazbu zdvojil.

## 3. Tok peněz

```
           směna (CareerHooks._apply_shift)          podpora (HouseholdBills._benefits_day)
                     │ mzda                                   │ 1 400 kr/týden
                     ▼                                        ▼
            ┌───────────────────── LotGrid.funds (kniha parcely) ─────────────────────┐
            │  wage, benefit, loan, hustle, bet, buy/sell, bill…                      │
            └───────┬─────────────────────────────────────────────────────────────────┘
                    │ autoplatba: nájem → energie → připojení → vymáhání → večerka → pokuta
                    ▼
         HouseholdBills (účty, eskalace, půjčky) ──► personal_strain = DLUH (0..1)
                                                              │
  Career (zaměstnání, úroveň, rozvrh, nemocenská, výtky) ──┐  │
  HouseholdBills.weekly_cost + benefit_active ─────────────┼──┤
  LotGrid.funds (rezerva) ─────────────────────────────────┘  ▼
                                    CareerEconomy: VÝHLED (0..0,6)
                                    pressure = dluh ⊕ výhled (0..1)
                                                              │ jednou denně
                                                              ▼
                     BillsHooks._daily_psych: on_stressor("life", pressure × 8 × povaha) + moodlet „penize“
                                                              │
                                                              ▼
                          mental.stress ──► Career.capacity (výkon, šéf, výtky) – existující vazba

  Hustle / hazard: čtou dál jen personal_strain (DLUH) – výhled do jejich bran nevstupuje.
  EconomyBridge (fiktivní ekonomika): při zapnutých účtech ztlumený (žádný druhý stresor).
```

## 4. Parametry (`CareerEconomy.BALANCE`, vše `game_balance`)

| Klíč | Výchozí | Význam |
|---|---|---|
| `safe_weeks` | 4,0 | rezerva v týdnech nákladů, od které výhled netlačí |
| `runway_weight` | 0,45 | váha „rezerva dojde“ při čistém schodku |
| `lost_wage_weight` | 0,2 | ušlá mzda (7 dní) / týdenní náklady × pohodlí⁻¹ |
| `warning_weight` | 0,06 | za výtku × podíl vlastní mzdy na příjmu × pohodlí⁻¹ |
| `unemployed_weight` | 0,1 | bez práce a bez podpory × pohodlí⁻¹ |
| `outlook_cap` | 0,6 | strop výhledu (dluh zůstává hlavním zdrojem) |
| `lost_window_days` | 7 | okno ušlé mzdy |

Příklad (3 dospělí, náklady 5 335 kr/týden): všichni pracují → výhled 0. Jediný živitel (kancelář, 5 000 kr/týden)
je vyhozen při rezervě 8 000 kr → výhled ≈ 0,34 → asi 2,7 bodu stresu denně. Při rezervě 2 500 kr ≈ 0,48.

## 5. Zapnutí a kompatibilita

* `main.career_economy_enabled` = kariéry ∧ účty ∧ `cfg["career_economy"]` (výchozí: dedikovaný server a hra
  v okně – stejně jako kariéry). Izolované headless testy ho mají **vypnuté**, i když si zapnou `careers`/`bills`
  (kalibrované testy a hashe beze změny); zapíná se `cfg["career_economy"] = true`.
* Vypnuto → `BillsHooks.pressure_of` vrací přesně `personal_strain` (test).
* Save: žádná nová sekce ani klíč (výhled se počítá z uloženého stavu Career/Bills/lot), staré savy se načtou
  beze změny; po načtení je tlak bit-shodný (test).
* Síť: žádný nový příkaz ani RPC; počítá jen autorita (offline / server). Klient vidí dál jen veřejný rozpočet
  parcely; řádek výhledu je soukromý a bez čísel.

## 6. Zákonnost a bezpečnost

* Finanční tíseň nic nevybírá ani nespouští: `career_economy.gd` nemá RNG, akce ani stresory (test kontroluje kód).
* Šedá ekonomika (`hustle`) a hazard: brány a vstupy beze změny – dál čtou `personal_strain`, který se nemění
  (test). Žádná nová kriminální motivace.
* Nepřímý kanál (poctivě): vyšší stres vstupuje do existujících modelů (utěchy, závislostní akce za vlastními
  branami, hádky). Ve hře s kariérami a účty tak výhled mírně zvyšuje stres oproti dřívějšku; velikost tohoto
  nepřímého vlivu na chování nebyla měřena.

## 7. Omezení

* Očekávaný příjem počítá s plným rozvrhem oboru; nepočítá přesčasy, absence (bez denního záznamu – jen nemocenská
  má záznam dnů), výdělky z šedé ekonomiky ani výhry/prohry (záměrně: nelegální příjem nemá snižovat tlak).
* Náklady jsou `weekly_cost` (nájem + základ energie + jídlo); skutečná spotřeba energie a splátky půjček se
  do rezervy nepočítají (splátky jsou už v `personal_strain`).
* Domácnost = dospělí na parcele (stejně jako v účtech).
* Řádek výhledu vidí jen offline hráč / host (jako ostatní soukromé řádky).
* Parametry nejsou kalibrovány na reálná data.
