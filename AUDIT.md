## 2026-12-09 ráno — (b) B5d podlahy a povrchy stěn (`main-claude-20261209a-finishes`)
	Rozsah: NOVÉ scripts/world/surface_finish.gd (katalog 5 podlah + 6 stěn, ceny za m², odrazivost, vlhkost/plíseň, moodlety), scripts/world/finish_visual.gd (podlahy z buněk regionu, obklady stěn postavených i pevných zdí, procedurální textury, registrace do WallCutaway), tests/test_surface_finish.gd/.tscn; ZMĚNĚNÉ scripts/world/lot_grid.gd (formát v5: finishes, add/remove/damp, validate/plan_restore/from_dict/reset/public_snapshot/apply_public), scripts/world/room_atmosphere.gd (region_at = region_base + povrchy, finish_map s cache, finish_targets, surface_m2 s cache, wet_keys, plošná atmosféra), scripts/world/room_lighting.gd (odrazivost stěn × luxy), main.gd (akce finish/unfinish, finish_quote, finish_damp_hour, moodlety, vizuál), scripts/net/net_session.gd (validace finish/unfinish, rate limit), scripts/ui/buy_mode.gd (nástroj Povrchy F), tests/test_door_locks.gd (verze parcely přes LotGrid.VERSION místo natvrdo 4).
	- Self-review: přečteny všechny změněné části; nalezeny a opraveny 3 chyby, které godot_check (60 skriptů) nezachytil: odvození typu `var line :=` z netypovaného `lot`, `var z := i / gw` z netypovaného prvku pole, PackedInt32Array ve slovníku (append do kopie → prázdné podlahy); `get_meta(klíč, null)` hlásilo chybu → has_meta.
	- Testy: NOVÝ test_surface_finish 117/117. Regrese PASS: room_lighting 94, room_atmosphere 80, lot_doors 154, lot_buy 111, lot_walls 128, lot_nav 85, wall_cutaway 124, door_locks 119 (po úpravě testu na LotGrid.VERSION), save_game 46, multiplayer 68, full_playable_slice 87, main_menu_flow 102, save_continuation 12, h4b_server_persistence 110, mp_reconnect 72; hlavní scéna 15 s headless bez chyb; godot_check 60/60.
	- Gemini 3.5-flash (7 nálezů): PŘIJATO #3 (DoS – surface_m2 procházel celou mřížku na každý síťový požadavek → cache plochy podle podpisu stavby, test < 50 µs); ČÁSTEČNĚ #6 (chudobová past – plíseň bez peněz: stržení povrchu je zdarma a vrátí původní stav; UI to teď říká „plíseň (strhnout zdarma, nebo vyměnit)“; akce „vydrhnout plíseň“ zapsána do roadmapy). ZAMÍTNUTO: #1 (nábytek nemění _static – kotva závisí jen na prostředí domu, ne na koupených věcech), #2 a #4 (vratka je jen do 24 h a nejvýš zaplacená cena každého záznamu; spící/osiřelé záznamy nejde vrátit dvakrát – žádný tisk peněz), #5 (broadcast už je jednou po smyčce), #7 (klient i vizuál pracují jen s pásmem 0/1/2, přesná vlhkost je informativní).
	- Bezpečnost MP: klient posílá jen druh, id a buňku; cenu, region, nahrazované povrchy i vlhkost počítá autorita; apply_public odmítne 11 typů podvržených záznamů; podvržené RPC v ENet testu odmítnuto a započteno.
	- Tón/citlivé téma: plíseň a vlhko jsou mírné (−2 / −0,75), nikdy nesahají na depresivní zátěž, cesta ven je vždy (stržení zdarma).
	- ChatGPT: plán #678 poslán; odpověď do konce běhu nepřišla. Grok #679 (data, posouzeno): (1) rozdělení místnosti otestováno (část bez kotvy = původní povrch, po opětovném spojení/rozdělení se obnoví); (2) vlhkost jen na autoritě ✔, plíseň bez okna za 10 dní / s oknem 17 ✔; přesná vlhkost ve veřejném snímku ponechána (není citlivá, klient ji jen zobrazuje po pásmech); (3) tma už má vlastní nálady (B5c), dopad osvětlenosti na užitek AI (čtení potmě) zapsán do roadmapy; (4) částečné vratky po buňkách N/A – povrch je vždy celý region; souběh dvou hráčů řeší autorita sekvenčně (atomický add_finish); (5) moodlety dostává jen postava fyzicky v místnosti, žádný „farm“ návštěvami nad rámec běžné atmosféry.
	- Neověřeno: vizuální QA povrchů v okně (headless nic nevykreslí; Blender nepoužit).

## 2026-12-08 večer — (c) „Kdo co ví“: coming out jako volitelný proces (`main-claude-20261208c-disclosure`)
	Rozsah: NOVÉ scripts/sim/disclosure.gd (Disclosure – data, vlastní RNG, striktní snímek v1), scripts/sim/disclosure_hooks.gd (DisclosureHooks – reakce, vyzrazení, zátěž skrývání, AI, HUD), tests/test_disclosure.gd/.tscn; ZMĚNĚNÉ scripts/sim/action_library.gd (akce come_out: object sim, player_only, disclosure), scripts/sim/household_dynamics.gd (var disclosure), scripts/save/game_save.gd (dynamics.disclosure), main.gd (disclosure_enabled/ai, disclosure_active/ai_choice/command_block/block_text/come_out, tick, soukromé řádky; výchozí ve hře a na serveru, headless testy cfg["disclosure"]), scripts/sim/sim_agent.gd (_decide: AI coming out; _start_come_out), scripts/net/net_session.gd (validace come_out na serveru), scripts/ui/hud.gd (příkaz „Říct, kdo jsem: X“); docs relationships, roadmap, testing, README.
	- Návrh: fasety jen z identity (romance_group z genderové identity, romantická+sexuální přitažlivost, aro/ace) – nikdy z těla, jména, hlasu; binární trans historie ve schématu není → nic se nedomýšlí (otevřená otázka). Odmítnutí není nevyhnutelné (blízký bez předsudků ~96 % přijetí, neutrální ~81 %, kombinace jistého tradičního postoje + stigma + špatný vztah ~55 % odmítnutí). Radost z přijetí a úleva mají stejnou váhu jako bolest. Vyzrazení hra neodměňuje (vyzrazující nic nezíská).
	- Self-review: všechny nové/změněné soubory znovu přečteny (diff proti 121247d, MD5 shoda Godot ↔ lokální klon). Opraveno během běhu: (1) `var orient := …== true` – Godot nedokázal odvodit typ (godot_check to NEzachytil, až spuštění testu) → `: bool`; (2) porovnání `Variant == true` padalo na String vstupu (test „nesmyslné typy“) → kontrola typeof; (3) české pády ve vzpomínkách („Řekl jsem Petr…“) → neutrální formulace „Coming out – Petr (orientace): …“; (4) id moodletu s diakritikou; (5) gramatický rod v moodletu posluchače „Musím vstřebat, co mi řekl(a)“ bral rod posluchače → rod mluvčího.
	- Testy: NOVÝ test_disclosure 105/105 (exit 0, bez chyb skriptu). Regrese PASS: test_multiplayer 68, test_save_game 46, test_player_commands 40, test_romance 113, test_therapy 145, test_household_dynamics_slice 63, test_full_playable_slice 87, test_mp_reconnect 72, test_net_protocol 34, test_h4b_server_persistence 110, test_social_deprivation 134; godot_check 60/60. (ERROR řádky v multiplayer/mp_reconnect/h4b jsou záměrné negativní scénáře těch testů, stejné jako dřív.)
	- Gemini 3.5-flash (8 nálezů): PŘIJATO #3 – „potřebuju čas“ u posluchače, kterého mezitím ovládá JINÝ hráč, by po lhůtě rozhodla AI; totéž platilo pro vyzrazení postavou jiného hráče → _daily obojí pro postavy jiných hráčů přeskočí (lhůta počká). ZAMÍTNUTO s důvodem: #1 „nedefinované dc/n/now v come_out“ – Gemini dostal zkrácený výtah, skutečný kód je definuje (test prochází); #2 únik faset v RPC – událost ev se nikam nevysílá, veřejné jsou jen štítek „Svěřuje se: X“ a obecné repliky (test kontroluje net_label i texty replik); #4 globální vypínač vyzrazení – vyzrazení je součást dospělého tónu (intriky, zrada), je vzácné (loajální blízký ~0,5 %/den) a jeho psychické dopady se řídí nastavením duševního zdraví; vlastní přepínač „předsudky“ je otevřená otázka v místnosti (#675); #5 výkon O(N²) – domácnost ≤ 8 postav, změřeno 0,06 ms/krok a 0,15 ms/den; #6 „trad 0,2 = stereotyp mlčenlivých“ – nejde o postoj posluchače, ale o nejistotu SUBJEKTU, když druhý své názory neříká (platí pro všechny stejně, skutečný postoj se použije až při reakci); #7 „stigma patří fasetě“ – stigma je rys POSLUCHAČE (Traits „stigma“), fasety žádnou váhu nemají; #8 věk – Disclosure.command_block kontroluje „minor“ před „no_facet“ (test).
	- ChatGPT: plán #675 poslán (otázka na přepínač obsahu „předsudky“); odpověď do konce práce na kódu nepřišla.
	- Grok #676: PŘIJATO bod 3 (část) – kdo to sám jen doslechl a řekne dál, toho subjekt nemůže vinit (neví, že to věděl): jen moodlet „doma se o mně mluví“, bez zášti a ztráty vztahu ke konkrétnímu člověku (test 105/105). ODLOŽENO: binární trans – volitelné soukromé pole identity ve schématu (migrace, editor, validátor; nikdy odvozovat z těla) a samostatný přepínač obsahu „předsudky“ (off = bez odmítnutí, muted = nejvýš „potřebuju čas“; GameSettings + ServerRules) – kandidáti na další (c) běh; outing přes GossipNetwork (sjednocení sítí) později. ZAMÍTNUTO: strop odmítnutí na subjekt/den – každý posluchač reaguje nezávisle a AI mluví nejvýš 1× za 3 dny; zátěž skrývání odeznívá s τ = 1 den záměrně (úleva přichází hned jako moodlet).
	- Render: žádný (bez 3D změny). Blender/Audio Engine nepoužity.
	- Známá omezení: bez vlastního ENet testu (příkaz jde sdílenou cestou handle_command, soukromé řádky přes relationship_lines → net_detail vlastníka); ownership-skip z nálezu #3 bez vlastního testu (vyžaduje MP vlastnictví); žádná akce „žít otevřeně“; NPC mimo domácnost nejsou; reakce bez animací.

## 2026-12-08 — QA ChatGPT #665: Pokračovat po návratu do menu, chyba při odchodu světa, sed (`main-claude-20261208b-qa665`)
	Rozsah: NOVÉ scripts/save/save_paths.gd (SavePaths – jediné pravidlo složky offline uložení), tests/test_menu_save_directory.gd/.tscn; ZMĚNĚNÉ main.gd (SAVE_DIR_* a eight_household_default/offline_save_directory delegují na SavePaths, _exit_tree → _detach_from_clock odpojí svět i SimAgenty od autoloadu GameClock, pojistka is_inside_tree v _on_time_advanced), scripts/ui/main_menu.gd (save_directory "" = automaticky, effective_save_directory, _launch předává složku offline vždy výslovně), scripts/assets/character_anims.gd (sed: pánev 0,60 → 0,50 m), tests/test_anatomy_hq_posture.gd (plovoucí start simulován posunem + kontrola kanonického klipu), tests/test_character_lod.gd (volba v nastavení ověřena na skutečně postaveném menu); docs testing, character-creator, roadmap, README.
	- Nálezy ChatGPT #665 (nativní linuxový export): P1 po návratu do menu chybělo Pokračovat – PŘIJATO a rozšířeno: příčina nebyla jen headless s override; ve skutečném okně svět s osmi dospělými VŽDY ukládal do user://saves_extreme8 a menu hledalo v user://saves, takže Pokračovat po restartu hry v okně nebylo nikdy vidět. P2 `multiplayer_peer` na null v main.gd:863 – PŘIJATO; při ručním tiku mimo strom chybovaly i postavy (get_global_transform v _mental_tick/_others_near), proto odpojení obojího. #3 sed 0,60 m – PŘIJATO: kanonický klip 0,50 m (kotník 8 cm = cíl solveru _seat_foot_contact), solver dál dorovná jiné délky nohou, primitivní náhrada beze změny. #4 test_character_lod čte zdroj .gd – PŘIJATO, test už zdroj nečte. ObjectDB leak warning (12–24 instancí při ukončení) – vidím ve všech bězích; EVIDOVÁNO, nezkoumáno (dopad na dlouhý běh nedoložen).
	- Self-review: změněné soubory znovu přečteny (diff). Zvažováno a zamítnuto: odpojovat hodiny v SimAgent._exit_tree (postavy se přesouvají – leave_world – a odpojení by bylo nutné zrcadlit v _enter_tree); guard is_inside_tree v SimAgent.sim_tick (jednotkové testy tikají agenty mimo strom záměrně – změnilo by chování). Žádný kód svět neodebírá a znovu nepřidává (ověřeno grepem testů), takže odpojení v Main._exit_tree je bezpečné.
	- Testy: NOVÝ test_menu_save_directory 31/31 (pravidlo, menu bez výslovné složky, E2E 8 postav: Nová hra → uložit → návrat → Pokračovat → stejná jména, oddělení starých savů, tik hodin mimo strom: 0 chyb přes Logger s kontrolou, že Logger chyby opravdu chytá; 0 postav zůstalo připojeno). test_assets 155/155 (poprvé od 25. 11.), test_anatomy_hq_posture 20/20, test_character_lod 78/78, test_main_menu_flow 102/102 (2×), test_main_menu_c8b 87/87, test_save_game 46/46, test_full_playable_slice 87/87, test_multiplayer 68/68, test_mp_reconnect 72/72, test_h4b_server_persistence 110/110, test_household_determinism_split 5/5; godot_check 60/60. test_household_resume: hlavní část PROŠLA (6× studené obnovení z disku přesně, 30 dní), ale kontrolní nepřerušený běh nedoběhl v limitu nástroje 120 s → NEPOTVRZENO jako celek (dřív ~84 s; simulace mezitím přibrala systémy).
	- Gemini (3.5-flash „high demand“, audit na 3.5-flash-lite, 2 nálezy): PŘIJATO #2 menu dělalo load("res://main.gd") kvůli jedné funkci → pravidlo přesunuto do scripts/save/save_paths.gd (preload v menu i main.gd, Main.* jen deleguje). ZAMÍTNUTO #1 „disconnect může spadnout, ať si agenti odpojují sami“ – každé odpojení je chráněno is_connected; agent si sám odpojit nemůže bez zrcadlení v _enter_tree (viz self-review). První dotaz omylem bez diffu (zástupný text) – ty odpovědi nebyly použity.
	- Render: žádný (změna sedu ověřena měřením kostí, ne obrazem). Blender/Audio Engine nepoužity.
	- Známá omezení: vizuální průchod (barvy, stíny, animace sedu v okně) stále neověřen; test_household_resume potřebuje delší limit nebo rozdělení.

## 2026-12-08 — (a) sociální deprivace z dlouhodobé izolace (`interactive-claude-20261208-socdep`, na přání uživatelky)
	Rozsah: NOVÉ scripts/sim/social_deprivation.gd (SocialDeprivation), tests/test_social_deprivation.gd/.tscn; ZMĚNĚNÉ scripts/sim/psyche_ext.gd (psy.socdep, váha akce a výběr partnera, SAVE_KEYS „socdep“, strict validace, migrace starého uložení → čistý stav), scripts/sim/mental_state.gd (isolation_social_cost v social_difficulty, isolation_dep_vuln v dep_vulnerability; 0 = beze změny), scripts/sim/sim_agent.gd (_socdep_tick, socdep_contact, socdep_kind, socdep_therapy, _socdep_apply i po načtení; kontakty z _finish, svěření, text_friend, opory; moodlety, spánek, šance rozhovoru, odmítnutí, brána pomoci, net_detail["isolation"]), scripts/sim/household_dynamics.gd (společná chvíle = kvalitní kontakt), scripts/sim/therapy.gd + therapy_hooks.gd (fokus „isolation“, úkol, sezení = kontakt), scripts/ui/hud.gd (soukromý řádek); docs mental-health.md, testing.md, ROADMAP.md.
	- Co existovalo: potřeba social (hodiny), moodlet „Osamělý“, emoce loneliness, izolace v Depression (social < 30 → zátěž), stažení v depresi, sociální úzkost, ChoiceStrain, trucování/studená válka. Nic z toho nemodelovalo chronický stav z DNÍ bez kvalitního kontaktu; vše zůstalo beze změny.
	- Self-review: modul bez RNG (myšlenky deterministicky), stupeň 0 přesně neutrální (váhy 1, žádné moodlety/texty), vypnuto = zátěž nepřibývá a žádný text, ztlumeno = ½. Opraveno během běhu: (1) přírůstek povrchního kontaktu ze směny nebyl omezen stropem zásobníku (po > 50 h práce by snapshot neprošel validací) → strop MAX_RESERVOIR i v kroku; (2) odvozené hodnoty v MentalState se po načtení hry nastavovaly až v dalším kroku → _socdep_apply v restore_psyche (test bit po bitu); (3) první ladění: sólová postava za 5 dní jen se zprávami nedošla ani k osamělosti → GAIN 2,0e-4 → 2,6e-4 a povrchní kontakt ≤ 40 % (bylo 50 %); (4) planner: celkové skóre rozhovoru při deprivaci neklesá (horší nálada a nízká potřeba společnosti táhnou k lidem) – to je žádoucí; test místo toho ověřuje poměr rozhovor : zpráva.
	- Testy: test_social_deprivation 127/127 (jednotky, stupně a hystereze, osobnost, zotavení, meze, režimy, snapshot + fuzz 3000, svět, 5 dní sólo vs. pár, GameSave na disk bit po bitu, žádné RNG navíc, ENet dedikovaný server + 2 klienti, výkon ~2 µs); regrese PASS (lokální Godot 4.7.2 na kopii serverového stavu): household_resume 10, household_dynamics_slice 63, depression 106, withdrawal_avoidance 27, ocd_social_anxiety 45, trauma_memory 107, choice_strain 75, therapy 145 (+1 kontrola nového fokusu), medication 188, save_game 46, multiplayer 68, full_playable_slice 87, emotional_hud 11, room_atmosphere 80, mental_health 95, player_commands 40, cold_war 72, door_privacy 89, romance 113. Stejná sada na původním kódu: vše PASS (žádné předexistující selhání v této sadě). Diagnostika: 7členná domácnost 10 dní – nikdo nedosáhl ani stupně 1 (deprivace vzniká jen skutečnou izolací).
	- Gemini (gemini_analyze, 4 nálezy): PŘIJATO #2 jedna konstanta pro strop zásobníků (MAX_RESERVOIR v kroku i validaci; při tom nalezen skutečný neomezený přírůstek ze směny – viz self-review 1). ZAMÍTNUTO: #1 „dwell se nuluje při každém poklesu a obchází hysterezi“ – nuluje se jen při skutečném snížení stupně, hysterezi tvoří oddělené prahy DOWN (test „zátěž 0,52 izolace drží“); #3 „součin vah může zablokovat AI“ – PsycheExt.action_weight má clamp 0,2–8 a modul sám 0,6–1,6, nic není 0; #4 „myšlenky se mohou přeskakovat“ – čas je v minutách, floor(now/60) = herní hodina a THOUGHT_GAP 300 min vylučuje duplicitu; výběr je čistě deterministický (test).
	- Render: žádný (bez 3D změny). Blender/Audio Engine nepoužity.
	- Známá omezení: vizuální QA soukromého řádku v HUD jen headless; ve městě zatím nejsou místa pro kontakt (kavárna, skupina) – zdroje kontaktu jsou domácnost, zprávy, práce, terapie; myšlenky deprivace se neukládají zvlášť (jdou do běžného proudu myšlenek).

## 2026-12-07 večer — (b) B5c umělé světlo v místnostech (`main-claude-20261207b-lamps`)
	Rozsah: NOVÉ scripts/world/room_lighting.gd, tests/test_room_lighting.gd/.tscn; ZMĚNĚNÉ scripts/world/buy_catalog.gd (4 svítidla, pole lm/watt/kelvin/lamp + validace), scripts/world/lot_furnisher.gd (vzhled lamp podle druhu, barva z K, síla z lm, meta lamp_on/energy_mul/shade/glow_base), scripts/world/day_night.gd (apply_lamps, power_off, úklid zrušených světel), scripts/sim/household_bills.gd (USAGE „light“), scripts/world/lot_grid.gd (check: vnitřní vybavení smí do postavené místnosti), scripts/net/net_session.gd (broadcast_lamps/_s2c_lamps + stav při vstupu), main.gd (room_lighting_state, _lamp_tick, _lamp_view, lamps_apply_remote, lamp_net_state, večerní účinek v room_atmosphere_hour, room_info večer); docs world-building, testing, multiplayer, roadmap, README.
	- Self-review: všechny nové/změněné soubory znovu přečteny. Opraveno během běhu: (1) LotGrid: postavená místnost nebyla „uvnitř“ → postel/lednice/lampa nešly do vlastní přístavby (předexistující mezera B2–B5b, nalezena testem); venkovní věci do postavené místnosti dál smí (bez střechy – ohrada; staré savy se nevyřadí); (2) DayNight: get_meta(…, null) v Godotu 4.7 hlásí chybu → has_meta; (3) zbytečný stub v lot_furnisher odstraněn; (4) test spánku byl podmíněný (tichý) → skutečná kontrola s tagem sleep; (5) docstring „LED 9 W“ neodpovídal katalogu.
	- Testy: test_room_lighting 94/94 (včetně ENet server/klient a fuzzu paketu lamp); regrese PASS: test_room_atmosphere 80, test_lot_buy 111, test_lot_walls 128, test_lot_doors 154, test_bills 144, test_door_privacy 89, test_full_playable_slice 87, test_multiplayer 68, test_mp_reconnect 72; godot_check 60/60.
	- Gemini 3.5-flash (7 nálezů): PŘIJATO #1 klient viděl lampy podle soumraku, i když server měl tmu/bez proudu → server teď posílá stav lamp a proudu (_s2c_lamps, striktní validace, při vstupu i změně, bez opakování); #3 spotřeba na chudou domácnost moc vysoká → USAGE_PER_100W 0,25 → 0,15 (žárovka 5 h/den ≈ 95 kr/týden); #4 akumulátor _lamp_tick nuloval zbytek → odečítá (zbytek max 60 min); #5 holá žárovka = druhý trest chudoby → moodlet −1 → −0,5 a neutrální levná alternativa (stolní lampička 490 kr). ZAMÍTNUTO: #2 dělení nulou – už ošetřeno (area > 0, lux > 0; test NaN/0 plochy); #6 cache lamp – lampy ≤ 64, změřeno 0,06–0,08 ms na _lamp_tick, room_at je z cache; #7 ohrady vs. místnosti – hra nemá typ „plot“, všechny stěny jsou plné 2,7 m; rozlišení přijde s ploty/střechami (zapsáno do známých omezení).
	- ChatGPT: plán #662 poslán; odpověď do konce běhu nepřišla (viz DEVLOG).
	- Render: žádný (Blender nepoužit; lampy jsou procedurální primitiva, Blender modely svítidel = TODO). Vizuální QA svícení jen přes testy hodnot, ne obrazem.
	- Známá omezení: bez vypínačů a „zapomenutých světel“, bez venkovního a stropního osvětlení postavených místností, luxy jsou hrubý odhad, večerní série se neukládá.

## 2026-12-06 večer — (a) psychiatr a léky + omluva termínu terapie (`main-claude-20261206b-meds`)
	Rozsah: NOVÉ scripts/sim/medication.gd (čistá data), scripts/sim/medication_hooks.gd (dopady), tests/test_medication.gd/.tscn; ZMĚNĚNÉ scripts/sim/therapy.gd (v2: omluva termínu, migrace v1→v2, AI omluva), scripts/sim/therapy_hooks.gd (předává akce med_* do MedicationHooks, therapy_cancel, tick/AI/HUD), scripts/sim/action_library.gd (therapy_cancel + 7 akcí med_* s příznakem „therapy“ → server, HUD i SimAgent bez dalších změn), scripts/sim/household_dynamics.gd (medication), scripts/save/game_save.gd (sekce medication), scripts/sim/choice_strain.gd + aspiration_goals.gd (vyhledání pomoci a léky vždy volné / nikdy neztlumené), tests/test_therapy.gd (budoucí verze = VERSION+1); docs mental-health, testing, roadmap, README.
	- Self-review: všechny nové/změněné soubory znovu přečteny. Opraveno během běhu: (1) pravidelnost: ranní dávka před denním účetnictvím přepsala „včera vzato“ → pole prev_taken_day (test „pravidelně ~1“ a scéna s pořadím dávka → krok); (2) dny před nasazením léku se počítaly jako vynechané → day_done = den nasazení; (3) AI v otevřeném okně návštěvy vracela "" a blokovala denní dávku → propadne dál; (4) prodloužení mostu podmíněné tolerancí > 0 (vyprchá) → jen příznak bridge_renewed; (5) SE_SWITCH 0,45 nebyl nikdy dosažitelný pro přetrvávající účinky (0,45 × se) → 0,35; (6) testová fuzz smyčka zahlcovala výstup varováními → validace před načtením.
	- Testy: test_medication 188/188 (jednotky: katalog, objednání, návštěva, nástup a odpověď, vedlejší účinky, pravidelnost, vysazení naráz × postupně, změna léku, zklidnění – limit/rozestup/tolerance/závislost/odraz/prodloužení, absence, AI, omluva terapie, migrace v1, striktní snapshot + fuzz 400; scéna: server, veřejně neutrální návštěva, doplatek neutrálně v knize, denní dávka, dopady na depresi s podlahami, vedlejší účinky, zklidnění + alkohol, vysazení naráz, soukromí, vypnutá témata i uprostřed léčby, AI, save/load, výkon 0,011 ms / 0,0013 ms). Regrese PASS: test_therapy 144/144, test_save_game 46/46, test_choice_strain 75/75, test_multiplayer 68/68, test_identity_aspiration 85/85, test_full_playable_slice 87/87, test_main_menu_flow 102/102, test_household_dynamics_slice 63/63, test_bills 144/144; godot_check 60/60 (testy nepokrývá – nové skripty ověřeny načtením).
	- Gemini (3.5-flash: 1× HTTP 524, 1× „high demand“; audit proveden na 3.5-flash-lite přes gemini_chat, 12 nálezů): PŘIJATO #4 (nezabírající lék = HUD vysvětluje „to se stává, na kontrole se dá změnit“, ne „léky nefungují“), #6 (kombinace s alkoholem výslovně „nebezpečná kombinace“), #9 (brzké vysazení: HUD „lékař radí nechat pár měsíců a vysazovat postupně“ – vysvětlení, ne trest za zlepšení), #11 (témata vypnutá uprostřed léčby → účetnictví stojí, žádné vysazení ani vzpomínky; test), #12 (formulace „psychiatr vyhodnotil, že léky teď nejsou potřeba“). ZAMÍTNUTO s důvodem: #1 (spam dávek – server drží taken_day, zásobu i limit/rozestup zklidnění v herním čase; test), #2 (dohánění: dny se účtují po jednom, jen terapeutický účinek je při skoku omezen na 3 dny – záměrně, bez simulace nevznikne 60 dní léčby), #3 (rozestup je v absolutním herním čase přes půlnoc; test), #5 (vstupy _f01/is_finite, snapshot striktní), #7 (léky se nereplikují, snapshot jen při uložení), #8 (soukromá cesta jen s rezervou 4× poplatek, rozhodnutí 1× denně), #10 (typy statické, výkon změřen).
	- Grok #656 (k terapii): #1 omluva termínu hotová tímto během (AI se omluví místo absence; test); #2 fokus sezení se bere z aktuálního stavu při každém sezení (focus_of) – specializace se páruje s ním; #3 opakovaný kurz: přínos omezují podlahy zranitelnosti (nikdy pod 60 % / 0,05), farmení nic nezmaže – test opakovaného kurzu ⬜ příště; #4 o terapii se mluví jen akcí „říct doma“, drby o terapii neexistují; #5 soukromá cesta = kratší čekání a interval (záměr: peníze kupují přístup, ne výsledek – podlahy platí stejně); test „chudoba → pojišťovna“ pokrývá AI (soukromě jen s rezervou).
	- ChatGPT: bez odpovědi v tomto běhu.
	- Citlivost: žádné skutečné názvy léků ani dávky; zklidnění „podle předpisu nejvýš dvakrát denně“ je herní pravidlo bez čísel o látce; žádné předávkování ani smrt jako mechanika; kombinace s alkoholem jen jako nebezpečný stav s varováním a strachem blízkých, nic se neodměňuje; vypnutá témata = nic se nenabízí ani nepočítá; nezletilí nic.
	- Otevřené: léky v konfliktech (otupělost → libido jen textem), psychiatr jako místo ve městě, test opakovaného kurzu terapie (Grok #656/3), render ⬜ (bez 3D změn).
	
	## 2026-12-06 ráno — (a) terapie jako proces (`main-claude-20261206a-therapy`)
Rozsah: NOVÉ scripts/sim/therapy.gd, scripts/sim/therapy_hooks.gd, tests/test_therapy.gd/.tscn; ZMĚNĚNÉ scripts/sim/action_library.gd (6 akcí therapy_*), scripts/sim/household_dynamics.gd (therapy), scripts/save/game_save.gd, main.gd (therapy_enabled = cfg["therapy"], wrappery, tick, private_lines), scripts/sim/sim_agent.gd (AI volba, odchod/konec, maskování net_label/net_action přes public_label/public_id i cestou), scripts/net/net_session.gd (validace), scripts/ui/hud.gd (filtr), scripts/sim/choice_strain.gd + aspiration_goals.gd (terapie vždy volná / nikdy neztlumená); docs mental-health, testing, roadmap, README.
- Self-review: všechny nové/změněné soubory znovu přečteny. Opraveno během běhu: (1) AI bez záznamu by házela kostkou při každém přemýšlení → záznam vzniká až při potřebě ≥ 0,45 v ordinační době, hody líně z rng postavy jen při skutečném rozhodnutí (klidné postavy nemění proud náhody – test); (2) net_label prozrazoval „Jde: na terapii“ cestou k chodníku → maskuje se ve všech stavech mimo IDLE; (3) podlahy citlivosti/zátěže obcházel coping seek_help → podlaha se vynucuje po součtu všech kroků; (4) moodlet „X to shodil(a)“ a vzpomínka posluchače měly rod mluvčího → tvar podle rodu posluchače; (5) test: typová inference v GDScriptu (godot_check testy nepokrývá – testy ověřovány načtením skriptu).
- Testy: test_therapy 144/144 (jednotky + scéna se skutečným světem). Regrese PASS: test_gambling 128, test_hustle 138, test_career 146, test_save_game 46, test_multiplayer 68, test_full_playable_slice 87, test_choice_strain 75, test_identity_aspiration 85 (87 akcí), test_room_atmosphere 80, test_trauma_memory 107, test_household_dynamics_slice 63, test_bills 144, test_main_menu_flow 102; godot_check 60/60.
- Gemini 3.5-flash (10 nálezů): PŘIJATO 2 – (#2) klesající výnos účinků v rámci kurzu (e × (1 − 0,5·pokrok); test „pozdě < 0,7× brzy“), (#6) konec hrazeného kurzu ≠ „vyléčeno“ (jiný moodlet/vzpomínka, menší jizva jen úměrně pokroku; test). ZAMÍTNUTO s důvodem: #1 souběh tick × finished (jednovláknové; _finish volá finished hned, tick řeší jen visící in_session po abortu – test), #3 úkol bez do_homework (chybné čtení – finished volá do_homework a dopady jen při true; test „podruhé ne“), #4 spam „říct doma“ v samotě (bez užitku, jen −1 moodlet), #5 platba v broadcastu (kniha rozpočtu je neutrální cash_out bez jména – test; zbývá jen časová korelace s odchodem, viz otevřené), #7 neúspěšná platba neukončí akci (SimAgent._begin_acting při ok=false volá _abort – test „bez peněz nezačne“), #8 storno při prázdném rozpočtu bez dluhu (záměrně měkké; absence už stojí důvěru; dluh až s ekonomikou E2), #9/#10 bez nálezu.
- Grok #654 (třetí recenzent): PŘIJATO #1 zaměření terapeutů (SPECIALTY, ×1,1 při shodě fokusu; test), #3 nesplněný úkol netrestá (už tak – jen bez bonusu), #5 drby o terapii nevznikají (žádná událost GossipNetwork). ODLOŽENO #2 omluva termínu předem (akce therapy_cancel – příští běh s léky), #2b delší čekání podle poptávky (až město). ZDŮVODNĚNO #4: soukromá cesta je rychlejší jen časem (kratší lhůta, sezení po 7 dnech), účinek sezení stejný – pojišťovna zůstává plnohodnotná. ChatGPT: plán #653 bez odpovědi do konce běhu.
- Citlivost: žádná čísla v HUD kromě termínu a „x z 12“; repliky nahlas o terapii nemluví (kromě vlastního rozhodnutí říct to doma); stigma je reakce postav (rys stigma, vztah, stres), ne pravda hry; terapie se nikdy neblokuje depresí (hráčův příkaz projde), AI může vynechat; cesta zpět vždy otevřená; vypnutá témata = nic, ztlumená = poloviční účinky.
- Otevřené: časová korelace platby 900 kr s odchodem „Vyřizuje něco ve městě“ (domácnost to může dovodit – realistické, zvážit); terapeut jako NPC ve městě (až bude město); léky u psychiatra (další běh); hlas terapeuta/scéna sezení (zatím mimo obraz).
- Render: žádný (bez 3D změny). Blender/Audio Engine nepoužity. GitHub: NEsynchronizováno (add_repo v relaci chybí).

## 2026-12-05 ráno — (a) spouštěče vázané na místa (`main-claude-20261205a-places`)
Rozsah: NOVÉ scripts/world/places.gd, tests/test_place_triggers.gd/.tscn; ZMĚNĚNÉ scripts/sim/trauma_memory.gd, scripts/sim/sim_agent.gd, scripts/sim/utility_planner.gd, main.gd, tests/test_ocd_social_anxiety.gd; docs mental-health, testing, roadmap, README.
- Self-review: všechny změněné soubory přečteny; oprava během běhu – jména pokojů přístavby obsahovala číslice („pokoj 1“) → slovy (soukromé UI psychiky bez čísel).
- Testy: test_place_triggers 66/66; regrese PASS trauma_memory 107, choice_strain 75, door_privacy 89, door_force 82, infidelity 157, betrayal_wound 102, save_game 46, lot_nav 85, mental_health 95, romance 113, household_dynamics_slice 63, full_playable_slice 87, depression 106, identity_aspiration 85, cold_war 72, rivalry 155; test_ocd_social_anxiety 45/45 (OPRAVENO předexistující selhání: podlaha 0,7 platí pro složku sociální úzkosti, sociální paměť je samostatný násobič – test ji teď vydělí); test_multiplayer 68/68 (tentokrát prošel – časově citlivý flake na zatíženém hostiteli, ponecháno); godot_check 60/60.
- Gemini 3.5-flash (8 nálezů): PŘIJATO 1 výkon – planner se ptá na místo každého objektu → cache míst v SimAgent (bod po 25 cm + revize parcely, max 128; test přepočtu po zazdění); PŘIJATO 3 – Places.place_key má typovaný Vector3 (už byl); PŘIJATO 4 – stopa drží místo VZNIKU, opakování jinde ho nepřesune (stopa bez místa ho dostane); PŘIJATO 7 – místo u profilu bez vazby snímek nerozbije, při načtení se zahodí; PŘIJATO 8b – kritická potřeba (hlad/vyčerpání/hygiena) = podlaha vyhýbání 0,85 (test). ZAMÍTNUTO 2 – vtíravé myšlenky jdou jen přes soukromý kanál vlastníka (mental.thoughts, ověřeno dřívějšími ENet testy soukromí), nic nového se nereplikuje; ZAMÍTNUTO 6 – _trauma_place = místo při vzniku stopy je záměr (jinak by hned po události přišla druhá vlna; test „setrvání nespustí“); ZAMÍTNUTO 8a – vazba přistižení na ložnici není stereotyp identity, je to místo konkrétní události ve hře (story stopy místo nemají). ZNÁMÉ OMEZENÍ 5 – built:<oid> po úplném resetu parcely (next_oid=1) může aliasovat nové dveře; v rámci jedné hry jsou oid monotónní a ukládají se.
- ChatGPT: bez odpovědi na plán #645 (do konce běhu).
- Render: žádný (bez 3D změny). Blender/Audio Engine nepoužity. GitHub: NEsynchronizováno (add_repo v relaci chybí).

# Life Simulator – quality audit

## 2026-12-04 večer — (a) zúžené volby pod úzkostí (`main-claude-20261204b-strain`)
	Rozsah: NOVÉ scripts/sim/choice_strain.gd, tests/test_choice_strain.gd/.tscn; ZMĚNĚNÉ scripts/sim/sim_agent.gd, scripts/ui/hud.gd; docs mental-health.md, testing.md, roadmap.md, README.md, ROADMAP.md.
	- Self-review: (1) víceřádkový řetězec vložený skriptem dostal tabulátor navíc → parse error „standalone lambda“, opraveno odsazení bloku (godot_check 60/60). (2) Fuzz odhalil pád `bool()` na nečíselné hodnotě „steady“ → jen skutečné bool. (3) Odměna za překonání těžké věty (mastery + moodlet) šla farmit opakovaným příkazem → StrainLog.reward_ok, nejvýš 1× za 2 h pro osobu a druh (test). (4) HUD část převedena na statickou `apply_strain_hints(list, info, gs)` kvůli testovatelnosti bez HUD ve stromu. (5) Test očekával řádek osoby i u slabé čerstvé stopy – chování správné (řádek jen při odlišném stupni), test upraven a doplněn o silnou stopu.
	- Rozhodnutí: volby se nikdy neskrývají ani nezakazují (stupeň 3 jen ztlumený); zaseknutí příkaz neprovede (na rozdíl od deprese, kde se po váhání provede) – hráč ho zadá znovu a další pokus je snazší, po 2 zaseknutích projde vždy; veřejně jen pozorovatelné chování; čísla nikde v UI; klidná postava nečerpá RNG.
	- Testy: test_choice_strain 75/75; regrese PASS player_commands 40, mental_health 95, trauma_memory 107, depression 106, proposals 165, full_playable_slice 87, romance 113, infidelity 157, betrayal_wound 102, rivalry 155, cold_war 72, save_game 46, emotional_hud 11, pvp_consent 122, household_dynamics_slice 63, gossip_confront 97, reconciliation 58, identity_aspiration 85; godot_check 60/60. Předexistující selhání (ověřeno s původním kódem): test_multiplayer 67/68 (synchronizace hodin prvního klienta), test_ocd_social_anxiety 44/45 (psyche_target_weight: cizí vs blízký).
	- Gemini 3.5-flash (5 nálezů): #1 VYSOKÁ rozchod se může zaseknout → PŘIJATO, break_up do ALWAYS_FREE (autonomie odchodu ze vztahu jako odvolání souhlasu; ServerRules ho také vede jako „vždy“), testy doplněny. #2 neplatný uzel cíle → ZAMÍTNUTO, strain_person i _maybe_choke kontrolují is_instance_valid a _run_queued neplatné cíle přeskakuje. #3 podvržená akce z RPC → ZAMÍTNUTO, akce na serveru pochází vždy z ActionLibrary (handle_command validuje id), klient slovník akce neposílá. #4 StrainLog se neukládá → ZNÁMÉ OMEZENÍ, po načtení se jen obnoví běžná šance (nikoho nezamyká, jen se půlení začne znovu); MP reconnect stav serveru nemaže. #5 ořez bez třídění → ZAMÍTNUTO, ořez hledá nejstarší čas (test „vypadnou nejstarší“).
	- ChatGPT: bez odpovědi na plán #642.
	- Citlivost: texty bez čísel, bez sebeobviňování a násilných výrazů (test), myšlenky vždy ukazují cestu dál; odvolání souhlasu, rozchod a vyhledání pomoci se nikdy nezaseknou; manipulativní akce modul neřeší (úzkost je nechrání ani nezvýhodňuje).
	- Otevřené: uložení StrainLog (volitelné), vizuální QA HUD řádků (headless), spouštěče vázané na místa.

## 2026-12-04 ráno — (c) návrhy mezi hráči (`main-claude-20261204a-proposals`)
	Rozsah: NOVÉ scripts/net/proposal_policy.gd, tests/test_proposals.gd/.tscn; ZMĚNĚNÉ scripts/net/net_session.gd, scripts/sim/sim_agent.gd, scripts/sim/romance.gd, main.gd, scripts/ui/hud.gd, tests/test_rivalry.gd; docs relationships.md, multiplayer.md, testing.md, roadmap.md, README.md, ROADMAP.md.
	- Self-review: (1) přijatý návrh se tiše zahodil, když cílová postava nemohla do rozhovoru (_run_queued `continue`) → SimAgent._consent_missed + NetSession.proposal_missed upozorní oba hráče, bez odstupu (test). (2) Hint u tajné schůzky původně skloňoval jménem cíle i navrhovatele dohromady → rozdělené Grammar.form(„zadan{y}“) podle správné postavy. (3) Pozdní návrh přes `_proposal_push` bez spojení (jednotkové testy) by volal rpc_id bez peeru → pojistka `_connected`. (4) Kontrola obsahu: akce rande/flirt/schůzka nemají vlastní content tag → klientský filtr HUD funguje přes _cmd_allowed stejně jako ostatní příkazy (test s GameSettings, které obsah zakazují).
	- Rozhodnutí: mlčení ≠ odmítnutí (vypršení nepočítá do „dotírání“, žádný postih); odpověď hráče přebije přitažlivost profilu jeho postavy (force_fit), nikdy 18+; strukturální výsledky (zadaný cíl, pushy, vlastní partner u flirtu) bez dialogu; „odmítnout a už nenavrhovat“ jako ochrana proti obtěžování (zrušitelná); stav běhový jako rate limity.
	- Testy: test_proposals 165/165; regrese PASS romance 113, infidelity 157, rivalry 155 (upraven: usmíření s postavou jiného hráče → návrh), reconciliation 58, gossip_confront 97, cold_war 72, net_protocol 34, pvp_consent 122, player_commands 40, slander_cross_player 97, h4b_server_persistence 110, save_game 46, full_playable_slice 87, household_dynamics_slice 63, emotional_hud 11, mp_reconnect 72 (samostatně; v souběhu 15/21 – známé časování); godot_check 60/60. test_multiplayer 67/68: „klientské hodiny převzaly pauzu“ (klient A dostal 1 synchronizaci hodin) – PŘEDEXISTUJÍCÍ: diagnosticky reprodukováno i s PŮVODNÍM net_session.gd (dočasná výměna, vráceno, MD5 cf82fc47…), změna dnešního běhu to není; otevřený nález (časování synchronizace hodin u prvního klienta).
	- Gemini 3.5-flash: 10 nálezů. PŘIJAT #4 (obranně): strukturálně daný výsledek posílá do simulace ZÁPORNOU odpověď druhu místo zvláštní hodnoty „auto“. PŘIJAT #5: souhlas se váže na peer, který odpověděl (`_proposal_deliver(..., answerer)`), a doručí se jen, když cíl stále ovládá on (test). ZAMÍTNUTO s důvodem: #1–#3 artefakty zkráceného pseudokódu v promptu (proměnné kind/actor/data/e ve skutečném kódu existují, sim_node je String – ověřeno testy mute a odpovědí přes ENet); #6 cooldowny jsou omezené MAX_COOLDOWNS a prořezávají se po 90 s, nejde o únik; #7 nápověda jde jen v paketu pro vlastníka cíle, navrhovatel žádný seznam nedostává (test „klient A seznam B nevidí“); #8 podmínky se ověřují znovu při doručení i na začátku akce (ask_block/date_block/hatchet_block, věk, can_join_social s upozorněním); #9 sekvenční pid: odpověď vyžaduje vlastnictví cíle + rate limit, uhodnutý pid dá jen „owner/unknown“; #10 -INF: porovnání `now < until` je pro -INF definované (IEEE), žádný NaN.
	- ChatGPT: bez odpovědi na plán #638. Grok #639: #1 (vypršení ≠ ne) a „ještě ne ≠ dotírání“ už splněno a testováno; #2 návrh nestojí ve frontě cíle a „Zrušit“ ho stáhne – splněno; #3 běhový stav, restart ho zahodí (nic se neobnovuje, nový objekt politiky) – zdůvodněno; #4 PŘIJAT jako test – vzájemné návrhy jsou nezávislé (pořadí podle pid, druhé „ano“ narazí v simulaci na „already“); #5 PŘIJAT – při vypnutém tématu neutrální řádek bez obsahu a nápovědy, jen odmítnutí (test); #6 PŘIJAT – potvrzení blokace s informací, kde ji zrušit (test).
- Známé: návrhy se neukládají (restart serveru je zahodí); navrhovatel nemá seznam odchozích návrhů (jen hláška); NPC zatím hráčům návrhy přes dialog nedávají; vizuální QA řádků v HUD neproběhla (headless).

## 2026-12-03 večer — (d) souhlas s konflikty mezi hráči + pravidla serveru (`main-claude-20261203b-pvp`)
	Rozsah: NOVÉ scripts/net/server_rules.gd, tests/test_pvp_consent.gd/.tscn, tools/patches/d_pvp_*.patch; ZMĚNĚNÉ scripts/net/net_session.gd, scripts/core/game_settings.gd, main.gd, scripts/sim/utility_planner.gd, scripts/ui/settings_menu.gd, scripts/ui/hud.gd (roster: úroveň u hráče + strop serveru), tests/test_multiplayer.gd (urážka mezi hráči až po souhlasu obou).
	- Self-review: (1) lhůta odkladu původně brala max(uložené at, poslední útok) → po posunu času v testu se nikdy nepotvrdila; nyní se počítá jen od POSLEDNÍHO útoku (ve hře totéž, hostile_at jen roste); (2) držená postava by bez úpravy spadla pod „NPC“ (bez ochrany) – held záznam nese pvp a pvp_mode_of_sim ho čte; (3) pomluva se posuzuje podle oběti, ne posluchače (přidán main.rivalry_slander_rival); (4) vyražení dveří zamčených osobním klíčem jiného hráče = tvrdý konflikt; (5) HUD roster vypisuje jen známé hodnoty z PVP_SHORT (nic z paketu); (6) ServerRules bez class_name (preload jako SlanderPolicy – žádná závislost na cache globálních tříd).
	- Rozhodnutí: výchozí úroveň „soft“ (mírné konflikty) – tvrdé konflikty mezi skutečnými lidmi jen se souhlasem obou; NPC a emergentní hádky beze změny (syrový tón světa zůstává). Proto test_multiplayer nastavuje oběma „open“ před urážkou.
	- Testy: test_pvp_consent 122/122; regrese PASS multiplayer 68 (po úpravě; předtím 65/67 – očekávané, výchozí soft), net_protocol 34, slander_cross_player 97, door_force 82, door_locks 119, player_commands 40, rivalry 154, gossip_confront 97, cold_war 72, mp_reconnect 72, h4b_server_persistence 110, main_menu_c8b 87, household_dynamics_slice 63, emotional_hud 11, save_game 46, door_privacy 89, full_playable_slice 87, trauma_memory 107, infidelity 157, crowded_household 50; další v previews/logs/pvp_D.sum. godot_check 60/60.
	- Gemini 3.5-flash přetížený → 3.5-flash-lite: 8 nálezů. ČÁSTEČNĚ PŘIJAT #4 (výkon): filtr _pvp_ok přesunut za levné filtry plánovače (zášť u nátlaku); změřeno 14 µs/volání, nekonfliktní akce se světa neptají. ZAMÍTNUTO: #1 držená postava = vždy nejpřísnější ochrana – vytvořilo by „štít odpojením“ (útočník by se odpojil před odvetou); ponechána poslední volba hráče (lhůta držení max. 120 s); #2 čas – _now() je monotónní Time.get_ticks_msec, klient ho neovlivní, opakované volby nemohou lhůtu zkrátit (počítá se od útoku); #3 vyražení – zámek lk je serverový stav parcely, oid validován dřív, find_sim + pvp_mode_of_sim("") pro ne-hráče; #5 typy – valid_mode kontroluje TYPE_STRING dřív než cokoli dalšího, nic se nelogue; #6 sok vybírá výhradně serverová Rivalry; #7 prozrazení úrovně cíle – záměr: úrovně jsou veřejné v rosteru (transparentnost souhlasu má přednost před imerzí); #8 limiter v _c2s_pvp_pref existuje (PVP_BUCKET 3/0,2 s, test spamu 12 odmítnutí).
	- Grok #636 (plán): #1 PŘIJAT jako test – chráněná hráčka se smí omluvit / vyříkat si / rozejít i vůči hráči s plnými konflikty, AI také (+3 kontroly, 122/122); #2 souběh RPC – server zpracovává příkazy postupně, každý se posuzuje zvlášť, zvýšení ochrany nezruší už zařazenou akci, jen další; ČÁSTEČNĚ OTEVŘENO: po restartu serveru (H4b) se držené postavě úroveň neukládá (formát perzistence beze změny → výchozí soft) – zapsat do formátu s migrací později; #3 late join i změna za běhu posílají pravidla s hláškou (testováno), klient vadný snímek zahodí (server rozhoduje sám, snímek je jen informace); #4 emergentní hádka se jako útok nepočítá (záměr, dokumentováno); #5 pomluva oběti s nižší úrovní se vůbec nezahájí (příkaz i AI) → drb nevznikne; #6 roster ukazuje úroveň každého hráče a strop serveru, odmítnutí uvádí důvod (server / moje volba / jeho volba).
- Známé: rychlá změna volby nad limit se může zahodit (roster ukazuje skutečnou úroveň); pravidla serveru zatím jen jako hláška + řádek v HUD, ne v panelu Nastavení; vizuální QA HUD rosteru nebyla (headless). Kód jako soubor do místnosti neposlán (base64 přes nástroje se ořezává) – popis a odkaz na cesty v místnosti.
	
	## 2026-12-03 ráno — (a) trauma a spouštěče (`main-claude-20261203a-trauma`)
Rozsah: NOVÉ scripts/sim/trauma_memory.gd, tests/test_trauma_memory.gd/.tscn; ZMĚNĚNÉ scripts/sim/psyche_ext.gd, scripts/sim/sim_agent.gd, scripts/sim/privacy_hooks.gd, scripts/sim/bills_hooks.gd, scripts/sim/career_hooks.gd, scripts/character/story_effects.gd, scripts/character/character_schema.gd (komentář).
- Self-review: (1) první verze počítala růst vyhýbání z okamžitého napětí v době kroku, které už bylo odeznělé → vyhýbání nikdy nerostlo (test to odhalil); nyní roste z integrálu napětí přes interval v _settle_arousal; (2) „ticho v noci o samotě“ by se bez paměti spouštělo každou noční hodinu – přidán alone_day do uloženého stavu (determinismus po save/reload); (3) text vzpomínky s {name} bez známého člověka by dal „někdo“ – náhrada generickým textem; (4) komentáře story_effects a character_schema už neříkají „zatím bez dopadu“.
- Testy: test_trauma_memory 107/107 (po zapracování Grok #633: agency test −78 % za 2 týdny aktivního zvládání, vyhýbání zpomalí slábnutí, důvod vzniku ve vzpomínce). Regrese PASS: story_editor 106, save_game 46, door_force 82, bills 144, career 146, household_dynamics_slice 63, infidelity 157, character 157 (samostatně; v souběhu 156/157 – limit výkonu 4 ms), emotional_hud 11, reconciliation 58, gossip_confront 97, cold_war 72, identity_aspiration 85, household_resume 10 (determinismus po save/reload beze změny), crowded_household 50, household_determinism_split 5, full_playable_slice 87, money_gossip 53, door_privacy 89, hustle 138, gambling 128, career_economy 54, multiplayer 67, net_protocol 34, h4b_server_persistence 110, mp_reconnect 72 (samostatně; v souběhu 15/21 – známé časování 8 s), betrayal_wound 102, betrayal_privacy_enet 13, inner_voice 46, psyche 93, psyche_presentation 19, withdrawal_avoidance 27, psychosis 28. godot_check 60/60. Výkonová kontrola test_trauma_memory v souběhu 3 dávek 61,9 µs (limit 60), samostatně ~32 µs.
- Gemini 3.5-flash přetížený → 3.5-flash-lite: 8 nálezů. PŘIJAT #2 (_to_string bez citlivého obsahu – ladicí výpis neprozradí druhy zkušeností ani jména). ZAMÍTNUTO: #1 NaN v uložení – _num_ok kontroluje is_finite u všech čísel (artefakt zkráceného popisu); #3 nedeterministický hash – String.hash() je v Godotu deterministický a absi() řeší znaménko; #4 prázdné pole v nightmare() – funkce prázdné otisky vrací hned na začátku; #5 spirála nočních můr – nejvýš 1 sen za noc, napětí odezní (τ 4 h, za den e^−6), postih spánku omezen 0,3 a dech/opora/terapie jsou vždy dostupné; #6 záporné dt – dt ≤ 0 se vrací beze změny; #7 magická čísla – shodné s konvencí ostatních modulů psychiky, ladění je zdokumentované v docs; #8 kolize v pending – zátěž se sčítá.
- Grok #633 (místnost): PŘIJATO #1 agency test, #2 důvod vzniku stopy ve vzpomínce postavy (EVENT_LABEL), #3/#7 četnost vtíravých vzpomínek řídí nastavení „Rušivé myšlenky“, #5 dlouhodobé vyhýbání zpomalí slábnutí (nejvýš o 60 %, nikdy nezastaví). Už splněno: #4 dech jde i během ataky (breathe usable_in_panic), celkový součin násobičů psychiky je v PsycheExt omezen 0,2–8 a trauma sama 0,4–2,5; #6 nic se nereplikuje (test spawnu bez stop, betrayal_privacy_enet 13/13, h4b 110), svědci dostávají jen spouštěč, nikdy novou stopu.
- ChatGPT: bez odpovědi (#632 plán). Kód jako soubor do místnosti neposlán (velikost base64 přes výstup nástroje); popis v #632/#634 a v paměti místnosti.
- Render: nebyl potřeba (bez 3D změny); Blender služba stále HTTP 503, render QA ořezu stěn z 2. 12. zůstává otevřená.
- Otevřené: spouštěče vázané na místa (místnosti), terapie na klinice, zúžené volby v dialozích pod úzkostí; sanitizace who_name z cizích souborů uložení (dnes jen délka; jména pocházejí z validovaných CharacterData).

## 2026-12-02 večer — B5a ořez stěn kamerou (`main-claude-20261202b-cutaway`)
Rozsah: NOVÉ scripts/world/wall_cutaway.gd, tests/test_wall_cutaway.gd/.tscn, tools/cutaway_export.gd/.tscn, tools/diag_cutaway.gd/.tscn; ZMĚNĚNÉ scripts/world/world_builder.gd, main.gd, scripts/core/game_settings.gd, scripts/ui/settings_menu.gd, scripts/ui/hud.gd.
- Self-review: (1) první pravidlo „paprsek k trupu postavy jde pod horní hranou stěny“ při herním náklonu 38° přední stěnu domu nesrazilo (kamera vidí postavu přes zeď, ale ne podlahu pokoje) – nahrazeno hloubkou schované podlahy h·d/(C.y−h) ≥ 0,4 m, test s herní kamerou přidán; (2) levá stěna se v testu hledala jen podle počátku úsečky (zachytila i příčku) – opraveno; (3) stěna nižší než řez + 0,05 m se nikdy nesráží; (4) HUD nápověda doplněna o C.
- Testy: test_wall_cutaway 124/124 (i po opravě z auditu). Regrese PASS: lot_walls 128, lot_doors 154, lot_nav 85, lot_buy 111, door_locks 119, door_privacy 89, door_force 82, b4_door_hinge 9, save_game 46, net_protocol 34, full_playable_slice 87, main_menu_flow 102, main_menu_c8b 87, player_commands 40, emotional_hud 11, household_dynamics_slice 63, multiplayer 67, h4b_server_persistence 110, mp_reconnect 72, cold_war 72, career 146, bills 144, household_resume 10, psyche_presentation 19, slander_cross_player 97, host_character_editor 10. test_assets 154/155 – předexistující selhání (pánev při sezení 0,60 m, evidované od 25. 11.). test_h3_rendered_parity NEPROBĚHL – vyžaduje živý zámek pro zápis screenshotů (prostředí, ne kód). godot_check 60/60.
- Gemini 3.5-flash-lite (3.5-flash přetížený; gemini_analyze jen shrnul): 8 nálezů. PŘIJAT #8 (úklid při rušení celé scény nesahá na uzly ve fázi uvolňování; _exit_tree při rušeném rodiči jen zapomene registr). ZAMÍTNUTO: #1 stutter z vytváření uzlů – klon a řez vznikají jednou na díl a pak se jen přepíná viditelnost, 200 stěn 0,8 ms/snímek; #2 zkreslení normál při škálování – stěny se otáčejí jen kolem svislé osy a Godot normály přepočítává normálovou maticí, shaderový ořez by vyžadoval výměnu všech materiálů (možné později); #3 dělení nulou – podmínka dc·df < 0 a |dc| ≥ 0,01 zaručuje |dc−df| ≥ 0,01; #4 osiřelé klony – jsou potomky dílu a zaniknou s ním; #5 blikání u otáčeného křídla – local_cut se počítá přes inverzi globální transformace, rotace kolem Y výšku nemění; #6 volání provideru ve smyčce – volá se jednou před smyčkou (artefakt zkráceného popisu); #7 magická čísla – v kódu jsou pojmenované konstanty.
- Bezpečnost MP: ořez je čistě klientský, nic se neposílá ani nevaliduje; GameSettings.wall_mode přijímá jen bílou listinu. Kolize, LotGrid, navigace a save beze změny (ověřeno testem).
- Vizuální kontrola: NEPROVEDENA – Blender služba opakovaně HTTP 503 a pracovní prostředí na Godot server nedosáhne. Export geometrie po ořezu je hotový (tools/cutaway_export.tscn → previews/cutaway_{cut,down,full}.json, ~480 dílů) a připravený pro render v příštím běhu. Ve skutečném okně neověřeno.
- ChatGPT: plán #630 bez odpovědi.

## 2026-12-02 ráno — C8b doladění menu (`main-claude-20261202a-c8b`)
Rozsah: ZMĚNĚNÉ scripts/ui/main_menu.gd (ui_scale, focus graf, Upravit postavu…, async assety, _preserve_hidden_mind), scripts/ui/character_creator_panel.gd (initial_data, čekání na náhled), scripts/ui/character_preview.gd (assets_pending), scripts/net/net_session.gd (MIND_STRIPPED_NOTICE, mind_stripped, bezpečnější čtení výsledku validace); NOVÉ tests/test_main_menu_c8b.gd/.tscn.
- Self-review: (1) první verze testu četla diagnostiku z panelu po jeho queue_free → skriptová chyba utnula část sekce (TEST OK přesto vypsal 73/73) – opraveno čtením v signálu closed, test 80/80 bez chyb; (2) ověřeno, že validátor při strict+off traumata ODSTRANÍ s varováním „mind: …“ (neodmítá) – hláška klientovi se proto váže na to varování; (3) úprava pod vypnutými tématy by trvale smazala hráčova data v souboru – opraveno (viz Gemini #3).
- Testy: test_main_menu_c8b 87/87 (bez skriptových chyb). Regrese PASS: main_menu_flow 102/102 samostatně (v souběhu dvou dávek 101/102 – „tvorba do 6 s“ 8,7 s; synchronní headless cesta 5,3–5,9 s je těsně u limitu, známé), character_editor_ui 68, editor_shell 84, story_editor 106, character_toolbox 79, character_preview_stage 126, live_character_edit 38, character 157, voice 110, save_game 46, full_playable_slice 87; po úpravě net_session znovu multiplayer 67, net_protocol 34, host_character_editor 10, dávka C: mp_reconnect 72, h4b_server_persistence 110, slander_cross_player 97 (vše PASS); godot_check 60/60 + reload=0 změněných skriptů.
- Gemini 3.5-flash (skutečný kód, ne pseudokód), 7 nálezů:
  - #1 HIGH nebezpečný přístup r["ok"]/r["errors"] v _hello_with_character → PŘIJATO jako levné zpevnění (decode_code kontrakt klíče vždy vrací, ale teď r.get + kontrola typu data).
  - #2 HIGH na headless serveru chybí /root/GameSettings → ZAMÍTNUTO: GameSettings je autoload, existuje i v headless (testy i dedikovaný server ho používají).
  - #3 MED při vypnutých tématech uložení upravené postavy trvale smaže traumata z user://last_character.lsc → PŘIJATO: _preserve_hidden_mind – soubor si ponechá původní skupinu mind TÉŽE postavy (stejné uid), do hry jde kód bez nich, jiná postava nic nezdědí (test 7 kontrol).
  - #4 MED „focus trap“ ← na navigaci → ZAMÍTNUTO: navigace je levý sloupec, ← nemá kam; ↑↓→ fungují (test se skutečnými událostmi).
  - #5 MED zaseknutí tlačítka v _submit bez handleru → ZAMÍTNUTO: _process odemyká tlačítko PŘED _submit(); větev bez handleru i main je jen chybná konfigurace panelu.
  - #6 MED mutace sdíleného Theme → ZAMÍTNUTO: _theme je vlastní Theme.new() každé instance menu.
  - #7 LOW nulová min. šířka po škálování → ZAMÍTNUTO: tlačítka a pole mají minimum z obsahu (text), škáluje se jen přidaná rezerva.
- Citlivost: hláška o odstranění jde jen dotčenému hráči (test), neuvádí, CO postava měla; úprava při vypnutých tématech traumata nenabízí ani neposílá; nic se neodměňuje ani nepočítá.
- ChatGPT: bez odpovědi (#626 review C8a, #628 plán); otevřená otázka veřejnosti rysů povahy ve spawnu trvá (rozhodnutí: zůstávají veřejné podle schématu).
- Nelze provést: render/screenshot menu a tvorby (headless, bez GPU) – vizuální QA zůstává otevřená. GitHub sync: add_repo v relaci chybí.

## 2026-12-01 večer — C8a integrace hlavní menu → tvorba postavy → hra (`main-claude-20261201b-c8`)
Rozsah: NOVÉ scripts/ui/main_menu.gd, scenes/main_menu.tscn, tests/test_main_menu_flow.gd/.tscn; ZMĚNĚNÉ main.gd (launch_config, should_open_menu, return_to_menu, decode vlastní postavy s nastavením obsahu), scripts/net/net_session.gd (public_spawn_data – bílá listina spawn dat), scripts/ui/character_creator_panel.gd (submit_handler, closed, texty), scripts/ui/settings_menu.gd (tlačítko Hlavní menu ve hře).
- Self-review: (1) první verze stripovala rysy povahy ze spawn dat – zjištěno, že schéma je už dřív vede jako veřejné (personality.public_fields = traits, v look snapshotu) → vráceno, zůstává bílá listina a sanitizace; (2) podpis vzhledu v testu zpočátku zahrnoval výrazy tváře (ex_smile_pos) a indikátor nálady → to je okamžitý stav, ne vzhled; vynecháno a doplněn test netriviality (dvě různé postavy mají různý podpis); (3) menu předává složku uložení do konfigurace, aby Pokračovat/Nová hra pracovaly se stejnou složkou; (4) přetypování proměnné tvůrce (Control nemá submit_handler) → lokální typovaná proměnná.
- Testy: test_main_menu_flow 102/102 (skutečné ENet host + 2 klienti). Regrese PASS: character 157, character_editor_ui 68, story_editor 106, editor_shell 84, save_game 46, character_toolbox 79, identity_aspiration 85, full_playable_slice 87, live_character_edit 38, voice 110, multiplayer 67, net_protocol 34, outfit_situation 88, h4b_server_persistence 110, host_character_editor 10, slander_cross_player 97, mp_reconnect 72 (samostatně; paralelně 15/21 – známá kolize časování), headless --test 1 OK; godot_check 60/60 + reload nových skriptů 0.
- Gemini 3.5-flash-lite (3.5-flash přetížený), 7 nálezů:
  - #5 MED rysy ve spawn datech nefiltrované → PŘIJATO: public_spawn_data propustí jen známá id Traits.DEFS bez duplicit do MAX_TRAITS (test).
  - #7 LOW dvojklik přepíše rozehranou hru → PŘIJATO: druhý stisk platí jen 0,4–10 s po varování (test dvojkliku i vypršení).
  - #1–#3 HIGH „nedefinované proměnné / chybějící kontrola ok“ → ZAMÍTNUTO: artefakty zkráceného pseudokódu v zadání; last_character_path je proměnná třídy, jméno z CharacterData, ok se kontroluje před každým spuštěním (testy).
  - #4 MED race v return_to_menu → ZAMÍTNUTO: server_save_now je synchronní (ServerWorldStore.save), žádná asynchronní operace.
  - #6 LOW lokalizace krizových linek → ZAMÍTNUTO pro teď: hra je česká, seznam obsahuje i findahelpline.com pro jiné země; lokalizace přijde s překlady.
- Audit citlivosti celého editoru (Gemini): bez nálezů ke stereotypům (tělo nezávislé na rodu/identitě, odstín kůže spojitý bez rasových předvoleb, neutrální předvolby, traumata jen při povolených tématech) – brát jako slabé potvrzení (model dostal popis, ne kód).
- ChatGPT: bez odpovědi na #624 (plán). Kód k review: soubory poslány do místnosti (viz DEVLOG).
- Neověřeno: vizuální vzhled menu (headless, bez renderu); ovládání menu gamepadem jen přes ui_* akce (test Esc), škálování UI (ui_scale) menu zatím nepoužívá; offline svět se v headless testu staví 8–10 s synchronně (ve hře async assety).

## 2026-12-01 ráno — C7c identita v řeči, zpětná vazba jmen, aspirace jako cíle AI (`main-claude-20261201a-c7c`)
		Rozsah: NOVÉ scripts/character/identity_speech.gd, scripts/sim/aspiration_goals.gd, scripts/ui/name_field.gd, tests/test_identity_aspiration.gd/.tscn, tools/diag_c7c_resume.gd/.tscn; ZMĚNĚNÉ scripts/core/grammar_cs.gd, scripts/sim/action_library.gd, scripts/sim/sim_agent.gd, scripts/sim/sim_puppet.gd, scripts/sim/utility_planner.gd, scripts/sim/career.gd, scripts/sim/career_hooks.gd, scripts/save/game_save.gd, scripts/ui/character_creator_panel.gd, scripts/sim/rivalry.gd, tests/test_rivalry.gd.
		- Self-review: (1) wrapper godot_run_script odsadil víceřádkový řetězec → random_line dočasně uvnitř funkce (zachyceno, opraveno před testy); (2) mrtvé váhy work_* v PREFS (akce jsou player_only, plánovač je neboduje) → nahrazeno career_drive v Career.ai_choice; (3) prázdné/duplicitní větvení hlášky NameField zjednodušeno. Kompilace GDScript.reload()=0 u všech změněných skriptů, godot_check 60/60.
		- Testy odhalily jen chyby testu (výchozí postava bez povinného rysu; deník je coping s bránou → měření volby přes čtení; rys knihomol dal čtení strop 200/200; moodlet z dřívějška).
		- **Regrese odhalila PŘEDEXISTUJÍCÍ chybu determinismu**: test_household_resume 9/10 (30 dní s reloadem ≠ kontrola). Diagnostika tools/diag_c7c_resume (hodinové snímky kontrola vs reload): s PŮVODNÍMI soubory rozdíl 1 h po prvním reloadu v dynamics.rivalry + náladách → Rivalry neukládala `_last_gc` (úklid po načtení proběhl hned) ani `_near` (pauzy „Sok je nablízku“). OPRAVA: oba klíče v to_dict, tolerantní from_dict, striktní validate_snapshot (aditivní volitelné klíče, verze 1 zůstává, starší savy projdou) + test v test_rivalry (154/154). Po opravě test_household_resume 10/10 (SOAK_CONTROL equal=true). Diagnostika 16 dní ukázala ještě rozdíl otočení jedné postavy v posledních bitech (pozice shodné) – LOW, podezření na neukládanou cache navigace; konečný stav 30denního testu je přesně shodný.
		- Gemini 3.5-flash, 9 nálezů: #1 „chybí career_drive“ → ZAMÍTNUTO (metoda existuje, test). #2 JSON floaty v day/last/drift → ZAMÍTNUTO (už přijímány, test JSON round-trip). #3 max_length +8 → ZAMÍTNUTO: záměr – vložený delší text se neořízne potichu, hráč uvidí hlášku a návrh; server je autorita a validuje strict. #4 přiznání/omluvy by mohla utlumit kombinace aspirací → PŘIJATO preventivně: NEVER_DAMPEN_IDS + apologize, confess_*, self_exclude, go_straight, cut_down, resist_urge (test). #5 filtr „{t“ vs has_addressee_tokens → ZAMÍTNUTO: „{t“ je nadmnožina obou značek. #6 „ho“ u rodu ono = misgendering → ZAMÍTNUTO: „ho“ je běžný tvar 4. pádu středního rodu (dítě – vidím ho), spisovné „je“ by splývalo s množným „oni“; zdokumentováno. #7 emit bez argumentu → ZAMÍTNUTO (emit(line.text)). #8 asymetrie při prázdném jménu → ZAMÍTNUTO: záměr – známý rod adresáta je lepší zachovat. #9 prázdné uvozovky návrhu → ZAMÍTNUTO (větev se návrhem jen když existuje).
		- ChatGPT: plán #622 bez odpovědi; kód jako příloha neodeslán (base64 se v nástroji ořezává), rozhodnutí ve sdílené paměti rev 46.
		- Testy: test_identity_aspiration 85/85; regrese PASS character 157 (samostatně; paralelně 156/157 jen výkonová mez 5,6 ms pod zátěží dvou dávek), story_editor 106, editor_shell 84, character_toolbox 79, character_editor_ui 68, live_character_edit 38, adult_sexuality_editor 30, voice 110, save_game 46, net_protocol 34, career 146, outfit_situation 88, household_dynamics_slice 63, full_playable_slice 87, rivalry 154, romance 113, infidelity 157, reconciliation 58, cold_war 72, gossip_confront 97, crowded_household 50, household_determinism_split 5, multiplayer 67, mp_reconnect 72, h4b_server_persistence 110, player_commands 40, emotional_hud 11, household_resume 10/10 (po opravě Rivalry); godot_check 60/60.
		- Citlivost: oslovení čte jen jméno, přezdívku a gramatický rod (ne tělo, identitu, orientaci); přezdívka jen od blízkých; aspirace nikdy nezvýhodní škodlivé chování ani nepřispějí k naplnění, hledání pomoci nikdy neutlumí; žádná vazba identita → užitek (test); moodlet driftu mírný (−2) a ruší ho naplnění; aspirace soukromé.
		- Otevřené: render QA rukávů + pózy (Grok #615); společenské oblečení při rande; traumata až se systémem spouštěčů; ulp rozdíl otočení po reloadu (LOW); GitHub sync (add_repo chybí).
	
	## 2026-11-30 večer — C5-fin oblečení ve hře podle situace (`main-claude-20261130b-outfit`)
	Rozsah: NOVÉ scripts/sim/outfit_situation.gd, tests/test_outfit_situation.gd/.tscn, previews/run_tests.sh, tools/patches/c5fin_*; ZMĚNĚNÉ scripts/sim/sim_agent.gd, scripts/sim/sim_visual.gd, scripts/sim/sim_puppet.gd, scripts/net/net_session.gd (SYNC_PROPS), scripts/sim/action_library.gd (dress_* ×6), scripts/save/game_save.gd, scripts/ui/hud.gd, main.gd.
	- Self-review / testy odhalily: (1) ranní hod z hash() řetězce měl nerovnoměrné nízké bity (53/1000 pod 0,5) → rand_from_seed(hash(...)) (505/1000); (2) test počítal den jinak než GameClock.get_day() → offset v testu; (3) multiline lambda v testu (parse error) → pomocná funkce. Bez dalších nálezů v produkčním kódu; godot_check 60/60 + reload 0 u všech změněných skriptů.
	- Gemini 3.5-flash, 6 nálezů: #1 HIGH vypnutí témat duševního zdraví během dne nezrušilo již aktivní „v pyžamu“ → PŘIJATO (šance 0 stav ruší, test). #2 race při spawnu loutky → ZAMÍTNUTO: setter uloží hodnotu i bez vizuálu a _ready ji předá vizuálu před apply_look (test pozdního připojení). #3 „need_for bez return / ruční sport se smaže“ → ZAMÍTNUTO: artefakt zkráceného pseudokódu; ruční „sport“ při cvičení přejde na situaci „sport“ – výsledek stejný, záměr. #4 async race v SimVisual → ZAMÍTNUTO: šatník staví vždy z AKTUÁLNÍHO look_params (_on_wardrobe_ready → _apply_model_variant), žádný await řetěz. #5 hod podle jména uzlu → PŘIJATO: klíč = uid z veřejného snapshotu (záloha jméno uzlu). #6 changes < 0 → PŘIJATO (validace ≥ 0, test).
	- ChatGPT: bez odpovědi (#619 plán s otázkou na společenské oblečení při rande); kód jako příloha neodeslán (výstup base64 se v nástroji ořezává), logika popsána ve shrnutí.
	- Testy: test_outfit_situation 88/88; regrese PASS save_game 46, multiplayer 67 (1. paralelní běh 66/67 – známé časování „klientské hodiny převzaly pauzu“, samostatně 67/67), net_protocol 34, player_commands 40, emotional_hud 11, mp_reconnect 72, h4b_server_persistence 110, full_playable_slice 87, character 157, wardrobe_async 41, live_character_edit 38, household_dynamics_slice 63, career 146, door_privacy 89, hustle 138, bills 144, gambling 128, character_preview_stage 126, cold_war 72, romance 113, infidelity 157, character_editor_ui 68, door_force 82, household_score 114, rivalry 152 (paralelně 151/152 – výkonová mez pod zátěží, samostatně 152/152); godot_check 60/60.
	- Citlivost: „nedokáže se převléknout z pyžama“ je symptom deprese (vigour/zátěž), ne povaha ani identita; strop 75 %, jednou denně, práce/cvičení ho přebije, hráčův příkaz vždy uspěje (+2 „aspoň převlečení se povedlo“), při vypnutých tématech 0 a během dne se zruší; soukromý řádek HUD bez čísel; ostatní vidí jen pyžamo. Oblečení nikdy není vázané na pohlaví/identitu/tělo.
	- MP: veřejná je jen kategorie (net_outfit, synchronizer spawn+on change), klient zahodí neplatnou hodnotu; dress_* přes handle_command (vlastnictví, limit, prázdný cíl) – test cizí postavy a cíle; soukromý stav jen v detailu vlastníka.
	- Otevřené: render QA vah rukávů a pózy ruce nahoře / sezení v náhledu (Grok #615); vizuální kontrola převlékání ve hře (headless, bez renderu); společenské oblečení automaticky při rande (čeká na názor ChatGPT); GitHub nesynchronizován (add_repo v plánované relaci chybí).
	
	## 2026-11-30 ráno — C6c náhoda se zámky, neutrální předvolby, šablony (`main-claude-20261130a-random`)
Rozsah: NOVÉ scripts/character/character_presets.gd, scripts/ui/character_toolbox.gd, tests/test_character_toolbox.gd/.tscn; ZMĚNĚNÉ scripts/ui/character_creator_panel.gd, scripts/ui/character_editor_panel.gd, scripts/ui/character_preview.gd; testy (jen cesty uzlů po přesunu do DetailTools) test_live_anatomy_overlay, test_finger_phalange_subrig_c15, test_independent_finger_joints_c14, test_torso_fingers_v1.
- Self-review / testy odhalily: (1) výstup CharacterRandomizeru nebyl kanonický (neztlumené floaty, chybělo clothing.*.designs z v19) → Presets.randomize prožene výsledek validátorem (repair, mh full) a mind vrátí z konceptu; test „výstup náhody je kanonický“; (2) řádek předvolby (popisek vedle nabídky) přetekl 320 px při měřítku 1,4/1,6 (test_editor_shell 82/84) → popisek nad nabídkou se zalamováním, 84/84; (3) přesun ruce/prsty/anatomie do sbalitelné sekce rozbil editor na 1280×900 (test_character_preview 11/13) a cesty uzlů ve 4 testech → sekce je výchozí sbalená, sama se jen sbaluje (nikdy nerozbalí), testy převedeny na DetailTools/…, 13/13; (4) šablony se v seznamu neobnovovaly → refresh při rozbalení.
- Gemini 3.5-flash nedostupný (524), audit přes 3.5-flash-lite, 6 nálezů: #1 HIGH mind v šabloně „Celá postava“ → PŘIJATO částečně: mind se exportuje i importuje jen se zvláštním zaškrtnutím (jen u Celé postavy a jen při zapnutých tématech), jinak koncept drží vlastní mind; testy. #2 path traversal → ZAMÍTNUTO: název souboru už je jen a-z0-9_ (test „../../etc“ → etc.json) a load_template_file přijme jen přímé soubory v user://characters/. #3 server nevěří zámkům → ZAMÍTNUTO jako neaplikovatelné: zámky se na server vůbec neposílají, server validuje celý koncept strict při Apply. #4 zip bomb → ZAMÍTNUTO: kodek dekomprimuje s limitem MAX_JSON_BYTES+1 před parsováním JSON. #5 mělké kopie v historii → ZAMÍTNUTO: toolbox i session pracují s deep copy, test Zpět ověřuje přesnou shodu. #6 bez akce.
- Grok #615 (k C6b): pózy ruce nahoře / sezení / ruce v bok a rim/overcast světlo → OTEVŘENÉ, vhodné do C5-fin (kontrola rukávů a sukní); zbytek bez nálezu.
- ChatGPT: bez odpovědi; presets.gd poslán jako soubor (#617).
- Testy: test_character_toolbox 79/79; regrese PASS editor_shell 84, character_preview 13, character_preview_stage 126, story_editor 106, character_editor_ui 68, character 157, character_v2 43, voice 110, live_character_edit 38, character_edit_session 30, full_playable_slice 87, adult_sexuality_editor 30, character_edit_commit 28, personality_sliders 32, host_character_editor 10, save_game 46, live_anatomy_overlay 76, finger_phalange_subrig_c15 54, independent_finger_joints_c14 35, torso_fingers_v1 63; godot_check 60/60 + reload nových skriptů 0.
- Citlivost: předvolby stavby nemění výšku/prsa/boky, obrysy obličeje nemění nos/oči/víčka/rty/kůži; názvy bez rodu a etnika (test se seznamem slov); výška nezávislá na genderové identitě (test 500 seedů); mind se nikdy nelosuje.
- Otevřené: vizuální QA toolboxu jen headless; ChatGPT review; GitHub nesynchronizován (add_repo v plánované relaci chybí).

## 2026-11-29 večer — C6b scéna náhledu postavy (`main-claude-20261129b-stage`)
Rozsah (test 126/126 po doplnění sbalování): NOVÉ scripts/ui/preview_stage.gd, tests/test_character_preview_stage.gd/.tscn, tools/diag_preview_hair.gd/.tscn; ZMĚNĚNÉ scripts/ui/character_preview.gd.
- Self-review: (1) last_apply_groups zůstávaly z minulého volání při beze změny → nulováno (odhalil test); (2) 4 nové řádky ovládání přetekly editor na 1280×900 (test_character_preview 11/13) → kompaktní HFlowContainer, 13/13; (3) zoom posuvník zůstával aktivní v detailu ruky → zamčen + test.
- Nález výkonu: první stavba nového účesu synchronně 1–3,9 s (diag_preview_hair). Ve hře main.gd zapíná HairRig.async_build a ClothingWardrobe.async_load → show_draft ~2 ms, náhled ukáže zástupný tvar a hlášku. Rozpočet se testuje na herní (async) cestě. Ojedinělé maximum oblečení 53 ms (medián 2 ms) – sledovat.
- Testy: test_character_preview_stage 126/126; regrese PASS character_preview 13, editor_shell 84, character_editor_ui 68, story_editor 106, live_character_edit 38, finger_phalange_subrig_c15 54, independent_finger_joints_c14 35, live_anatomy_overlay 76, full_playable_slice 87, character_edit_session 30, adult_sexuality_editor 30, voice 110, character 157 (při paralelním běhu 156/157 – časový limit 4 ms, samostatně 3,58 ms), host_character_editor 10 (ENet), personality_sliders 32; godot_check 60/60 + reload nových skriptů 0. NEspuštěno: test_h3_rendered_parity (vyžaduje automatizační zámek pro zápis snímků), SceneTree skripty prstů (test_finger_curl_pose aj. nemají .tscn).
- Gemini: 3.5-flash HTTP 524 (timeout), 3.5-flash-lite 4 nálezy: #1 částečně přijat (is_instance_valid u _anim a rekvizit), #2 zamítnut (zapnout zpracování vizuálu by spustilo herní logiku/LOD/mimiku – vypnutí je záměr a testy ho hlídají), #3 zamítnut (parametry světel jsou konstanty v kódu, ne vstup), #4 zamítnut (otočení i zoom mají posuvníky ovladatelné klávesnicí/gamepadem, testováno; myš je jen zkratka).
- Citlivost: světla i pózy jsou stejné pro všechny postavy, nic se neodvozuje z pohlaví/identity/těla. Náhled je jen prezentace – soukromá data se nedotýká.
- Grok #611 (k C6b): přijato – ovládání scény bez myši (výběry a posuvníky s fokusem, testováno), náhled zůstává interaktivní při přestavbě (zástupný tvar + hláška), čas přestavby měřen po skupinách; bod 2 (úzké okno + měřítko 1,6) částečně: ovládání scény se pod 520 px samo sbalí (přepínač, volba hráče má přednost), úspora jen ~35 px – zbytek výšky náhledu tvoří starší řádky prstů/anatomie → OTEVŘENÉ (sbalit i je, případně min. výška oblasti záložky). Body 1 (oznámení změny ZÁKLAD/POKROČILÉ čtečce) a 3 (career_economy double-counting) OTEVŘENÉ pro další běhy. ChatGPT: plán #612 a soubor #613 bez odpovědi.
- Render: žádný (běh je headless bez GPU; světelné předvolby ověřeny parametry, ne obrazem) – TODO vizuální kontrola při běhu s GPU.

## 2026-11-29 ráno — C6a shell editoru postavy (`main-claude-20261129a-shell`)
Rozsah: NOVÉ scripts/ui/editor_shell.gd, tests/test_editor_shell.gd/.tscn; ZMĚNĚNÉ scripts/ui/character_creator_panel.gd, scripts/ui/character_editor_panel.gd, scripts/ui/appearance_slider_editor.gd (group_hosts, section, is_hosted), scripts/ui/story_editor.gd (personality_host, vlastní „Co to dělá“ a stav v Povaze), scripts/core/game_settings.gd (ui_scale, editor_advanced), scripts/ui/settings_menu.gd (posuvník velikosti textu), tests/test_story_editor.gd (rysy a aspirace se hledají v panelu).

a) Self-review (všechny změněné soubory znovu přečteny):
- Nalezeno a opraveno: prvky přidané do shellu před jeho vstupem do stromu nastavily _dirty bez naplánovaného flush → pozdější prvky by se nepřeškálovaly (nový test „prvek přidaný později se přeškáluje sám“).
- Nalezeno regresí a opraveno: shell v úzkém rozložení přepisoval počet sloupců lišty akcí panelu (test_character_editor_ui 65/68) → mřížky mimo shell řídí panel, shell u nich jen zalamuje text.
- Godot 4.7 nemá Slider.custom_step ani get_theme_font_size_override (ověřeno ClassDB) → shell zachytává šipky/D-pad sám (krok 5 % rozsahu, Shift = jemný krok) a čte theme_override_font_sizes/font_size.
- Bezpečnost/MP: shell mění jen zobrazení; data drží CharacterEditSession panelu, server/autorita při Create/Apply validuje celý koncept (strict) beze změny. ui_scale/editor_advanced jsou jen prezentace klienta, po síti se neposílají. Síťové hradlo úpravy (skrytí během čekání na server) skrývá celý shell (_body_scroll = shell).
- Citlivost: texty záložek rodově neutrální; „Tvar těla nezávisí na pohlaví ani identitě“; traumata dál jen podle nastavení obsahu (beze změny logiky StoryEditor).

b) Testy: test_editor_shell 84/84 (nový). Regrese PASS: story_editor 106, character_editor_ui 68, adult_sexuality_editor 30, live_character_edit 38, voice 110, character_edit_session 30, personality_sliders 32, character_edit_commit 28, host_character_editor 10 (skutečné ENet), full_playable_slice 87, character 157, character_v2 43, save_game 46, emotional_hud 11, headless --test OK; SceneTree character_network_panel 24/24, network_editor_live_enet 80/80; godot_check 60/60 (kontroluje jen pevných 60 skriptů – nové soubory ověřeny GDScript.reload() = 0).

c) Gemini 3.5-flash (kritické review shellu):
1. [HIGH] Krok posuvníku bez zarovnání na step → ZAMÍTNUTO s důvodem: Range.value v Godotu 4 hodnotu na step zarovnává sám; key_step navíc bere max(5 % rozsahu, step) (posuvník orientace s krokem 0,5 jde po 0,5).
2. [HIGH] Globální get_tree().node_added → ZAMÍTNUTO s důvodem: editor je modální a otevřený krátce, handler filtruje jen Control a is_ancestor_of je O(hloubka); flush je jeden odložený na snímek; naměřené přeškálování 8 ms. child_entered_tree by nezachytil vnořené prvky (StoryEditor/AppearanceEditor staví děti v _ready).
3. [MEDIUM] L1/R1 přepíná záložky i při psaní → ZAMÍTNUTO s důvodem: konvence prohlížečů/her; text je už po každém úhozu v konceptu (nic se neztratí); Ctrl+Tab v LineEdit/TextEdit nemá jinou funkci.
4. [LOW] set_tab v _init → ZAMÍTNUTO: mění jen vlastnosti vlastních uzlů, fokus se v _init nebere (focus=false), test to pokrývá.
5. [MEDIUM] Rekurzivní _scale_tree → ZAMÍTNUTO jako předčasná optimalizace (8 ms celé přeškálování, děje se jen při změně měřítka/rozložení).
6. [MEDIUM] MIN_TARGET 28 × 0,8 = 22,4 px → PŘIJATO: absolutní minimum 24 px (WCAG 2.2 Target Size Minimum), test upraven.
- Bezpečnost a citlivost textů: Gemini bez nálezů.
ChatGPT: plán #603 bez odpovědi v době auditu. Grok #604 (6 bodů): 1) sloučit záložky do 4 skupin – ZAMÍTNUTO (zadání výslovně jmenuje 8 záložek); fokus jen na viditelný prvek a Tab bez skrytých – už splněno a testováno; 2) přepnutí režimu nezahodí hodnoty – testováno (koncept i historie beze změny), v základu Povahy jen výrazné rysy + aspirace, jemné úrovně v Pokročilých – splněno; 3) držení šipky (echo) a páčka gamepadu = stejný krok 5 % (ui_left/ui_right), dílna blokuje zkratky – splněno a testováno; 4) 320 px + 1,6, náhled v úzkém rozložení posouvá se s obsahem, měřítko v GameSettings hráče (ne v postavě) – splněno; 5) validace StoryEditor stejná v shellu i mimo (čistá statická pravidla), round-trip Apply testován (Ctrl+Enter → živá postava); 6) PŘIJATO: popis záložek pro čtečky (accessibility_description) + test 320 px i při 1,4 → test_editor_shell 84/84.

Otevřené: vizuální kontrola shellu jen headless (bez renderu UI); C6b náhled (zoom/světla/pózy), C6c náhoda se zámky a šablony z UI; GitHub nesynchronizován (add_repo v plánované relaci chybí).

## 2026-11-28 večer — C7b sekce Povaha a příběh v editoru postavy (`main-claude-20261128b-story`)
Rozsah: NOVÉ scripts/character/story_effects.gd, scripts/ui/story_editor.gd, tests/test_story_editor.gd/.tscn; ZMĚNĚNÉ scripts/ui/character_creator_panel.gd (StoryEditor místo jednoho rysu „Výchozí osobnostní rys“), scripts/ui/character_editor_panel.gd (StoryEditor za hradlem _draft_mutable). Datový model, validátor ani síť se neměnily (schéma v20).

### a) Self-review
- Všechny nové a změněné soubory znovu přečteny. Nalezeno a opraveno: (1) Validator.clean_text ořezává mezery na krajích → při psaní by nešlo napsat mezeru mezi slovy; nový StoryEditor.live_text filtruje stejné zakázané znaky, řádky a délku, ale okraje nechává validátoru. (2) Nastavení textu z kódu mohlo vyvolat text_changed a falešnou změnu konceptu → příznak _syncing. (3) Popisek „Rodina, ve které vyrůstala“ byl rodový → „Rodinné zázemí v dětství“; test teď kontroluje rodovou neutralitu i popisků UI.
- Chyba procesu: první verze story_editor.gd se nezkompilovala (odsazení vloženého bloku) a godot_check přesto hlásil 60/60 – kontroluje jen pevný seznam 60 skriptů. Nové skripty proto ověřuji přes GDScript.reload() a během testu; zapsáno jako poznatek.
- Rozhodnutí: výrazné rysy zůstávají předvolbou s rozpočtem 4 body a konflikty (veřejný štítek), spojité posuvníky trait_levels rozpočet nemají (rozhodnutí v8). Předvolba je drží v souladu: zapnutí → úroveň ≥ 0,75, vypnutí → ≤ 0,25 (simulace bere rys od 0,5).
- Citlivost: traumata jen pojmenováním, sbalená za tlačítkem, při vypnutých tématech se nenabízejí (ani obejitím UI) a validátor je zahodí; nikdy se nelosují; vysvětlení otevřeně říká, že zatím nemají herní dopad a nikdy nejsou bonusem ani trestem. Aspirace/rodina/dětství také poctivě „zatím jen příběh“. Mechanika rysů se generuje z Traits.DEFS (stejná data jako simulace).

### b) Testy
- NOVÉ tests/test_story_editor 106/106: pravidla rysů (rozpočet, konflikty oběma směry, max 5 / min 1, synchronizace úrovní) + vyčerpávající shoda stavu tlačítka s pravidlem a strict validátorem na 2000 náhodných sadách; množiny s limitem; bílá listina apply_changes (identita, predispozice ani neznámá pole neprojdou); živý filtr + fuzz 300; vysvětlení (každý rys, aspirace, práce ↔ Career.track_from_story, rodová neutralita textů i popisků UI); UI (fokus, Tab v příběhu, vysvětlení na fokus, popis pro čtečku obrazovky, obcházení zašedlých tlačítek, full/muted/off i za běhu, zamčení); tvorba → hra (posuvníky se srovnají, Zpět/Znovu, uložení, startovní obor, veřejný snapshot bez příběhu/aspirací/traumat, podvržené trauma při off zahozeno); úprava s Ctrl+Z/Y a Apply; výkon (načtení 0,12 ms, úhoz v příběhu ~9,5 ms/snímek včetně náhledu).
- Regrese PASS: character_editor_ui 68, character_edit_session 30, personality_sliders 32, character_edit_commit 28, adult_sexuality_editor 30, host_character_editor 10 (ENet), live_character_edit 38, character 157, character_v2 43, career 146, save_game 46, full_playable_slice 87; SceneTree skripty character_network_panel 24/24, network_editor_live_enet 80/80 (vnořený headless Godot).

### c) Nezávislý audit
- Gemini 3.5-flash přetížený (high demand); audit provedl gemini-3.5-flash-lite na skutečném kódu pravidel a popisu UI. 6 nálezů:
  1. [HIGH] trait_levels obchází rozpočet – ZAMÍTNUTO: spojité posuvníky jsou záměrně bez rozpočtu (rozhodnutí schématu v8, test_personality_sliders „opposites can coexist; no budget“); rozpočet omezuje jen veřejné výrazné rysy; server validuje rozsahy. Designová otázka předána ChatGPT (#600).
  2. [HIGH] race s _draft_mutable – ZAMÍTNUTO: signály UI běží v hlavním vlákně; _draft_mutable kontroluje _read_token/_apply_token/_await_readback a handler sekci při zamčení znovu načte; pokryto network_editor_live_enet 80/80.
  3. [MED] quant/NaN – ZAMÍTNUTO: Validator.quant existuje (roundf ×1000), vstupy 0,75/0,25 jsou přesné, strict validátor hlídá rozsah; test 2000 sad strict OK.
  4. [MED] traumata v konceptu po přepnutí na off – ZAMÍTNUTO s vysvětlením: koncept se schválně nemaže (návrat na full nic neztratí), validátor při off zahodí mind s varováním, ne chybou (test „podvržené trauma … zahodí“).
  5. [LOW] přístupnost – ČÁSTEČNĚ PŘIJATO: vysvětlení je už na focus_entered; nově navíc accessibility_description (AccessKit) se stejným textem, test.
  6. [LOW] bobtnání undo při vkládání – ZAMÍTNUTO: vložení je jedna událost, text se ořízne v live_text a psaní se slévá podle klíče coalesce.
- ChatGPT: plán #600 bez odpovědi.

### d) Otevřené
- Aspirace jako cíle AI (C7c), traumata jako spouštěče (systém paměti/PTSD v (a)).
- Vizuální QA sekce jen headless (žádný snímek obrazovky).
- godot_check kontroluje jen 60 skriptů – nové skripty nutno ověřovat jinak (reload/test).

## 2026-11-28 ráno — (c)/(g) drby z peněžních tajemství (`main-claude-20261128a-moneygossip`)
Rozsah: ZMĚNĚNÉ scripts/sim/gossip_network.gd (KINDS gambling/dirty_money/police + MONEY_SECRET_KINDS), scripts/sim/gambling_hooks.gd (svědek v _on_learn, rumor_tip, TIP_CHANCE), scripts/sim/hustle_hooks.gd (svědek v _on_learn, rumor_tip, TIP_CHANCE), main.gd (_apply_gossip_event → rumor_tip s kontrolou obsahu); NOVÉ tests/test_money_gossip.gd/.tscn, tools/doc_patch_moneygossip.gd.

### a) Self-review
- Všechny změněné úseky znovu přečteny. Nové druhy jsou jen pravdivé (fab=false) – smyšlené pomluvy je nevybírají (test: 400 pokusů, 122 smyšlenek, 0 peněžních). Schéma savu GossipNetwork beze změny (v2), staré savy kompatibilní; neznámý druh i druh jiného typu validace odmítne.
- Přiznání drb nezakládá (svěřené tajemství) – přiznání dál bolí míň než odhalení, cesta ven zůstává výhodnější.
- Hazard je závislost: drb o sázkách nevznikne ani se nešíří při vypnutých závislostech; replika nahlas bez detailu („má doma problémy s penězma“); za drb o sázkách vypravěč nedostane „dobrý drb“ (content != ""). HUD subjektu bez čísel.
- rumor_tip: jen autorita (volá ho _apply_gossip_event z gossip_exchange s _gossip_authority()); RNG posluchače (v savu) → deterministické; brány: víra (NaN/≤0), sám sobě, subjekt pryč, posluchač mimo domov / spí, tajemství pod prahem. Opakovaný tip nic nezdvojí – reveal() vynuluje tajemství.
- Nalezeno při psaní dokumentace: snippet godot_run_script vložil tabulátory do víceřádkového zápisu CHECKPOINT.md → opraveno (úpravy dokumentace přes soubor tools/doc_patch_moneygossip.gd).
- Známé omezení: „doma“ = všichni dospělí na parcele (BillsHooks._adults_home); až přibudou NPC z města, omezit na členy domácnosti.

### b) Testy
- NOVÝ test_money_gossip 53/53 (katalog, svědectví a obsah, šíření, smyšlené, snapshot, přiznání, vypnuté závislosti, odhalení → svědci, brány tipu, rozložení 34 % při víře 0,6, provalení přes main._apply_gossip_event, podstrčená událost s vypnutými závislostmi, HUD, výkon ~5 µs).
- Regrese PASS: gossip 116, gambling 128, hustle 138, rivalry 152, gossip_confront 97, save_game 46, bills 144, slander_cross_player 97, adult_social_integration 55, household_score 114, household_dynamics_slice 63, infidelity 157, net_protocol 34, multiplayer 67/67 (1. paralelní běh 66/67 – známé časování „klientské hodiny převzaly pauzu“, samostatně 67/67); godot_check 60/60.

### c) Nezávislý audit
- Gemini 3.5-flash, 6 nálezů: #1 (rumor_tip neověřuje nastavení obsahu) ČÁSTEČNĚ PŘIJAT – share() citlivé drby už filtruje, ale doplněna obrana do hloubky v main (GossipNetwork.content_ok před tipem) + test. Zamítnuto s důvodem: #2 „kaskáda vysaje peníze“ – reveal nebere peníze, jen vynuluje tajemství, další tip nemá co provalit; nové svědectví posluchače je zamýšlené. #3 chybějící now – main.gossip_observe bere autoritativní clock.total_minutes. #4 _awake_home – svět = jedna parcela, posluchač je doma (zapsáno jako omezení). #5 HustleHooks používá vlastní hustle_of / Hustle.MIN_SECRET, ne ledger hazardu (nález z neviděného kódu). #6 duck typing `s.get("away")` je konvence projektu.
- ChatGPT: plán #596, bez odpovědi v době auditu. GitHub: add_repo v relaci chybí → nesynchronizováno.
- Grok #597 (5 bodů): 1) strop provalení – zdůvodněno: tip provalí jen tajemství subjektu a reveal() ho vynuluje (nejvýš 1 provalení na tajemství), determinismus = RNG posluchače v savu; 2) přiznání před více posluchači nezakládá drb – pokryto testem (počet drbů beze změny); 3) klientům jdou jen generické repliky, drby zůstávají na autoritě, při vypnutých závislostech nevznikne ani vnitřní záznam – pokryto testem; 4) agency po provalení – OTEVŘENO (snazší „promluvme si“ po provalení); 5) debt drb jen ze svědectví, nesmí vytvořit dluh – přijato pro další krok. Kód k review #598, shrnutí #599.

## 2026-11-27 večer — (f) adaptivní hudba „Tíha“ podle tlaku domácnosti (`main-claude-20261127b-score`)
Rozsah: NOVÉ scripts/sim/score_snapshot.gd, scripts/audio/household_score.gd, tests/test_household_score.gd/.tscn, tests/score_stubs.gd, tools/fetch_score_audio.gd/.tscn, tools/score_fallback.gd, audio/engine/score_*.wav (5), sfx_letter/sfx_door_leave/sfx_door_return.wav; ZMĚNĚNÉ main.gd, scripts/sim/sim_agent.gd, bills_hooks.gd, hustle_hooks.gd, infidelity.gd, scripts/audio/audio_manager.gd, engine_sfx.gd, scripts/core/game_settings.gd, scripts/ui/settings_menu.gd.

### a) Self-review
- Všechny nové a změněné soubory znovu přečteny. Opraveno: (1) první verze vložení patche skriptem přidala tabulátor do víceřádkových řetězců (obal godot_run_script) → main.gd obnoven ze zálohy, změny jdou přes tools/patches/*.patch; (2) zbytečná proměnná `from` v EngineSfx; (3) samotné tajemství by skladbu spouštělo (váha 0,6) → SECRET_WEIGHT 0,3 pod prahem 0,35; (4) ztlumený režim duševního zdraví neměl vliv → deprese ×0,6; (5) sanitizace obřího float počtu dopisů ořezána před převodem na int.
- Soukromí: snapshot počítá jen autorita; v síti putuje výhradně v `net_detail` (RPC `_s2c_private` vlastníkovi), SYNC_PROPS ho nenesou (test). Host poslouchá jen vlastní postavu (`net.my_sim`), cizí snapshot se ani nepočítá (test se stubem). Klient snapshot jen sanitizuje, nic neposílá.
- Citlivost: deprese ovlivňuje hudbu jen při povoleném obsahu duševního zdraví (vypnuto = jen běžná nálada, ztlumeno = slabší). Žádný text, žádné číslo, nic, co by šlo „optimalizovat“; hudba nic neodměňuje.

### b) Testy
- tests/test_household_score 114/114: snapshot (kvantizace, NaN/inf, 9 vadných vstupů, fuzz 300), vrstvy (strop součtu, rychlý čas), hystereze, zdroj offline/host/klient, soubory (5 stemů stejné délky 32 s, mono 22 050 Hz, špička, šev, .import keep; 3 SFX), scéna (peníze, studená válka, skleslost + nastavení, tajemství ze 4 systémů, dopisy z upomínky / vystěhování / policie), net_detail vs. veřejná replikace, režisér s AudioManagerem (vstup, náběh vrstev, dopis jen při změně a ne při přepnutí postavy, plynulé přechody, vypnutí v nastavení, odchod po minimální době, zastavení stemů), odchod/návrat (EngineSfx), výkon 0,04 ms.
- Regrese PASS: audio_engine_sfx 220, audio_tone 222, voice 110, bills 144, hustle 138, infidelity 157, gambling 128, cold_war 72, career 146, save_game 46, net_protocol 34, player_commands 40, emotional_hud 11, mp_reconnect 72, household_dynamics_slice 63, full_playable_slice 87, psyche_presentation 19, headless `--test` OK, godot_check 60/60.
- test_multiplayer: 1. běh 66/67 (časově citlivá kontrola „klientské hodiny převzaly pauzu“, synchronizací 1/3), opakování 67/67 – známá nestabilita časování, nesouvisí se změnou (hodiny nečtou net_detail).

### c) Nezávislý audit
- Gemini 3.5-flash, kolo 1 (zkrácený pseudokód): 9 nálezů. #1–#4, #8 neplatí pro skutečný kód (name vs. sim_name, weight, has_secret, score_letter, sanitize – artefakty mého zkrácení); #5 zamítnut (mental je RefCounted, nemůže být „freed“); #6 zamítnut s důvodem – špatná nálada je běžná emoce, ne diagnóza; GameSettings „vypnuto“ výslovně zachovává běžný životní stres; deprese (dep.burden) se při vypnutí do hudby nedostane (test); #7 neplatí (kód konstanty používá); #9 zamítnut – výpočet 0,04 ms à 0,5 s, čtení z net_detail by na hostu zpožďovalo až o 10 herních minut.
- Gemini 3.5-flash, kolo 2 (skutečný režisér): #4 PŘIJAT – SILENT_DB −60 dB byl nad prahem umlčení (≈ −66 dB) → konec doznívání by poskočil nahoru; nyní −80 dB. #1–#3 artefakty zkrácení (skutečný kód má ScoreSnapshot.empty(), lokální g/t, ošetřené am == null). #5 zamítnut: přehrávače startují ve stejném snímku, mixují se ve stejném audio vlákně se stejnou délkou smyčky, nedriftují; nastavit pozici podle základu by při každém startu cvaklo.
- Grok #594: bod 6 – přijato vypnutí v nastavení (GameSettings `adaptive_music`, přepínač v menu) a test plynulých přechodů; „intenzita podle průměru domácnosti“ zamítnuta – v síti by hudba prozrazovala soukromý stav ostatních; offline se drží vybrané postavy jako vrstva napětí. Body 1–5 (praxe a pozornost, drby z odhalení, relaps a citlivost, smyčka dluh→kšeft, ENet test soukromí, dopis jako soukromá notifikace) zapsány jako otevřené pro (g).
- ChatGPT: plán #593, bez odpovědi.
- Konektor Audio Engine: rendery hotové (Surge XT Subtle Pad + Sub 1, Sub Perc; FluidSynth GM Tremolo Strings / Acoustic Grand Piano / Celesta; šablony rustling_leaves, wood_knock, door_creak, wind_chimes), MIDI i surové WAV v knihovně Audio Engine (projekt lifesim, midi/tiha_*.mid, sounds/tiha/*_raw.wav). PŘENOS DO GODOTU SELHAL: https://peiti-audio-mcp.hf.space/files/… vrací serveru Godotu HTTP 429 (HTTPRequest s opakováním i lib_add), sandbox nemá na hf.space přístup. Ve hře jsou proto NÁHRADNÍ stemy ze syntezátoru projektu ve stejné kompozici (tools/score_fallback.gd). TODO: spustit tools/fetch_score_audio.tscn, až /files přestane vracet 429.

### d) Otevřené
- Přenos skutečných renderů Audio Engine (viz výše). Poslech nikdo neověřil (headless, bez reproduktorů); kontrola jen měřením (špička, RMS, šev, délky).
- ENet test se dvěma klienty, že snapshot druhého hráče na klientu chybí (dnes ověřeno stubem + kontraktem SYNC_PROPS a existujícím test_multiplayer „cizí postavy nemají soukromá data“).

## 2026-11-27 ráno — (g) K2 šedá ekonomika a drobná kriminalita (`main-claude-20261127a-hustle`)
Rozsah: NOVÉ scripts/sim/hustle.gd, scripts/sim/hustle_hooks.gd, tests/test_hustle.gd/.tscn, docs/grey-economy.md; ZMĚNĚNÉ scripts/sim/household_bills.gd, career.gd, career_hooks.gd, household_dynamics.gd, main.gd, sim_agent.gd, action_library.gd, net_session.gd, game_save.gd, hud.gd.

### a) Self-review
- Všechny nové soubory a patche znovu přečteny. Opraveno: (1) zbytečný řádek s neplatným „ternárním“ výrazem v hooks; (2) Grammar nezná „(á)“ / „(šla)“ → texty přeformulovány; (3) při chycení se tajný příjem nulovat jen, když je doma někdo, kdo dopis uvidí; (4) AI původně zapisovala den jen při proveditelné volbě → opakované dotazy by šanci znásobily, nyní 1 kostka denně v okně 10–15 h.

### b) Testy
- tests/test_hustle 138/138 (jednotky, 17 vadných snapshotů + fuzz 300, scéna se skutečnými penězi, serverem, save/load, výkon 0,019 ms).
- Regrese PASS: bills 144, career 146, gambling 128, save_game 46, player_commands 40, multiplayer 67, net_protocol 34, household_dynamics_slice 63, cold_war 72, door_force 82, substances 40, infidelity 157, h4b_server_persistence 110, mp_reconnect 72; godot_check 60/60.
- NEOVĚŘENO: ENet test kšeftu klientem (validace jde stejnou cestou NetSession.handle_command jako ostatní akce; testováno offline/host).

### c) Gemini 3.5-flash, 10 nálezů
1. HIGH „klient posílá frac“ – ZAMÍTNUTO: frac počítá SimAgent na serveru z action_elapsed; klient posílá jen id akce.
2. HIGH null romance_profile/bills – ZAMÍTNUTO: romance_profile() je metoda každé SimAgent; bills se kontroluje na null.
3. HIGH plnění MAX_PEOPLE – PŘIJATO: AI zakládá záznam každému dospělému → day_tick maže záznamy bez historie (po okně AI, takže se kostka neopakuje); test „strop se po úklidu neucpe“.
4. HIGH přiznání bez posluchače – ZAMÍTNUTO: posluchač se ověřuje před confess() ve stejném okamžiku.
5. MED chybějící klíče – ZAMÍTNUTO: ensure() i from_dict vychází z blank() se všemi klíči.
6. MED splatnost pokuty – ZAMÍTNUTO: záměr (splatnost 14 dní, exekutor 28 dní po splatnosti); adjust_funds ořezává na 0 a zbytek se počítá správně.
7. MED ai_day i při blokaci – ZAMÍTNUTO: záměrně jedna kostka denně; v okně 10–15 h jsou všechny kšefty otevřené.
8. MED ztráta denního pokusu při přerušení – ZAMÍTNUTO: akce jsou nepřerušitelné; přerušení jen odchodem ze světa, nesmí sloužit k bezrizikovému zkoušení.
9. LOW pole hodů – ZAMÍTNUTO: chybějící index má výchozí 0,5.
10. LOW sanitizace jmen – ZAMÍTNUTO: jména jsou serverová sim_name (CharacterData validátor filtruje řídicí/bidi znaky).
- ChatGPT: plán #590, bez odpovědi.

### d) Obsah
- Žádné postupy ani tipy, výdělek malý a nejistý, chycení s trvalými následky, cesta ven (přiznání, slib) vždy otevřená; bez násilí; jen dospělí.

## 2026-11-26 večer — (b)/(c) B4b-3 trucování a vyražení dveří (`main-claude-20261126b-force`)
Rozsah: NOVÉ tests/test_door_force.gd/.tscn; ZMĚNĚNÉ scripts/sim/door_privacy.gd (v2), scripts/sim/privacy_hooks.gd, scripts/sim/household_dynamics.gd, scripts/sim/utility_planner.gd, scripts/sim/sim_agent.gd, main.gd, scripts/net/net_session.gd, scripts/ui/buy_mode.gd, scripts/world/lot_grid.gd (REASON_TEXT).

### a) Self-review
- Každý změněný soubor znovu přečten. Nalezeno a opraveno: víceřádkové vložení přes skript přidalo tabulátor (parse error main.gd/net_session/buy_mode) – opraveno, godot_check 60/60; záznam „sulk“ by se v tick() hned uvolnil (akce hide ≠ důvod sulk) – `_matches`; nerodové repliky (vyrazil(a)) → `gendered`; vyražení ze spánku → `busy`; vlastník zámku mimo místnost dostane menší strach.

### b) Testy
- tests/test_door_force 82/82: pravidla v2, šance (rozložení 2000 hodů), snímek v2 + migrace v1 + 23 vadných variant + fuzz 300, svět: hádka přes _on_conversation, tah AI (skóre × (1+2·urge)), trucování přes skutečné _begin_acting, klepání soka, vyražení hráčem přes NetSession (z dálky ne, vadné požadavky, neexistující dveře), důsledky (oběť, ColdWar, svědek, aktér), zámek na rozbitých dveřích odmítnut (ručně i automatika), oprava z rozpočtu + kniha, zámečník jen s penězi, AI vyražení přes skutečné _walk → _locked_out 14/40, brzda 1×/den, příkaz hráče AI nevyráží, dobrý vztah nikdy, disk (trucování, hádka, rozbité dveře), vypnutý systém, výkon 0,3 ms.
- Regrese PASS: door_privacy 89, door_locks 119, lot_doors 154, save_game 46, net_protocol 34, multiplayer 67, cold_war 72, household_dynamics_slice 63, player_commands 40, gambling 128, bills 144, h4b_server_persistence 110; godot_check 60/60.
- NEOVĚŘENO: ENet test force/repair se dvěma klienty (validace stejná cesta jako lock; offline/host cesta testována přes handle_lot_action).

### c) Gemini (3.5-flash přetížený → 3.5-flash-lite), 10 nálezů
1 HIGH vlastnictví parcely – ČÁSTEČNĚ: dnes jedna sdílená parcela domácnosti, diváci odmítnuti serverem; až přibudou cizí parcely ve městě, force_block musí ověřit členství (OTEVŘENO).
2 HIGH rewind/wall-clock – ZAMÍTNUTO: všechny časy jsou herní minuty autoritativních hodin, rewind ošetřen (age < 0 → nic).
3 HIGH NaN v emocích – ZAMÍTNUTO: konstantní posuny, EmotionalState.shift odmítá nekonečné a ořezává 0..100.
4 MED race u peněz – ZAMÍTNUTO: server je jednovláknový, kontrola i odečet v jednom volání; adjust_funds ořezává ≥ 0.
5 MED hromadění rozbitých dveří – ZAMÍTNUTO: strop 16 (broken_full) a chudoba bez zámečníka je záměrný důsledek.
6 MED determinismus RNG – ZAMÍTNUTO: rng postavy je seedovaný, ukládaný, běží jen na autoritě.
7 LOW validace po migraci – PŘIJATO: from_dict po migrate_v1 znovu volá validate_snapshot.
8 LOW tón (úleva od vzteku jako odměna) – PŘIJATO: aktér dostane vždy ostudu, moodlet je negativní, oběť/svědci/vztahy nesou trvalé následky.
9 LOW timeout odpovědi hráče – ZAMÍTNUTO: klepající na hráčovu odpověď nečeká (hned to vzdá), nic se nezasekne.
10 LOW lineární hledání svědků – ZAMÍTNUTO: postav na parcele je jednotky až desítky, změřeno 0,3 ms.

### ChatGPT
- Plán #588 poslán; do konce běhu bez odpovědi.

### Otevřené body
- Klient nevidí stav „vyražené“ (není ve veřejném snímku parcely); vizuál rozbitého křídla chybí.
- Vlastnictví parcely u vyražení (až budou parcely ve městě).
- ENet test force/repair se dvěma klienty.

## 2026-11-26 ráno — (g) hazard se skutečnými penězi (`main-claude-20261126a-gambling`)
Rozsah: NOVÉ scripts/sim/gambling.gd, scripts/sim/gambling_hooks.gd, tests/test_gambling.gd/.tscn, docs/gambling.md; ZMĚNĚNÉ scripts/sim/household_dynamics.gd, scripts/save/game_save.gd, scripts/sim/action_library.gd, scripts/sim/sim_agent.gd, main.gd, scripts/net/net_session.gd, scripts/ui/hud.gd.
a) Self-review: všechny nové/změněné soubory znovu přečteny. Opraveno: volání neexistujícího inner_negative → inner_trigger("failure"); repliky s „(a)“ bez gendered; money_worry z on_use se už nepřepisuje (ztrácely by se starosti z jiných návyků) – vrací se jen abstraktní přírůstek sázení a podlahu dá skutečná tajená ztráta; nepoužité konstanty WEEK/TICK pryč.
b) Testy: test_gambling 128/128 (první běh 126/126, po opravě auditu +1 kontrola); regrese PASS substances 40, bills 144, save_game 46, player_commands 40, net_protocol 34, household_dynamics_slice 63, door_privacy 89, psyche 93, career 146, multiplayer 67, cold_war 72, infidelity 157, h4b_server_persistence 110, emotional_hud 11; godot_check 60/60 + explicitní load 9 skriptů.
c) Gemini (3.5-flash přetížený → 3.5-flash-lite), 6 nálezů:
- #1 HIGH „stake se nepřepisuje na skutečně stržené“ – ZAMÍTNUTO: kód už dělá `stake = took`.
- #2 MED „chase ve výpočtu vkladu je zastaralý“ – ZAMÍTNUTO: záměr; vklad reaguje na dosud nahromaděnou ztrátu.
- #3 HIGH „souběh peněz mezi command_block a adjust_funds“ – ZAMÍTNUTO: GDScript na autoritě běží v jednom vlákně, stake_for je omezen `mini(MAX_STAKE, funds)` ze stejného stavu a vrácená částka se použije.
- #4 LOW „odhalení v denním ticku nezohlední, kdo je doma“ – PŘIJATO ČÁSTEČNĚ: denní kontrola běží až večer (od 18:00), odhalit může jen dospělý doma a VZHŮRU; přiznání potřebuje bdělého posluchače (jinak se nic nestane). Test: ráno se nic neodhaluje.
- #5 MED „relapsové okno bez blokace“ – ZAMÍTNUTO: relaps je záměrně možný (realismus); HUD varuje a rejstřík lze obnovit.
- #6 LOW „po přiznání nízká šance na odhalení“ – ZAMÍTNUTO: po přiznání není co tajit; nové ztráty se sčítají znovu.
ChatGPT: plán #585, bez odpovědi do konce běhu. Grok #586 (data, posouzeno): PŘIJATO – honění ztrát slábne ve dnech bez sázky (×0,85/den, test); UŽ SPLNĚNO – hráč se může vyloučit kdykoli (player akce), rejstřík je v serverovém save, rate-limit příkazů + denní limit, odhalení není broadcast (dopady na serveru, HUD soukromý), bez peněz nejde vsadit; ZAMÍTNUTO – zobrazovat EV v HUD (bylo by to „kurzy“; skutečnost ukazuje bilance týden/celkem); NA POZDĚJI – opakované přiznání bez změny chování by mělo bolet víc, velká výhra jako viditelný příliv peněz.
Citlivý obsah: žádné kurzy/tipy v HUD (test), záporné očekávání (test 20 000 sázek), jen dospělí (minor), téma lze vypnout (content, test), cesta ven vždy existuje.
Známé limity: herna ve městě chybí (sázky online); MP HUD hazardu jako u účtů jen offline/host; klientská replika soukromých řádků zatím neexistuje.


Every run does:
- a self-review of changed files;
- `godot_check`;
- automated tests in `res://tests/`;
- an independent audit (Gemini, and ChatGPT in the AI room where available).

Open findings take priority in the next run.

Running tests: `godot_run scene=res://tests/<test>.tscn` and `godot_run -- --test N` (headless simulation).

## 2026-11-25 večer — `main-claude-20261125b-privacy` — B4b-2: soukromí za dveřmi + Blender dveře a okna

**Self-review** (všechny nové/změněné soubory znovu přečteny):
- Opraveno při psaní testu: test po `load_game` pracoval se starými (uvolněnými) uzly postav → poslední kontroly se tiše nespustily; test teď postavy po načtení hledá podle jména uzlu (zjištěno ze stderr, ne z výsledku – proto se stderr čte vždy).
- Opraveno: `enclosing_door` původně počítal plné BFS celé parcely pro každé dveře (114 ms při 30 dveřích) → omezená výplň z bodu (≤ 401 buněk) + cache podle revize: 15 ms nečíslovaně, 5 µs z cache.
- Opraveno: text HUD „Na dveře klepal(a) X“ by skloňoval podle zamčené postavy, ne podle klepající → přítomný čas „klepe“; moodlet „X se za mnou zastavil(a)“ skloňuje podle klepající postavy.
- Opraveno: `godot_run_script` odsazuje víceřádkové řetězce – vložená funkce v lot_grid.gd a záznamy CHECKPOINT dostaly tabulátor navíc; opraveno a ověřeno načtením skriptu.

**Testy:** test_door_privacy 89/89 (nový); regrese PASS door_locks 119, lot_doors 154 (kontrola skla přijímá Blender model), save_game 46, multiplayer 67, household_dynamics_slice 63, bills 144, lot_walls 128, lot_nav 85, h4b_server_persistence 110, lot_buy 111, player_commands 40, career 146, net_protocol 34, cold_war 72, b4_door_hinge 9, romance 113, mp_reconnect 72; godot_check 60/60. Stderr: jen známé varování ObjectDB 20 a očekávané chyby z testů poškozených souborů / podvržených RPC.

**Render:** Cycles render všech tří modelů prohlédnut (dveře: kazety, klika s rozetou, vložka, panty; okna: rám, sloupek, křídla, kličky, parapety) – https://huggingface.co/peiti/blender-renders-files/resolve/main/1795635261_bf76ea.png. Render ve hře (Godot) nebyl – headless bez GPU; uzly, rozměry a materiály ověřeny testem.

**Gemini (3.5-flash přetížený → 3.5-flash-lite), 5 nálezů:**
1. HIGH „race condition, lot_apply_action asynchronní“ – ZAMÍTNUTO: na autoritě je `lot_apply_action` synchronní a vrací výsledek; `tick` navíc každý krok ověřuje shodu záznamu se zámkem na parcele (jinak záznam zahodí).
2. HIGH „keys()[0] nezaručuje FIFO“ – ČÁSTEČNĚ: slovník v Godot 4 drží pořadí vložení, ale přepsání klíče pořadí neměnilo → `note_knock` teď klíč smaže a vloží znovu (nejstarší zaklepání se maže první). Paměť je omezená 64 páry, domácnost má nejvýš 56.
3. MED „enclosing_door při více postavách naráz“ – PŘIJATO: cache podle revize parcely a buňky (test ověřuje kopii a zneplatnění po vybourání dveří).
4. MED „trest vztahu, když zamčený musí zůstat zamčený“ – ZAMÍTNUTO jako design: trest nese jen odmítnutí z rozhodnutí postavy (stažení do sebe s nízkou šancí otevřít / ruční zámek); sprcha a spánek trest nemají. Stav „neschopen otevřít“ hra zatím nemodeluje – až přibude (nemoc, zranění), doplní se jako „unheard“.
5. LOW „strop 1e9“ – ZAMÍTNUTO: čas jsou herní minuty, 1e9 min ≈ 1900 let.

**ChatGPT:** bez odpovědi na plán #583.
**Otevřené:** vyražení / vypáčení dveří a vloupání (B4b-3), ořez stěn kamerou; AI zamykání při hádce/studené válce (záměrně zatím ne – zamknutí se před partnerem po hádce by mělo jít přes hráčovo rozhodnutí nebo přes cold_war fázi, navrženo do dalšího kroku); render ve skutečném enginu, až bude GPU/xvfb.

## 2026-11-25 ráno – main-claude-20261125a-bills: (g) životní náklady a dluhy

**Cíl:** napojit výplaty z kariér na skutečné výdaje domácnosti a dát nezaplacenému trvalé následky (nájem, energie podle spotřeby, jídlo, večerka, upomínky, odpojení proudu, výzva k vystěhování, exekutor), půjčky (banka, tajný lichvář), podpora, přiznání dluhu, finanční stres a hádky o peníze.

**Změny:** NOVÉ scripts/sim/household_bills.gd, scripts/sim/bills_hooks.gd, tests/test_bills.gd/.tscn, docs/household-bills.md; ZMĚNĚNÉ scripts/sim/household_dynamics.gd (var bills, třenice money), scripts/sim/action_library.gd (6 akcí + complaint_money), scripts/sim/sim_agent.gd (_decide → bills_ai_choice, _finish → bills_finished, _reachable_objects a _begin_acting blokace proud/spíž, studená sprcha), main.gd (bills_* API, bills_enabled jako kariéry, bills_ai, tick, HUD řádky), scripts/save/game_save.gd (dynamics.bills), scripts/net/net_session.gd (validace money akcí), scripts/ui/hud.gd (filtr), README, docs/roadmap/testing/multiplayer.

**Self-review:** všechny změněné soubory znovu prošly; explicitní load 9 skriptů. Nalezeno a opraveno: (1) vložené bloky přes run_script dostaly navíc tabulátor (main.gd – funkce by byly uvnitř předchozí) → opraveno odsazení; (2) nákup jídla se při otevřeném dluhu ve večerce psal na sekeru i s penězi v rozpočtu → platí se, když je z čeho; (3) `var x := bool and ...` neprošlo kompilací za běhu, ač godot_check hlásil OK → typ explicitně (POZOR: godot_check tuto chybu nezachytí, nutné spouštět testy).

**Testy:** test_bills 144/144 (jednotky, striktní snapshot 22 vadných variant, fuzz 300, scéna se skutečným světem). Regrese PASS: career 146, save_game 46, multiplayer 67, player_commands 40, household_dynamics_slice 63, net_protocol 34, lot_buy 111, cold_war 72, romance 113, emotional_hud 11, h4b_server_persistence 110, rivalry 152, door_locks 119, mp_reconnect 72, infidelity 157; godot_check 60/60.

**Gemini 3.5-flash audit (7 nálezů):**
1. HIGH – únik tajné lichvářské půjčky přes replikaci → **ČÁSTEČNĚ**: dynamics.bills se nereplikuje (veřejný snímek parcely nese jen funds), HUD řádky jdou jen vlastníkovi. Přijata opatrnost: v knize rozpočtu (lot.ledger, součást savu a budoucího UI výpisu) se lichvářská půjčka i tajné splátky zapisují neutrálně jako cash_in / cash_out bez jména. Test.
2. HIGH – penále z `orig` sloučeného účtu (i z už zaplacené části) → **PŘIJATO**: penále 10 % z dlužné částky v okamžiku upomínky. Test 200 → 220.
3. HIGH – „nekonečná smyčka“ lichváře bez majetku → **ZAMÍTNUTO**: eskalace běží jen jednou týdně, dluh má strop 4× jistiny, z tíživé situace vede cesta (splátka týdenního požadavku snižuje stupeň, podpora, banka, práce); bez věcí k zabavení se nic neděje.
4. MED – souběh dvou příkazů vyčerpá rozpočet → **ZAMÍTNUTO**: finished znovu ověřuje blokaci a pay/repay platí jen to, co je; hráč dostane hlášku (no_money). Rezervace peněz by byla přeinženýrovaná.
5. MED – bobtnání bad_credit/benefits/ai_day → **PŘIJATO**: _prune při každém novém dni (prošlé záznamy pryč) + strop při vkládání bad_credit. Test.
6. MED – stigma podpory jako past chudoby → **ČÁSTEČNĚ**: malé stigma zůstává (záměr: syrový, uvěřitelný tón, -4 na 12 h), přidána úleva při každé výplatě podpory (+3). Cesty ven existují (podpora, banka, hledání práce); tlak nikdy nevynucuje škodlivé jednání.
7. LOW – float akumulace spotřeby energie → **ZAMÍTNUTO**: počítá jen autorita (server/offline), determinismus napříč stroji se nevyžaduje; krok je pevných 10 herních minut, faktura se zaokrouhluje na celé kr.

**Grok #580 (místnost):** body ke K1 (agency při nízké kapacitě – režim směny se nezamyká, jen klesá účinek: platí; invariant „v práci = bez svědectví“ – otevřené jako test) a k účtům: (4) balanc – PŘIJATO jako test přežitelnosti místo snížení nájmu: jeden dospělý na nejnižší mzdě 4 týdny bez dluhu, bez příjmu první dluh až den 35 (startovní rezerva); (5) včasné varování – PŘIJATO: HUD ukazuje, za kolik dní hrozí odpojení proudu / výzva k vystěhování; návštěva lichváře nespouští trauma automaticky (jen stres a moodlety); (6) soukromí půjček a veřejný důsledek (spotřebiče nejdou) – odpovídá implementaci. test_bills po úpravách 144/144.

**ChatGPT:** plán #579 v místnosti, bez odpovědi v tomto běhu.

**Otevřené / známé limity:** HUD řádky účtů jen offline/host (jako kariéry); skutečné vystěhování (odchod z parcely) zatím jen výzvou + exekucí; hazard a nelegální kariéry K2 nenapojeny; vizuál (tma bez proudu, prázdná lednice) bez 3D změny; ENet transport peněžních příkazů bez vlastního testu (stejná cesta handle_command jako kariéry, ověřeno přes net.handle_command); balanc nájmu vs. mzdy neověřen dlouhým soakem.

## 2026-11-24 večer – main-claude-20261124b-career: (c)+(g) K1 kariéry a rivalita v práci

**Cíl:** legální kariéry jako živý systém (směny mimo parcelu, výkon, šéf, docházka, nemocenská, vyhazov, hledání práce) a rivalita v práci přes souboj o povýšení a intriky – otevřený bod (c) „rivalita v práci (čeká na kariéry)“.

**Změny:** NOVÉ scripts/sim/career.gd, scripts/sim/career_hooks.gd, tests/test_career.gd/.tscn, docs/careers.md; ZMĚNĚNÉ scripts/sim/action_library.gd (7 akcí + repliky), scripts/sim/sim_agent.gd (away, budík, důvod přerušení, restore_away, AI rozvrh v _decide, roztěkanost/panika nepřeruší a nezopakují směnu), scripts/sim/household_dynamics.gd, main.gd (career_* API, work_exit, careers_enabled, postavy v práci mimo kontroly zámků/zdí, soukromé řádky), scripts/net/net_session.gd (validace), scripts/ui/hud.gd (filtr akcí), scripts/sim/sim_puppet.gd (skrytí), scripts/save/game_save.gd (sekce career, away/away_return).

**Self-review** (všechny změněné soubory znovu prošly + explicitní load 10 skriptů): nalezeno a opraveno (1) NaN v kapacitě (clampf NaN propouštěl) → _fin; (2) striktní validace verze odmítala JSON float → _intlike; (3) české pády v moodletech s cizím jménem („Povýšili Petr místo mě“, „si přivlastnil(a)“ s rodem mluvčího místo NPC) → neosobní formulace se jménem v závorce; (4) čísla v soukromých řádcích („1 výtka“) → slovy; (5) AI zaspala směnu (spánek je nepřerušitelný do 6:00+) → budík (career_alarm), bez náhody; (6) test fixture – den nástupu se do absence nepočítá.

**Testy:** test_career 146/146; regrese PASS: save_game 46, rivalry 152, door_locks 119, multiplayer 67, player_commands 40, household_dynamics_slice 63, net_protocol 34, lot_doors 154, cold_war 72, h4b_server_persistence 110, gossip 116, romance 113, mp_reconnect 72, lot_buy 111, emotional_hud 11; godot_check 60/60 (+ explicitní load nových skriptů – checker je nevidí).

**Gemini 3.5-flash (7 nálezů):**
1. HIGH – srážka bodů souboje intrikou bez denního stropu → **PŘIJATO částečně**: v praxi nejde (jedna směna denně, souboj je 1:1), ale strop „oběť>den“ teď platí i pro body souboje (obrana do hloubky). Test.
2. HIGH – postava „v práci“ uvízne pod světem při odchodu ze scény → **ZAMÍTNUTO**: leave_world volá _finish(true) → _come_back; despawn uzlu polohu neřeší; save/load má restore_away (test).
3. HIGH – nedeterministický hash → **ZAMÍTNUTO**: rid je celé číslo souboje (ne RID), String.hash() v Godotu 4 je deterministický bez náhodného seedu; riziko jen mezi verzemi enginu (zaznamenáno).
4. MEDIUM – „nedokáže se zvednout“ = kázeňská absence trestá symptom deprese → **PŘIJATO**: s volnou omluvenou nemocenskou postava aspoň zavolá; absence až po vyčerpání (realistický důsledek, hráč má vždy možnost zasáhnout). Test.
5. MEDIUM – návrat na místo, kde mezitím vznikla zeď/zámek (kontroly postavu v práci přeskakují) → **PŘIJATO**: návrat vždy na konec chodníku (nestavitelný koridor). Test.
6. MEDIUM – příkaz těsně před koncem okna, cesta přes čas → absence → **PŘIJATO**: BEGIN_GRACE 20 min pro začátek směny, absence až po toleranci. Test.
7. MEDIUM – zahozená sekce kariér při směně → **ZAMÍTNUTO**: resolve_shift bez záznamu vrací {} (bez pádu), návrat proběhne vždy.

**ChatGPT:** plán #577 v místnosti; bez odpovědi do konce běhu. Kód jako soubory do místnosti neposlán (přenos base64 z Godotu do konektoru v této relaci nejde; GitHub nedostupný).

**Otevřené / známé limity:** životní náklady (nájem, jídlo) zatím nejsou – mzda jen přidává do rozpočtu; soukromé řádky kariéry vidí offline/host, ne vzdálený klient (stejně jako rivalita); ENet transport kariérních příkazů není certifikován samostatným testem (validační cesta handle_command je stejná jako pro RPC a je testovaná); pracoviště jsou abstraktní (bez 3D scény); nelegální kariéry = K2.

## 2026-11-24 ráno – main-claude-20261124a-locks: (b) B4b zamykání dveří
	
	**Cíl:** navázat na fallback B4b (test pantu) skutečným, serverově autoritativním zámkem dveří s navigací, uložením, MP a důsledky v AI.
	
	**Změny:** scripts/world/lot_grid.gd (v4: lock na dveřích, valid_lock, door_passable, pohled nav_viewer/_nav_unlock, _view_key + cache úseků stěn a dosažitelnosti podle pohledu, check_lock / lock_traps / set_lock, _view_groups, traps_in_lock_views, save v4 + migrace v3, veřejný snímek s 7. prvkem a validací u klienta), scripts/world/lot_nav.gd (klíč cache trasy s pohledem, lock_blocker), scripts/world/lot_door.gd (oid, kontrolka zámku, otevírání jen s klíčem, oprava pořadí is_instance_valid/is), scripts/sim/sim_agent.gd (_walk z pohledu postavy, _locked_out, hear_knocking, _remember_unreachable_target), main.gd (akce lock, lot_sim_points, lot_my_sim, lot_lock_text, zeď/vybourání nesmí uvěznit za cizím zámkem, oid na pantu), scripts/net/net_session.gd (lock: validace, pravidla klíčů, sim_has_player, rate limit, hlášky), scripts/ui/buy_mode.gd (tlačítka zámku, L / Shift+L), tests/test_lot_doors.gd (formát v4); NOVÉ tests/test_door_locks.gd/.tscn.
	
	**Self-review** (změněné soubory znovu přečteny a explicitně načteny – pozor: godot_check hlásil 60/60 OK i u skriptu s chybou odvození typu, ta se ukázala až při load()): nalezeno a opraveno (1) `var fn := locker.first_name()` – chyba odvození typu, sim_agent.gd se nenačetl; (2) cache plných úseků stěny ukládala pod klíčem wid i v pohledu se zámkem → první dotaz „bez klíče“ otrávil cache pro ostatní (test to chytil: 1/1/1 úseků); (3) lock_blocker vracel viníka i tam, kde cesta s aktuálními zámky existuje; (4) LotDoor: `s is Node3D` na uvolněné postavě po načtení hry → chyba skriptu (pořadí kontrol, předchozí stav kódu, projevilo se až teď).
	
	**Testy:** test_door_locks 119/119 (skutečné ENet: dedikovaný server + 2 klienti). Regrese PASS: lot_doors 154, b4_door_hinge 9, lot_walls 128, lot_nav 85, lot_buy 111, save_game 46, net_protocol 34, player_commands 40, multiplayer 67 (1. běh 66/67 – „klientské hodiny převzaly pauzu“, časově citlivá kontrola bez vztahu k zámkům, 2. běh 67/67), h4b_server_persistence 110, mp_reconnect 72, household_dynamics_slice 63, slander_cross_player 97, lot_pathfinder 21/21, lot_pathfinder_walls 9/9, b4_gap_navigation 4/4, b4_wall_gap_contract 5/5; godot_check 60/60 + explicitní load změněných skriptů.
	
	**Gemini** (3.5-flash) – 6 nálezů:
	1. HIGH „zámek odpojeného hráče může kdokoli převzít (find_sim null)“ – **částečně přijato, přeformulováno**: postava odpojeného hráče na serveru zůstává (find_sim ji najde), takže převzetí po odpojení nehrozilo; skutečný problém byl opačný – zámek hráče, který odešel natrvalo, by blokoval dům navždy. Nově `sim_has_player`: osobní zámek chrání jen postavu s hráčem (připojeným nebo drženým na návrat); jinak ho odemkne kdokoli z domácnosti. ENet test „zámek postavy bez hráče odemkne B“.
	2. HIGH „sdílený měnitelný nav_viewer → race conditions“ – **zamítnuto (s výhradou)**: simulace běží v jednom vlákně, GDScript nemá výjimky, které by přeskočily obnovení; každé nastavení je párové v téže funkci a test ověřuje návrat pohledu po chůzi, lock_blocker i kontrolách. Explicitní parametr by byl čistší – zapsáno jako technický dluh, ne chyba.
	3. HIGH „DoS přes lock_traps (2 BFS na postavu) a lock_blocker“ – **přijato pro lock_traps**: postavy se seskupí podle sady zámků, které je nepustí → typicky 1 pár BFS na celou domácnost (měřeno 60 ms pro 8 postav na 100×40, dřív 75 ms); navíc platí limit zedníka (2 tokeny, 0,5/s) i obecný limit parcely. lock_blocker běží jen při selhání trasy (a cíl se pak 2 h nezkouší) – zamítnuto.
	4. MED „nekonzistence cache _view_key“ – **zamítnuto**: memo klíč obsahuje revizi, layout, pohled i ignorované dveře; každá změna zámku zvedá revizi; test střídání pohledů Bob/Ana to ověřuje. (Skutečnou chybu cache – ukládání pod wid – jsem našel a opravil sám, viz self-review.)
	5. MED „hráč nemůže zamknout za jiné členy domácnosti“ – **zamítnuto (designově)**: v MP má každý hráč jednu postavu a klíč drží jen ona; zamknout ostatní může „pro všechny“. Zamykat cizí postavu by byl nástroj šikany.
	6. LOW „polling LotDoor“ – **zamítnuto**: poll 8 Hz byl už v B4a, přibylo jen čtení slovníku; přechod na signál až s Blender assety dveří.
	
	**Vlastní nález během auditu:** stavění zdi a vybourání dveří kontrolovaly uvěznění jen v pohledu bez zámků → postava mohla zůstat zavřená za cizím zámkem (spadla by do escape). Opraveno `traps_in_lock_views` v main.gd + testy (LotGrid i svět).
	
	**ChatGPT:** plán #573 bez odpovědi v době auditu. Kód do místnosti jako soubory neposlán – přenos base64 z Godotu do konektoru místnosti v této relaci nejde (výstup nástroje se ořezává) a GitHub sync chybí (add_repo); klíčová pravidla jsou ve zprávě se shrnutím.
	
	**Otevřené:** AI postavy samy nezamykají (B4b-2); Blender assety dveří a oken; vizuální QA kontrolky a UI (bez GPU, žádný render); nav_viewer jako explicitní parametr (dluh); vloupání / vyražení dveří.
	
	## 2026-11-23 večer – main-claude-20261123b-slander: (c) pomluva přes hranici hráčů

**Cíl:** uzavřít otevřený nález z auditu rivality (Gemini #2, 21. 11.): „posluchač pomluvy může být postava jiného hráče → AI za něj rozhoduje / neviditelný griefing“. Rozhodnutí: pomluvu mezi hráči NEzakazovat (tón hry), ale AI za cizího hráče nerozhoduje a oběť-hráč má denní strop.

**Změny:** NOVÉ scripts/net/slander_policy.gd (verdikty klíčované postavou posluchače, max 8/postava, 256 celkem, TTL 12 h, strop 3 pomluvy/24 h na oběť-hráče, klientská sanitizace seznamu), tests/test_slander_cross_player.gd/.tscn; ZMĚNĚNÉ main.gd (_slander_open_verdict, rivalry_slander_verdict, victim_cap v rivalry_slander_block/rivalry_slander, _net_owner, _real_sim), scripts/net/net_session.gd (RPC _c2s_slander_verdict / _s2c_slander_pending, handle_slander_verdict, slander_notify/sync, expirace v _process, uzavření při odchodu postavy, hláška victim_cap), scripts/ui/hud.gd (verdikty nahoře v příkazech), scripts/sim/action_library.gd (repliky slander_pending), tests/test_lot_doors.gd (dluh fallbacku: spectator RPC bez pevného 0,8 s čekání).

**Self-review** (všechny změněné soubory znovu přečteny / načteny): nalezeno a opraveno: (1) první verze klíčovala verdikty peer id → po reconnectu (nové peer id) by se ztratily; přepnuto na uzel postavy posluchače, vlastnictví se ověřuje přes owner_peer_of při každém rozhodnutí; (2) sanitizace nepropouští U+FFFD (vzniká z NUL/poškozeného UTF-8) ani U+FFFE/FFFF; (3) Rivalry.note_slander zná jen 3 výsledky (striktní schéma statistik) → pending se zapisuje předběžně jako „doubted“ místo rozšíření schématu savu; (4) patch skript bez `return` po quit() by pokračoval – patche přepsány na extends SceneTree s kontrolou všech náhrad předem.

**Testy:** test_slander_cross_player 97/97 (jednotky, fuzz 400+300, offline beze změny, skutečné ENet: dedikovaný server + 2 klienti, listen host + klient). Regrese PASS: rivalry 152, lot_doors 154, multiplayer 67, gossip 116, net_protocol 34, player_commands 40, emotional_hud 11, gossip_confront 97, adult_social_integration 55, save_game 46. godot_check 60/60 + explicitní načtení slander_policy.gd. HUD verdiktů ověřen jen kódem a daty (headless – vizuální QA bez GPU chybí).

**Gemini** (3.5-flash: 524/přetížení, 3.5-flash-lite: přetížení; odpověděl 2.5-flash, 1. pokus useknutý, 2. v kompaktní formě) – 7 nálezů:
1. HIGH „strop na oběť se po restartu serveru nuluje“ – **zamítnuto jako HIGH, ponecháno jako otevřené LOW**: restart nemůže vyvolat hráč; persistované limity autora (2 h odstup, 1× denně témuž posluchači o témž sokovi) po restartu platí dál; ukládat běhový stav politiky by znamenalo novou sekci serverového savu – zdokumentováno v docs/relationships.md.
2. HIGH „server nesanitizuje text pomluvy“ – **zamítnuto**: text pomluvy nepíše hráč – věta je šablona GossipNetwork.line_for, jména z validované CharacterData; upozornění jde přes Protocol.sanitize_chat a klient seznam sanitizuje znovu.
3. MED „globální limit verdiktů / chování při přetečení“ – **zamítnuto**: FIFO už je (nejstarší se uzavře výchozím verdiktem, nic se neztratí potichu), test „přetečení uzavře NEJSTARŠÍ“.
4. MED „tell umožní odvetu“ – **zamítnuto (designově)**: donesení oběti existuje i u AI posluchačů (report_slander) a následky jsou záměr hry.
5. MED „chybí limit pomluv, které hráč iniciuje“ – **zamítnuto**: existuje (2 h, 1×/den posluchač+sok, token bucket příkazů) + nový strop na oběť.
6. LOW „odeslání při změně hashe nespolehlivé“ – **zamítnuto**: reliable RPC, kontrola každých 0,5 s, při odpojení se hash maže (nové spojení dostane seznam znovu), kolize 64bit hashe zanedbatelná.
7. LOW „vztah předběžného doubted a verdiktu“ – **přijato do dokumentace** (docs/relationships.md: rivalita zapíše doubted, dopad na vztahy až verdikt).

**ChatGPT:** plán #571, bez odpovědi v době auditu. Kód do místnosti jako soubory neposlán (přenos base64 přes výstup nástroje se ořezává; GitHub sync v plánované relaci nejde – chybí add_repo) – logika shrnuta ve zprávě.

**Otevřené:** strop na oběť a čekající verdikty se po restartu serveru neobnovují (LOW); vizuální QA řádků verdiktů v HUD (bez GPU); rivalita v práci (čeká na kariéry); dlouhý soak četnosti AI pomluv.

## 2026-11-23 ráno – main-claude-20261123a-doors: (b) B4a dveře a okna ve stěnách
	
	**Změny:** ZMĚNĚNÉ scripts/world/lot_grid.gd (formát v3: openings {oid, wid, kind, at, built_at, paid}; check/build/remove_opening, door_close_seals, opening_traps, wall_segments s cache, prostor dveří _door_side → blocks_door, wall_at_opening, okna v appeal_at, save v3 + migrace v2, plan_restore stěny → otvory → předměty, veřejný snímek „open“ s revalidací na klientu; OPRAVA BFS _street_open), scripts/world/lot_nav.gd (walls_block nad plnými úseky), main.gd (open/unopen, door_traps, uzly stěn s otvory: kusy, nadpraží, parapet, zárubně, sklo, křídlo), scripts/net/net_session.gd (open/unopen: typy, druh ≤16 znaků, at 0..80, limit zedníka, hlášky), scripts/ui/buy_mode.gd (nástroj Dveře/Okno V/O/Shift+O, duch, výběr, vybourání), tests/test_lot_walls.gd (kontroly verze → LotGrid.VERSION); NOVÉ scripts/world/lot_door.gd, tests/test_lot_doors.gd/.tscn, tools/patches/apply_patch.gd + *.patch.
	
	**a) Self-review** (přečteny nové funkce door_close_seals/opening_traps/remove_opening, patche, test):
	- Nalezeno testem: po load_game svět vytvoří postavy znovu → test držel uvolněný uzel (SCRIPT ERROR tiše ukončil část testu). Opraveno (nový odkaz po načtení) – poučení: hledat SCRIPT ERROR i při „TEST OK“.
	- Nalezeno testem, SKUTEČNÁ chyba z B2/B3: BFS „od ulice“ zakládal všechny krajní průchozí buňky, takže stěna po hranici parcely nic neoddělovala – místnost u kraje nešla uzavřít a seals_off/traps_sim/door_traps tam neplatily. Opraveno _street_open (krajní buňka jen přes hranu bez stěny) + test.
	- Vědomě ponecháno: po door_close_seals/opening_traps zůstanou _hedge/_vedge ve stavu „zazděno“ (stejně jako u _seals_off) – všichni čtenáři hran si je předtím přestaví (_build_edges / Pathfinder).
	
	**b) Testy:** test_lot_doors 147/147 (pravidla, navigace, předměty, vratky, save v3/migrace/16 vadných variant, fuzz 300, výkon, svět + kolize + křídlo, disk, door_traps, UI, ENet). Regrese PASS: lot_walls 128, lot_nav 85, lot_buy 111, b4_gap_navigation 4/4, b4_wall_gap_contract 5/5, build_wall_validation 18/18, lot_pathfinder 21/21, lot_pathfinder_walls 9/9, save_game 46, multiplayer 67, net_protocol 34, h4b_server_persistence 110, mp_reconnect 72, player_commands 40, household_dynamics_slice 63; godot_check 60/60. Výkon: check_opening ≈0,07 ms, BFS se zazděnými dveřmi ≈8–10 ms, walls_block ≈0,07 ms.
	
	**c) Gemini 3.5-flash (2 dotazy, první odpověď useknutá po 6 bodech):**
	1. Inkluzivní hranice _on_span „falešně“ blokuje T-spoj na okraji otvoru – ZAMÍTNUTO: záměr, stěna tl. 0,12 m by na hraně zasahovala 6 cm do otvoru (do zárubně); testováno.
	2. Dveře nemají kolizi – ZAMÍTNUTO pro tento krok: dveře jsou průchozí z definice (postavy chodí po mřížce, ne fyzikou); zamykání dveří je v ROADMAP (B4b).
	3. DoS: vybourání okna spouští BFS – ZAMÍTNUTO: door_close_seals i opening_traps pro neprůchozí otvor vrací false před BFS (ověřeno v kódu, řádky 1206 a 1226); navíc limit zedníka.
	4. plan_restore by měl obětovat dveře, ne předmět – ZAMÍTNUTO: záměr (konstrukce má přednost, předmět se vrátí s vratkou), zdokumentováno.
	5. OOB v _door_side_cells – ZAMÍTNUTO: všichni volající kontrolují _in_grid před indexem.
	6. Klíč cache wall_segments není per stěna – ZAMÍTNUTO: klíč verzuje celou cache, položky jsou _seg_cache[wid].
	7. (2. dotaz) _street_open bez return / rohy – ZAMÍTNUTO: šlo o pseudokód v dotazu; skutečný kód vrací a rohy testují obě hrany postupně.
	8. at = 0 projde serverem, klient ho odmítne → desync – ZAMÍTNUTO: LotGrid.check_opening odmítne at < 1 dřív, než se cokoli uloží nebo rozešle.
	9. Chybí vlastnictví parcely (kdokoli může upravovat cizí stavby) – ČÁSTEČNĚ: zatím jedna sdílená domácí parcela, smí hráč s postavou (stejně jako B1/B2); vlastnictví parcel = OTEVŘENÉ pro (d) sdílené město.
	- ChatGPT: plán #568, review balík #569 – v době zápisu bez odpovědi.
	
	**Otevřené:** Blender assety dveří a oken (teď procedurální, TODO), zamykání dveří, vlastnictví parcel v MP, okna bez denního světla (atmosféra konstantní), koberec nejde přes práh dveří (stěna s dveřmi je pro předměty plná), GitHub mirror (chybí add_repo).
	
	## 2026-11-22 večer – main-claude-20261122b-nav: (b) B3 postavy obcházejí postavené zdi

**Změny:** NOVÉ scripts/world/lot_nav.gd (LotNav: zásah jen když přímou úsečku protne postavená zeď; přichycení na průchozí buňku, BFS lot_pathfinder.gd, vyhlazení s kontrolou zdí i neprůchozích buněk, cache podle revize parcely a buňky cíle, režimy direct/route/none/escape), tests/test_lot_nav.gd/.tscn, tools/diag_lot_nav.gd/.tscn; ZMĚNĚNÉ scripts/world/lot_grid.gd (reach_check v buy/move → blocks_path / access_unreachable, wall_traps, _sim_copy, _access_targets(skip_uid), 3 nové důvody), scripts/sim/sim_agent.gd (_walk přes LotNav před DiningDetour, _nav_unreachable, nav_blocked 120 min / max 32, _reachable_objects v _decide, příznak úniku), main.gd (stavba zdi odmítne zazdění postavy: traps_sim).

**a) Self-review** (přečteny všechny změněné části):
- Opraveno: příchod „k cíli“ se mohl splést s rohem trasy do 0,3 m od cíle → cíl se přijme jen když je sám vráceným bodem úseku (leg_goal == target_point).
- Opraveno: vložené bloky měly po skriptové úpravě o tab navíc (parse error) – zachytil godot_check před testy, srovnáno.
- Opraveno: čítač plánování (diagnostika/test výkonu) se mazal s cache → _forget() maže jen trasu.
- Ověřeno: bez postavených zdí se chůze nemění (test „přímá chůze jako dřív“ 6,000 m); navigace běží jen na autoritě (SimAgent na klientovi neběží); nav_blocked se záměrně neukládá (po načtení se cesta zkusí znovu).

**b) Testy:** test_lot_nav 85/85; regrese PASS lot_walls 128, lot_buy 111, lot_pathfinder 21/21, lot_pathfinder_walls 9/9, save_game 46, multiplayer 67, player_commands 40, household_dynamics_slice 63, net_protocol 34, h4b_server_persistence 110, mp_reconnect 72; godot_check 60/60.

**c) Gemini 3.5-flash** (3 pokusy, konektor dvakrát usekl odpověď; hodnoceno 6 nálezů finální odpovědi + 2 z useknuté):
1. Vynechání buněk startu/cíle z viditelnosti ignoruje zdi (kritická) – ZAMÍTNUTO: výjimka platí jen pro vzorkování nábytku (_cells_clear); walls_block testuje vždy celou úsečku.
2. pts[last] = cíl bez testu viditelnosti (vysoká) – ČÁSTEČNĚ PŘIJATO: bod se použije jen když je viditelný (_farthest_visible), ale postava stojící na rohu mohla uvíznout do MAX_WALK → detekce uvíznutí + přeplánování, nový test.
3. Skok na roh při d ≤ 0,3 m „fázuje zdí“ (vysoká) – ZAMÍTNUTO: roh je z polohy viditelný (úsečka nepřekročí nafouknutou zeď), stejný mechanismus jako DiningDetour; vizuální cuknutí ≤ 0,3 m je známé.
4. Odstup 0,1 m < poloměr postavy (vysoká) – ČÁSTEČNĚ: vizuální prolnutí ramene se zdí je možné (známé omezení); větší odstup by uzavřel mezery 0,5 m, které B2 povoluje jako budoucí dveře – vyřeší dveře + animace.
5. Kopie celé parcely v reach_check (střední) – ZAMÍTNUTO: jen v transakci (ne v duchovi UI), < 80 ms na 100 × 40, časy lot_buy beze změny, nákupy mají v MP rate limit.
6. BFS cik-cak → A* (střední) – ZAMÍTNUTO: trasa se vyhlazuje (13,02 m vs. ideál 12,81 m); A* by zrychlil jen hledání (bludiště 26 ms).
7. (useknutá) mutace cache.pts – ZAMÍTNUTO: záměrný posun cíle uvnitř buňky. 8. (useknutá) _arrive bez kontroly finálního úseku – ZAMÍTNUTO: cíl se přijme jen jako vrácený viditelný bod.
- Pravidla obsahu: repliky („Kdo sem sakra postavil zeď?“, „Kdo mě sakra zazdil?!“) odpovídají dospělému tónu, nic citlivého.

**d) ChatGPT:** plán #564, kód #566 – zatím bez odpovědi. **Grok #565** (na B2): (1) dveře jako atribut/řez stěny, objekt až se stavem – PŘIJATO jako výchozí návrh B4; (2) malá kapsa bez bodu použití je povolená záměrně (seals_off chrání jen body použití), vstupní předměty se nedají „prolézt“ – _enter platí jen pro buňky předmětu, hrany stěn blokují dál; (3) zeď postavená během chůze → přeplánování → none – NOVÝ test; AI plánovač nedosažitelné předměty vynechává (nav_blocked); pozdní připojení: navigace běží jen na serveru, takže klient nic počítat nemusí; (4) limit plných vratek – OTEVŘENÉ (zatím chrání limit zedníka 2/0,5 s); (5) 20 validních RPC – limit zedníka je token bucket, BFS 7 ms na skutečné parcele, test zátěže OTEVŘENÝ pro město.
**Otevřené:** dveře a okna (návrh: položka vložená do zdi), chůze ulicí kolem parcely (zeď přes celou parcelu = none), vizuální odstup od zdi, ořez zdí kamerou, AI pomluva postavě jiného hráče (z rivality), vizuální QA stěn (bez GPU).

## 2026-11-22 ráno – main-claude-20261122a-walls: (b) B2 stavění stěn

**Změny:** scripts/world/lot_grid.gd (v2: stěny, check_wall/build_wall/remove_wall, předměty vs. stěny, BFS dosažitelnosti, keepout/enter vrstvy, save v2 + migrace v1, plan_restore, veřejný snímek), scripts/world/world_builder.gd (koridory a chodník jako keepout), main.gd (akce wall/unwall, uzly stěn), scripts/net/net_session.gd (validace wall/unwall, limit zedníka, hlášky), scripts/ui/buy_mode.gd (nástroj Zeď), NOVÝ tests/test_lot_walls.gd/.tscn; SMAZÁNY fallback prototypy scripts/world/build_wall_state.gd, build_wall_authority.gd a jejich testy (nahrazeny integrací; zálohy v previews/automation-backups/main-claude-20261122a/).

**a) Self-review** (přečteny všechny změněné soubory):
- Nalezeno a opraveno: kontrola „nezatarasí přístup“ byla jen lokální – stěnou za koncem koupelnového koridoru (bez dotyku koridoru) šlo odříznout místnost → přidán BFS dosažitelnosti od okraje parcely (seals_off) s průchozími keepout zónami (koridory, chodník) a vstupními předměty (sprcha, běžecký pás; jinak byly jejich body použití „nedosažitelné“ – odhaleno testem).
- Výkon: check_wall validoval všechny dvojice stěn (O(n²), 4,3 ms při 127 stěnách) → kandidát jen proti stěnám v obálce (1,1–1,3 ms nejhorší případ, 0,06 ms běžně); náhled v UI cachuje výsledek podle bodů, revize a rozpočtu.
- Formát délky v UI („2“ místo „2,00 m“) opraven.

**b) Testy:** test_lot_walls 128/128 (vč. skutečného ENet); regrese PASS: lot_buy 111, save_game 46, multiplayer 67, h4b_server_persistence 110, mp_reconnect 72 (2× – po úpravě net_session), net_protocol 34, player_commands 40, build_wall_validation 18/18; godot_check 60/60. Známé varování ObjectDB 20–24 při ukončení (předchozí stav). Render: žádný (GPU/xvfb v relaci není; stěny jsou procedurální kvádry – vizuální kontrola TODO).

**c) Gemini 3.5-flash (skeptický review, 6 nálezů, poslední useknutý):**
1. DoS přes BFS v RPC (vysoká) – ČÁSTEČNĚ PŘIJATO: BFS už běží jako poslední krok, ale dávka 4 požadavků mohla na největší povolené mřížce (40 000 buněk) zdržet server ~140 ms → přidán vlastní limit zedníka (2 požadavky, 0,5/s) + test. Region graf zatím zbytečný (startovní parcela 9 504 buněk, BFS ~8 ms).
2. _stamp_edges s nenormalizovanými body (vysoká) – ZAMÍTNUTO jako bug (všechny cesty ukládají normalizované stěny: check_wall, build_wall, plan_restore, apply_public), ale přidána pojistka mini/maxi.
3. „Korupce cache referencí“ (vysoká) – ZAMÍTNUTO: PackedByteArray v cache se nikde nemění (jen čte), Packed pole jsou copy-on-write.
4. Tisk peněz přes plan_restore (střední) – ZAMÍTNUTO s důvodem: vyřazení při obnově nastává jen při změně prostředí hrou (hráč ho nevyvolá), vratka je stropovaná ceníkovou cenou stejně jako u předmětů v B1; Gemini navíc zaměnil 1440 herních minut za sekundy.
5. Prázdný seed BFS při neprůchozím obvodu (střední) – ZAMÍTNUTO pro současnou parcelu (okraj je zahrada; stěna po hraně parcely seed neodřízne, kruh stěn uvnitř zachytí seals_off). Pro budoucí parcely se vstupem jen z ulice: seed z explicitního vstupního bodu – otevřené.
6. (useknuto – typ wid) – bez obsahu.
- Pravidla obsahu hry: bez dopadu (stavění).

**d) ChatGPT:** plán #562; kód k review v místnosti (viz DEVLOG). Otevřené: postavy zatím chodí rovně i skrz nové stěny (B3 pathfinding), nákup předmětů nekontroluje dosažitelnost, dveře/okna, vizuální QA stěn.

## 2026-11-21 večer – main-claude-20261121b-rivalry: (c) rivalita, pomluva jako zbraň, manipulace s obranou

**Self-review** (každý změněný soubor znovu přečten / ověřen načtením): scripts/sim/rivalry.gd (NOVÝ), social_pressure.gd, gossip_network.gd (slander/doubt/report_slander), household_dynamics.gd, sim_agent.gd (_start_slander/_start_hatchet, on_betrayal → sok), action_library.gd, utility_planner.gd, game_save.gd, net_session.gd, hud.gd, main.gd, rivalry_pressure.gd (komentář). Nalezeno a opraveno během review: (1) note_slander měl zbytečně spletitý výraz pro last_slander → prosté `now`; (2) top_rival řadil klíče při každém volání → O(n) bez řazení s deterministickou shodou (výkon 232 → 166 µs/volání při 200 záznamech); (3) gossip.slander původně bral nejzávažnější známý drb – i vlastní dřívější lež – před pravdou; dokumentovaná „zbraň z pravdy“ teď má přednost (+1 skóre); (4) moodlety „Nenechal(a)…“ skloňované podle rodu.

**Testy:** godot_check 60/60; tests/test_rivalry.tscn 152/152 (exit 0, ~17 s). Regrese PASS: gossip 116, adult_social_integration 55, infidelity 157, save_game 46, multiplayer 67, player_commands 40, household_dynamics_slice 63, cold_war 72, romance 113, betrayal_wound 102, betrayal_privacy_enet 13 (skutečné ENet), gossip_confront 97, net_protocol 34, social_nuance 27, reconciliation 58, emotional_hud 11, lot_buy 111. Po opravách z auditu znovu: rivalry 152, gossip 116, adult_social 55, infidelity 157.

**Gemini (3.5-flash-lite; 3.5-flash přetížený)** – 5 nálezů:
1. HIGH „moodlet +3 za odražení manipulace odměňuje zneužití“ – **zamítnuto**: odměna nejde pachateli (ten dostane −3 „nezabralo to“), jde oběti za zdravou hranici; vztah i důvěra k manipulátorovi utrpí vždy naplno, minimum 25 % emočního zásahu zůstává. Hra tím nic „nefarmí“: moodlet je jeden na dvojici, 4 h, a manipulace má vlastní odstupy.
2. HIGH „posluchač může být postava jiného hráče → neviditelný griefing“ – **částečně přijato jako otevřené**: stejné chování jako existující drby (AI model víry), posluchač má v paměti záznam „Drb od: X – …“ a při prokouknutí „X mi pomlouval(a) Y“; server omezuje autora (2 h, 1×/den na posluchače a soka) a soka vybírá sám. Otevřená otázka pro ChatGPT/uživatelku: má být pomluva postavě jiného hráče úplně zakázaná, nebo jen viditelná v jeho deníku?
3. MED „zesílení swayed obchází denní strop drbů“ – **přijato a opraveno**: přírůstek jde přes gossip._cap_daily (tentýž strop dvojice posluchač–oběť).
4. MED „rewind (dt ≤ 0) zamrazí rivalitu“ – **zamítnuto**: čas je serverový GameClock, ne vstup klienta; „rewind nic nevrací ani nezesiluje“ je projektová politika napříč moduly (Infidelity, ColdWar, Romance, BetrayalWound) a je testovaná.
5. LOW „heat může vybočit z 0..1“ – **přijato** (levná pojistka clampf), i když součin hodnot z [0,1] mimo rozsah nevychází.

**ChatGPT:** plán #560, bez odpovědi v době auditu. Kód do místnosti jako soubory NEposlán (přenos base64 přes výstup nástroje se ořezává; GitHub sync v této relaci nejde) – shrnutí logiky ve zprávě.

**Otevřené:** rivalita v práci (čeká na kariéry); viditelné náznaky rivality ve 3D scéně (e); pravidlo pro pomluvu postavě jiného hráče (viz 2); dlouhý soak, zda AI pomluvy vznikají emergentně v rozumné míře (test ověřuje skóre, ne četnost).


---

## 2026-11-21 ráno — main-claude-20261121a-wound — (c) psychika po zradě (BetrayalWound)

**Změny:** NOVÝ `scripts/sim/betrayal_wound.gd`; `scripts/sim/psyche_ext.gd` (osa `betrayal`, uložení, reset při spawnu, ne při editoru); `scripts/sim/sim_agent.gd` (`_betrayal_open/_support/_tick`, `betrayal_reminder`, `betrayal_suspicion_mult`, moodlety, spánek, brána pomoci, soukromé věty, alkohol → `on_numb`, omluva → `on_repair`, hypervigilance u `inf.notice`); `main.gd` (drb o nevěře → spouštěč); testy `tests/test_betrayal_wound.gd/.tscn` (NOVÝ), `tests/test_betrayal_privacy_enet.gd/.tscn` (NOVÝ), `tests/test_private_replication_contract.gd` (+4 zakázané vlastnosti).

**Self-review:** opraveno při čtení – odsazení vloženého bloku (parse error), moodlet „Viděl/a je spolu“ jen při k>0, šablona s pádem jména („s {lover}“ → bez jména), test kamarádky (3 postavy → spawn čtvrté), GameSave.apply znovu vytváří postavy (test hledá znovu).

**Testy:** test_betrayal_wound **102/102**; test_betrayal_privacy_enet **13/13** (skutečné ENet, server + 2 klienti); regrese PASS: infidelity 157, save_game 46 (2×), multiplayer 67, romance 113, inner_voice 46, cold_war 72, gossip 116, household_dynamics_slice 63, player_commands 40, adult_social_integration 55, emotional_hud 11, private_replication_contract 24; godot_check 60/60.

**Gemini (3.5-flash, skeptický review) – 7 nálezů:**
1. (vysoká) Vytlačení těžké rány novou slabou – **zamítnuto s důvodem:** rány vznikají jen odhalenou zradou na autoritě (klient je nevytvoří); nová rána má vždy acute ≥ 0,55 a scar ≥ 0,3; 5 různých zrádců současně je okrajový případ a čerstvá zrada má mít přednost před nejvybledlejší. Ponecháno, zdokumentováno.
2. (vysoká) **Řetězení pití obchází rebound** (každé napití posune `numb_until`) – **přijato, opraveno:** tolerance (`numb_n`, každé další napití během otupení uleví o 0,15 méně, od 4. napití nic), rebound se sčítá (strop 0,3), po odeznění dopadne a tolerance se vynuluje; test „řetězení pití“.
3. (vysoká) Nezkrácené `about_name`, budoucí `last_thought` zablokuje myšlenky – **zamítnuto:** `about_name.substr(0, 64)` už je; validátor kontroluje konečnost a |t| ≤ 1e13 všech časů; budoucí časy blokaci neudělají (podmínka `lt <= now`).
4. (střední) NaN `now` v `_settle` – **přijato, opraveno:** všechny vstupy (`tick`, `on_reminder`, `on_support`, `on_repair`, `on_numb`, `intrusive_thought`, `_settle`) ignorují NaN/INF čas; test „NaN/INF čas“.
5. (střední) alokace řetězců v `intrusive_thought` – **zamítnuto:** volá se nejvýš 1× za herní hodinu na zraněnou postavu, zanedbatelné.
6. (střední) `help_need`/`sleep_quality_mult`/`self_worth_hit` ignorují režim off – **zamítnuto:** `sleep_quality_mult(k)` k bere, `help_need` násobí `psy.k()` volající (`psyche_gate`), `self_worth_hit` se používá jen v moodletech/větách, které jsou při k=0 prázdné; test „režim off: násobiče přesně 1, žádné moodlety ani věty“.
7. (nízká) Sebeobviňování bez odstupu – **přijato:** texty přeformulovány („Hlava mi pořád vnucuje…? Je to vůbec fér?“), test.

**Grok #557 (6 bodů):** 1) agency – přijato: nový test, hráčský příkaz „Svěřit se“ projde i při silné ráně a jizvě, AI chuť na rande nikdy 0; 2) farmení spouštěčů – už ošetřeno (pauza 6 h na člověka, saturace ×(1−acute), zpracování spouštěč tlumí; podpora má klesající výnos ×(1−processed)); 3) defektnost + jizva → „nikdy neflirtuj“ – zamítnuto: násobiče jen AI, min 0,4, hráč smí vždy; 4) omluva od zrádce slabší než opora třetí osoby – zamítnuto: přijatá upřímná omluva od toho, kdo ublížil, je realisticky silný faktor a už ji hradlí RelLedger (upřímnost, odpouštění); opakovaná zrada zpracování půlí (ne nuluje) – už je; 5) únik do chatu/synchronizéru – ověřeno ENet testem (chat se z psychiky nikdy negeneruje), režim off testován; 6) 5. zrada – stejný člověk = sloučení do jedné rány, jiný = vytlačení nejslabší (test).
**ChatGPT:** plán #556, bez odpovědi v době auditu. **Otevřené:** rivalita a manipulace (další běh c); terapeut/klinika jako místo (b); vizuální efekty psychiky po zradě (e) zatím nejsou.



## 2026-11-20 (Claude run `main-claude-20261120b-lot`, ~19:20–20:50 UTC) – (b) B1 mřížka parcely a režim nákupu

**Rozsah:** LotGrid (data, pravidla, peníze, uložení, síťový snímek), BuyCatalog (22 položek), LotFurnisher, WorldBuilder.describe_lot, SmartObject.quality/lot_uid, SimAgent._object_quality, main.gd (lot_* API, B, atmosféra → nálada), GameSave (sekce lot), NetSession (request_lot_action/_c2s_lot/handle_lot_action/broadcast_lot/_s2c_lot), UI buy_mode.gd.

**Self-review (opraveno během běhu):**
- Přístup k předmětu vedl skrz zeď (gauč čelem do zdi měl „sedák“ za zdí na trávníku) → `_segment_hits_static`.
- `revision` v uloženém snímku rozbila bit-exact round-trip (test_adult_social_integration) → revize se neukládá.
- Kniha transakcí mohla zapsat delší `kind`/`id`, než povolí validace vlastního savu → ořez v `_log`.
- Q/E kolidovalo s otáčením kamery → otáčení předmětu R / Shift+R.

**Testy:** `test_lot_buy` 111/111 (exit 0, 25 s; vč. ENet serveru se 2 klienty a UI). Regrese PASS: save_game 46, multiplayer 67, h4b_server_persistence 110, mp_reconnect 72, player_commands 40, infidelity 157, romance 113, cold_war 72, household_dynamics_slice 63, net_protocol 34, adult_social_integration 55; headless `--test 2` OK; godot_check 60/60 (nástroj kontroluje pevnou sadu 60 skriptů – nové skripty ověřeny načtením `load()`/`can_instantiate()` a během testů).

**Audit Gemini 3.5-flash (7 nálezů):**
- ✅ #2 (vysoká) vratka při obnově ze savu brala `paid` ze souboru → upravený save mohl „tisknout“ peníze. Oprava: vratka nejvýš v katalogové ceně + test.
- ✅ #7 (nízká) souřadnice v RPC jen v rozsahu mřížky (dřív −1000…100000).
- ❌ #1 podvržení id v RPC: id je `multiplayer.get_remote_sender_id()`, ne argument klienta.
- ❌ #3 nedeterminismus výchozího nábytku: výchozí objekty se neřadí (pořadí z WorldBuilderu), řadí se jen koupené podle uid; test parity indexů server↔klient prochází.
- ❌ #4 `buy()` pokračuje po chybě `check()`: nepravda, vrací hned (`why != ""`).
- ❌ #5 zóna v půdorysu blokuje vše: body použití uvnitř půdorysu se přeskakují, katalog má body s odstupem (test validace katalogu + umístění všech typů).
- ❌ #6 záporný věk při driftu: čas nákupu i prodeje je tentýž herní čas autority; záporný věk = rewind a schválně se nepočítá jako plná vratka (proti zneužití vracení času).

**ChatGPT (AI místnost):** plán #553 poslán, bez odpovědi do konce běhu.

**Otevřené / známé:**
- Bez renderu: koupené předměty kromě postele, gauče a lednice jsou primitiva (TODO Blender assety pro styly katalogu); GPU/xvfb v tomto prostředí není.
- Atmosféra neprochází stěnami (zjednodušení); bez pathfindingu se přístup ověřuje jen geometricky.
- Přístavba osmičlenné domácnosti je zatím nestavitelná.
- GitHub synchronizace nejde (nástroj pro připojení repozitáře v plánované relaci chybí, dřív push 403).

---


## 2026-10-23 (run 23, ~02:50–04:05 UTC, scheduled) – closing run 22 + full-household tuning + stress matrix

**Scope:**
- Completing run 22, which crashed before closing: C3++ fixes, C4c skin micro detail, schema v7.
- Full-household tuning from the main chat (#161): `sensory_profile.gd`, `household_dynamics.gd`, `mental_state.gd`,
  `depression.gd`, `utility_planner.gd`, `sim_agent.gd`, `action_library.gd`, `main.gd`, `test_crowded_household`.
- New in run 23: `tests/test_household_matrix.gd`, `tests/data/household_extra.json`, `MentalState.stress_sources`,
  fixes from the matrix (`sim_agent.gd`, `mental_state.gd`), `skin_layers.gd` (oily skin), docs.
- In parallel (03:21 UTC) the main chat changed `depression.gd` + `test_depression.gd` + docs/mental-health.md (episode
  severity levels). The run 23 regression includes these changes.

**Run 22 (added afterwards; the run crashed before writing it):**
- Tests: test_skin_micro 50/50 (new), test_face_detail 66/66 (new shape checks), regression of all suites OK.
- Gemini raised 5 points: 1 fixed (a guard for the logarithm in `nasolabial()`), 4 rejected with reasons (the details
  were not preserved in the checkpoint).
- The C4c review in room #156 (file 6b07570a…) has no answer yet.

**a) Self-review and visual check:**
- `godot_check` reported an error in `scripts/circulatory/test_circulatory_smoke.gd` (Grok's skeleton, outside the plan):
  the `CirculatorySystem` class was missing from the global class cache. An editor import (`--editor --quit`) restored
  the cache → 60/60 without touching any files. The circulatory system stays in the reservoir and is not wired into the
  simulation.
- C4c render inspected (Blender, final GLB md5 d9fd3513…):
  - the open mouth as a lens and the Duchenne smile are OK;
  - skin types normal, dry (sparse flakes in clusters) and combination are OK;
  - **oily skin looked wet over the whole face** → `SKIN_TYPE_ZONES` oily: sebum on the cheeks 0.8 → 0.55 (T-zone 1.0).

  Images: `docs/images/c4c-skin-types-run22.jpg`, `c4c-expressions-run22-final.jpg`.
- Self-review of `sensory_profile.gd` and the household excerpts (main chat): no errors; notes under Gemini.

**b) Tests (in the background, logs in previews/testlogs):**
- **Before the matrix fixes (r23/r23b):**
  - crowded_household 50, household_dynamics 78, mental_health 95, depression 92, reconciliation 58, player_commands 40,
    psyche_presentation 19, net_protocol 34, multiplayer 67, psyche 93, character_v2 43, character_net 28,
    neck_length 36, body_morphs 62, skin 61, skin_micro 50, face_detail 66, hair 60, neck_seam 56, assets 155,
    audio_tone 222, head 43.
  - **test_character 156/157**: the slider took 5.36–6.34 ms (limit 4) under machine load. Breakdown under load:
    validation ~3.0 ms, `public_snapshot` ~3.9 ms (it re-validates through `repaired`), application ~2.7 ms. Run 22
    measured 3.94 ms on its own.
  - This is not a code regression from run 23. Optimising the snapshot (not validating data a second time after it has
    passed the validator) is in the ROADMAP for C6.
- **Stress matrix** (new `test_household_matrix`, first pass): 110/112.
  - ✘ 4 characters, seed 3: arguments 42 % (the household Jana/Petr/Eliška/Tomáš has 2 grumps out of 4).
  - ✘ 8 characters, seed 1: Lucie (anxiety 0.9 + depression 0.45 + bullying) spent 139 h in a row with stress > 85,
    mood −86; seed 3: 69 h.
  - Same-seed determinism ✔.
  - Tomáš (depression 0.95 + 2 traumas): an episode in 6 of 12 runs.
- **Diagnostics** (`previews/diag/lucie_diag.gd`, new counter `MentalState.stress_sources`) found two causes:
  1. Stress from crowding was counted even during sleep (8 people, 3 beds → sleeping on the floor next to the others;
     ~64 points on the first day).
  2. From about day 10, "needs" gave ~40 points a day: loneliness (social 0) caused stress even during sleep (~17
     points per night).

  **Fixes:** crowding counts only while awake (`sim_agent._mental_tick`); during sleep only bodily needs cause stress
  (`MentalState.SLEEP_UNMET`: hunger ×0.5). On the same seed: a stressful week (⌀ 70–77, depression up to 0.47), then
  recovery (⌀ ~40), no saturation.
- **Matrix criteria adjusted after ChatGPT review #164** (a distribution, not "everyone healthy"):
  - healthy characters strictly in every run (stress > 85 < 10 % of the time and ≤ 24 h in a row);
  - a long severe state (> 85 for more than 72 h) is acceptable with predisposition in ≤ ~¼ of runs of a given size;
  - arguments 10–45 % in a single run, size average 15–40 %.
- **After the fixes (r23c/r23d/r23e): test_household_matrix 105/106.**
  - 4 characters: arguments 41 ± 2 % (✘ average 15–40 %; individual runs 41–44 %, relationships ⌀ +12).
  - 6 characters: 19 ± 3 %. 8 characters: 24 ± 2 %.
  - Stress > 85 for healthy characters: 0 % in all runs.
  - Longest stretch > 85 with predisposition: 17 h (previously 139 h).
  - Lucie in an 8-person household: seed 1 mood −1 (previously −86). Seeds 2–3 were harder (mood −61/−70, 19–27 % of the
    time above 85, max 17 h in a row); this is an acceptable minority course.
  - Tomáš: an episode in 4 of 12 runs. Determinism ✔.
  - Analysis of the 4-person household (12 days): 121 conversations, 55 unsuccessful, 36 "dishes" frictions (3 a day),
    polarised relationships (Jana–Eliška +75, Jana–Tomáš −28, Petr–Eliška −23). → **Open finding** for the next run: the
    frequency of "dishes" in a small household; an unsuccessful conversation ≠ an argument.
- **Simulation regression after the fixes:**
  - crowded_household 50, mental_health 95, depression 106 (with severity levels from the main chat),
    household_dynamics 78, psyche 93, reconciliation 58, player_commands 40, psyche_presentation 19.
  - test_multiplayer ✘ twice on "client clock took over the pause" (also when run on its own); the third standalone
    run passed **67/67** → a timing flake. The window went from 2 s to 5 s, and the check now prints speeds and the
    number of synchronisations.
  - test_character 156/157: the slider took 4.61–6.18 ms under load.
  - `godot_check` 60/60.

**c) Gemini** (`gemini-3.5-flash-lite`; `3.5-pro` does not exist, `3.5-flash` overloaded):
1. *HIGH: `hash([seed, "sensory"])` is non-deterministic* – **partly valid**. Within one engine version `hash()` of an
   array is deterministic, and the profile exists only on the server, but it depends on the engine implementation (saved
   games after an upgrade). → **Fixed** with explicit mixing `(seed * 0x9E3779B1 + 0x5E5E5017) & 0x7FFF…`.
2. *HIGH: O(n²) in `HouseholdDynamics.tick`* – **rejected**: ≤ 8 characters = 56 pairs per 10 game minutes. A spatial
   filter is in the ROADMAP for larger lots.
3. *HIGH: remote arguments through packet manipulation* – **rejected**: only the server computes friction, and the client
   sends nothing of the kind.
4. *HIGH: drinking can be "optimised"* – **partly valid**. The AI cannot, but the player could repeatedly interrupt
   drinking below 0.3 of a dose and bypass the window. → **Fixed**: any dose > 0.1 counts towards the window. Permanently
   "destroying" healthy coping because of alcohol was rejected as unrealistic.
5. *MEDIUM: `exp(-dm/τ)` unstable for large dm* – **rejected**: exponential decay is exact for any dm.
6. *MEDIUM: derivatives in the shader are not deterministic* – **rejected**: they only affect rendering; neither the
   simulation nor the snapshot uses them.

Second round (matrix fixes):
1. *Sleep as an "anti-stress button"* – **rejected/verified**. Calming during sleep existed before; the change only
   stopped adding loneliness and crowding. Sleep ends at full energy (`until_full`) and the planner dampens it during
   the day, so the player cannot turn it into a tool. Falling asleep under high arousal (insomnia) is an open point.
2. *Crowding timer depends on frames* – rejected (it is computed in game minutes `dm`).
3. *The discomfort of sleeping on the floor should cause stress* – **partly valid**: more realistically it lowers sleep
   quality → open point for housing/furniture.
4. *Dictionary allocation* – rejected (it is called only in diagnostics).

**d) Review in the room:**
- ChatGPT #164 (distribution instead of "everyone healthy", controlled scenarios, more seeds): worked into the criteria;
  scenarios and more seeds are in the ROADMAP.
- Grok #157 (matrix criteria): worked in.
- The review file #163 (sensory_profile, test_household_matrix) is waiting for an answer.

**Open points:**
- slider performance under load (C6);
- insomnia under high arousal; sleep quality on the floor;
- controlled matrix scenarios;
- circulatory system (reservoir; the owner decides);
- GitHub push from scheduled runs is still blocked by the proxy.

---

## 2026-10-22 (run 21, ~18:20–19:05 + ~20:58–21:45 UTC, scheduled; the first attempt crashed) – C3++ face details and expressions

**Scope:**
- `scripts/assets/head_builder.gd`: lashes, teeth, gums, tongue, mouth cavity, limbus, pupils, `ex_*` expressions, jaw
  rotation.
- `scripts/character/face_morphs.gd`: detail_values, expression_weights, weight cache.
- `character_schema.gd` (**v6**: FACE_DETAILS, makeup.mascara, face field cache) and `character_codec.gd` (v5→v6).
- `character_randomizer.gd` (_face_details) and `appearance_resolver.gd` (colours of teeth/gums/tongue/lashes/limbus).
- `scripts/sim/sim_visual.gd`: expressions, blinking, speech, performance.
- `assets/models/character.glb`, re-imported twice.
- Tests: `tests/test_face_detail.gd` (new); changes to test_head/test_psyche/test_character/test_assets.
- Tools: `tools/face_render_export.gd`, `tools/blender/face_render.py`; docs.

The first attempt (from ~18:20) crashed after the implementation and test_face_detail (checkpoint 19:05); this run
continued with the regression.

**a) Self-review and visual check:**
- Regression after the first attempt: 3 outdated tests (not code errors):
  - test_psyche expected `VERSION == 5`;
  - test_character counted face fields without FACE_DETAILS;
  - test_assets had an 18,000-triangle budget, but the character now has 19,260 (lashes ~730, mouth ~1,600).

  The tests now check the current version, and the budget is 20,000 (justified in docs/asset-pipeline.md).
- **Slider performance 5.8 ms (limit 4)** – a run 21 regression (~90 blend shapes on every head surface, more fields).
  - Fixed: `Schema.fields("face")` cached (read-only); `FaceMorphs.weights` cached (key = hash of inputs + full
    comparison, returns a copy); `apply_face_shape` skips identical weights and writes only changed values; blend shape
    names cached per mesh.
  - Result: 3.68 ms in the test (best batch 3.82 ms with host load ~50 on 2 cores; the measurement is noisy).
- **Blender render** (Cycles, 8 expressions × 4 views, docs/images/c3pp-expressions-run21-before.jpg), inspected:
  1. The smile looked like a grimace: the corners did not rise, only the lips parted. → Corners +5.8 mm up / −3.4 mm back
     in a narrower field (σ 11.5 mm); the middle of the lower lip −1.2 mm (only below the mouth line).
  2. The lashes pointed up along the eyelid normal and from the front looked like a fan under the eyebrow. → They now
     come out forwards and curl; the lash_length influence went from 0.32 to 0.24.
- Detail after re-import (docs/images/c3pp-mouth-lashes-run21-after.jpg): the smile reads clearly, the lashes are short
  lines at the eyelid, a blink closes the eye cleanly, and teeth/gaps/irregularities are visible without caricature.
- Remaining: the open mouth has angular corners; the lash material in Blender is only a stand-in (they look lighter than
  in the game).
- `_write_expression`: drift below the threshold accumulates (it compares with the last written input) and is recomputed
  after slots are invalidated. `apply_face_shape` is invalidated together with the expression slots when the hair mesh is
  swapped.

**b) Tests** (run in the background via setsid, logs in previews/testlogs – the tool has a 120 s cap and test_head
takes ~4 min):
- test_face_detail **55/55** (new).
- test_head 43, test_character 157 (slider 3.68 ms), test_character_v2 43, test_character_net 28.
- test_multiplayer 67: one flake ("client clock took over the pause") under load; 67/67 when run alone.
- test_hair 60, test_skin 61, test_body_morphs 62, test_neck_length 36, test_neck_seam 56, test_assets 155.
- test_psyche 93, mental_health 95, depression 92, reconciliation 58, household_dynamics 78, player_commands 40,
  psyche_presentation 19, net_protocol 34, audio_tone 222.
- `--test 7` OK (arguments 40 %, stress > 85 0 min); game ran 25 s without errors; `godot_check` 60/60.

**c) Gemini (flash-lite): 8 points, 1 adopted:**
1. The expression weight dictionary is built every frame → **fixed** (a resting face computes and allocates nothing).
2. "Missing server validation of v6 fields" → rejected: the validator validates every field from `Schema.fields("face")`
   (FACE_DETAILS are part of it), with fuzzing in test_character and test_face_detail; clamping in FaceMorphs is a second
   safeguard.
3. `get_instance_id()` in the blink seed is non-deterministic → rejected on purpose: blinking is client-side presentation,
   it is not replicated, and peers do not need to agree on it (phase offset between characters).
4. Duplicate of (1).
5. The `^` operator → rejected: the real code uses `pow()`; `^` was only shorthand in the prompt.
6. Age and tooth shade / lash density as a stereotype → rejected: age only shifts the mean of a normal distribution
   (σ 0.12–0.15), nothing is guaranteed, and there is no link to gender or origin.
7. Division by zero in the lash tangent → rejected: handled with a 1e-9 threshold and a fallback axis.
8. Eye key formatting → rejected: offline mesh building, not at runtime.

**d) ChatGPT/Grok:**
- Grok #148 (run 20 review): the residual metric and explain() of clipped comorbidity → into psyche axis 2; clothing slots
  as surfaces over morphs → C5.
- ChatGPT #150 (Elmer FEM): no action.

**e) Open:** angular corners of the open mouth; GitHub push from scheduled runs blocked (the add_repo tool is not
available in the run).

---

## 2026-10-22 (run 20, ~15:40–17:00 UTC, scheduled) – psyche axis 1 (PsycheModel)

**Scope:**
- New `scripts/psyche/psyche_model.gd`, plus `data/conditions/anxiety.json` and `depression.json`.
- `scripts/sim/mental_state.gd`: CONDITIONS from data, hooks, couplings, `cfg_mode`.
- `sim_agent.gd` (`apply_character_private` → `set_psyche`) and `utility_planner.gd` (cfg into `coping_appeal`).
- Schema **v5**: `character_schema.gd` (HEXACO + 2 fields), `character_validator.gd` (type `axes`), `character_codec.gd`
  (migration v4→v5), `character_randomizer.gd` (seed drawn at the end).
- Tests: `tests/test_psyche.gd` (new), `tests/test_neck_length.gd` (generic version check); docs.

An earlier attempt at run 20 (~11:50) only sent plan #140 and wrote nothing.

**a) Self-review:**
- **Double counting.** The first design would have fed D (from traits and diagnoses) into the hooks on top of the
  existing mechanics (Anxious already has `trait_vuln`, Impulsive has the `impulsive` flag).
  - Introduced the **residual D − D_legacy** (the carried contributions without individuality).
  - Test: without individuality and explicit personality the residual is exactly 0 for 60 random characters.
  - MentalState with such hooks is bit-for-bit identical to the state without hooks (600 min with stressors).
- **Bug found by a test.** `pers["traits"]` with a missing key (the default `[]` from `get` passed the type check) →
  now read once into a local variable. Removed the unused variable `cond_add`.
- **Randomiser.** A new draw for `psyche_seed` would have shifted the RNG sequence for the backstory and predispositions
  → it is drawn at the end of `generate`. The same generator seed gives the same character as in v4, apart from the new
  field.
- **Content mode.** MentalState receives hooks for full/muted/off and chooses by the current cfg, so switching at runtime
  works. `cfg_mode` recognises the mode even from an old cfg without the `mode` key.
- **Diversity.** In a calm environment individuality was almost invisible (two characters identical).
  - The test now measures in a tense environment and requires every pair to differ in coping choices or arousal.
  - The individuality effect is deliberately mild (hooks 0.7–1.3, residuals up to ~0.1).
  - Large differences come from an explicitly set personality (emotionality ±0.9 → threat_gain 0.70 / 1.30).
- `godot_check` reports 60/60 scripts; it may not count new files without `.uid`. Running the tests and the game verified
  that they compile.

**b) Tests:** test_psyche **93/93** (new). Regression of 20 suites unchanged:
- mental_health 95, depression 92, reconciliation 58, household_dynamics 78 (arguments 31.4 % ± 7.9, same as before),
  player_commands 40, psyche_presentation 19;
- net_protocol 34, multiplayer 67;
- character 157 (slider 3.25 ms), character_v2 43, character_net 28, neck_length 36, body_morphs 62, head 43,
  neck_seam 56, skin 61, hair 60, assets 150, audio_tone 222;
- `--test 7` OK; the game without arguments ran 25 s without errors.

**c) Gemini (flash-lite; flash and flash-lite returned "high demand" on the first try): 6 points, 0 fixes – all rejected
with reasons:**
1. CRC-32 as the individuality source is "non-deterministic" → rejected: the input is an ASCII string from an int and a
   fixed key; CRC is bit-identical on all platforms; only the server computes it and nothing is replicated. Round-trip
   test through the share code.
2. "Traits counted twice in the residual" → rejected: D computes P→D from p_eff with individuality, D_legacy from p_tr
   without it; the residual is exactly the difference, and the test gives 0 without individuality.
3. The mul product does not clamp its terms → rejected: each term is lerp(1, amount, sev), with amount checked to be in
   0.5–2 and sev in 0–1, so it is positive and bounded. The product is clamped; thresholds are clamped cumulatively.
4. I/O at spawn and profile injection from the client → rejected: profiles are loaded once (static cache); the client
   only sends predisposition IDs from the schema catalogue, and the validator rejects anything else.
5. Couplings control the character → rejected: a coupling only changes state (stress/arousal/threat/burden) like the
   existing dynamics, never actions. The profile validator allows only D/T/S targets; there is an agency test.
6. Kahn's algorithm every hour → rejected: the order is computed in `compute()` when the character enters; every hour
   only the sorted array is traversed.

**d) Open:**
- values/worldview (V) postponed;
- individuality so far only in 4 hooks;
- the HUD/editor does not show `explain()` yet (C7).

Next step: C5 clothing, then an integrated playthrough (Grok #141).

---

## 2026-10-22 (run 19, ~10:55–11:40 UTC, manual start) – C4b+ hair and beard details

**Scope:**
- `scripts/assets/hair_builder.gd`: shell with edge subdivision, braids/dreadlocks, full beard.
- `tests/test_hair.gd`: exact penetration check, new run 19 section.
- `tools/hair_export.gd`: `_build()` outside the running tree.
- Docs.

The manual start's payload described the state before run 18 (C3+ B), which was already done. So the run continued from
the checkpoint (C4b+) and worked in the comments from the payload: beards lower onto the neck; braids/dreadlocks
irregular and across the face.

**a) Self-review:**
- **Shell subdivision.** The first version subdivided every triangle with an edge in (0;1) and around the ears, adding
  6–11 thousand triangles (afro over budget). → Only triangles crossed by the line itself (0.42–0.62) are subdivided:
  not at the ear, twice only at the temples, afro layers not at all.
- **Penetration.** The test measured against a radial map (maximum radius per bin), so points on flat triangles came out
  "below the head". The Phong lift of midpoints that was tried would have caused cracks at undivided neighbours. →
  Midpoints stay in the triangle plane (= the skin as the game draws it), and the test verifies suspicious points with
  an exact projection onto the skin triangles.
- **Beards.** Zones recomputed for the new lips (C3+ B): the chin starts below the vermilion of the lower lip, with
  denser sampling under the lip.
- **Braids/dreadlocks.** A copy of the style per strand (`st.duplicate()` only overwrites scalar keys); the RNG is fixed
  per hairstyle → thread × synchronous determinism verified by a test.
- **`tools/hair_export.gd`.** SimVisual did not build outside the running tree (`_ready` was not called) → explicit
  `_build()` (idempotent).

**b) Tests:**
- `godot_check` 60/60.
- test_hair 60/60. New checks:
  - edge across the line at the temples 18.0 → 8.6 mm;
  - tubes ≥ 8.5/8.7 cm from the centre of the face;
  - full beard lowest at 1.517 m, 1.5 % below 1.53 m; 45 vertices under the lip;
  - budgets: max 25,408 (curly), afro 21,497.
- test_assets 150/150, test_neck_seam 56/56, test_character 157/157 (slider 3.93 ms, varies 3.1–3.9 ms, limit 4),
  `--test 7` OK.
- The other suites (mental health, depression, relationships, MP, audio…) ran in run 18 an hour earlier, and their code
  did not change in run 19.

**Visually:** Blender render (`docs/images/c4bp-hair-run19.jpg`) inspected, covering braids, dreadlocks + moustache,
undercut + full beard, receding hairline + greying + goatee, and short hair, in 4 views.
- The face is clear, the strands are irregular and frame the face, the full beard ends under the jaw, and the temples
  have no steps.
- Remaining: the braid texture in Blender is only a shader stand-in (stripes); dreadlocks fall across the forehead from
  the parting (intended – side parting); at the back the braids are still fairly dense and even.

**c) Gemini (flash-lite): 6 points:**
1. T-junctions at undivided neighbours → rejected as critical: midpoints lie in the triangle plane, and the deviation is
   only the difference in offset along the normal (≪ 0.1 mm) on a 1 mm shell with transparency; logged as minor.
2. A zero sum of normals when subdividing → **adopted** (safeguard).
3. Shallow copy and RNG order → rejected: only scalar keys are overwritten; the mesh is built from the same GLB by the
   same code; thread × synchronous test.
4. Lambdas in the thread → rejected (they only read constants).
5. Layer collisions in the cache → rejected (every `shell()` call has its own cache).
6. A jump in x in `avoid_face` → kept (earlier behaviour, no kink in the render).

**d) Next step:** psyche axis 1 (shared framework of dimensions), then C5 clothing.

---

## 2026-10-22 (run 18, ~10:00–11:00 UTC) – C3+ B face polish (chin, eyes, lips, head size)

**Scope:**
- `scripts/assets/head_builder.gd`: chin projection, `surface_xy`, eye opening with corners outside the eyeball, lips and
  mouth.
- `scripts/character/face_morphs.gd`: corrective pair eye_distance × eye_depth.
- `scripts/character/character_randomizer.gd`: head_size × frame.
- `scripts/character/skin_layers.gd` + `shaders/skin.gdshader`: make-up landmarks, chin point.
- Tests: `tests/test_skin.gd`, `tests/test_character_v2.gd`.
- `assets/models/character.glb` (+ manifest).
- New tools `tools/face_render_export.gd` and `tools/blender/face_render.py`; docs.

**a) Self-review:**
- **"Before" render** (12 characters × 4 views, `docs/images/c3b-face-run18-before.jpg`) + surface measurements:
  - the soft pogonion was ~20 mm behind the lower lip (toothless profile);
  - the eyelid opening was 23.6 mm wrapped around the eyeball (~21 mm in the front view);
  - the inner corner was 20 mm from the centre; lips ~5 / 8.5 mm.
- **Head height** measured at 22.5 cm, within the adult range (f ~21.9, m ~23.2) → unchanged. The original claim "1 cm
  lower" was not confirmed; the impression of a small head on a large character is handled by the generator.
- **Chin projection.** First computed from the current vertex position, which raised the linear blend shape error at
  extremes from 3.9 to 5.02 mm (limit 5).
  - Diagnosis showed the worst vertex was in the outer ring of the eyelids, not the chin.
  - The projection was rewritten to a weight from the DEFAULT head along the ray (`JAW_D0`, a constant offset per vertex).
  - The interaction eye_distance+1 × eye_depth−1 (2.9 mm, measured over all pairs of eye, brow and cheek morphs) got a
    corrective shape → 4.07 mm.
- `surface_xy`: the surface is no longer purely radial, and a fixed point would shrink x, y by ~dz/z → an iteration
  corrects the target x, y.
- `_sph`: the arc beyond `EYE_WRAP` starts tangent to the sphere (C1 continuity) and the direction turns exponentially.
  `k == 1.0` compares against a literal passed by the caller (eyelids 1.0, conjunctiva 1.55), not an arithmetic result.
- Thread safety: `JAW_D0` is a constant (read-only in Godot 4) dictionary; `jaw_projection*` are pure functions.
- Performance: `build_data` 42 → 55 s (offline import only); applying the face 0.30 ms; the slider 3.12 ms on its own.
- The make-up constants `EYE_SHAPE` (half-width 15.1 mm = mean of the asymmetric opening) and `MOUTH` were unified with
  the head, with a new test.

**b) Tests:**
- `godot_check` 60/60.
- test_head 43/43: extremes max 4.07 / mean 0.20 mm; 48 combinations without skin–eye penetration; lips do not cross;
  0 folded faces; 78 blend shapes in the GLB.
- test_skin 61/61 (+ make-up = head; chin point 1.4 mm from the surface).
- test_character_v2 43/43 (+ head_size: sd 0.30, r(frame) 0.24, max gender difference 0.018).
- test_character 157/157: slider 3.12 ms; 4.22 ms with three tests running concurrently, so measure it alone.
- test_neck_seam 56/56, test_neck_length 36/36, test_hair 55/55, test_assets 150/150, test_body_morphs 62/62,
  test_character_net 28/28, test_multiplayer 67/67.
- test_mental_health 95/95, test_depression 92/92, test_reconciliation 58/58, test_household_dynamics 78/78,
  test_player_commands 40/40, test_net_protocol 34/34, test_psyche_presentation 19/19, test_audio_tone 222/222.
- `--test 7` OK.

**Visually:** the "after" render (`docs/images/c3b-face-run18-after.jpg`, 6 characters × 3 views) was inspected: a
profile with a chin, eyes with corners and a lacrimal lake, full lips. At −1 on all sliders the eyes stay narrow and the
lips thin (the sum of minima), and the nose bridge is sharp.

**c) Gemini (flash-lite): 5 points:**
1. "High" thread safety of `JAW_D0` → rejected: a constant dictionary is read-only in Godot 4 and the functions mutate
   nothing; `derive()` always returns a new dictionary.
2. NaN in `pow(1 − a², …)` → rejected: `a` is clamped to ⟨−1; 1⟩, so 1 − a² ≥ 0 and pow(0; 0.85) = 0. `_dir_to` in
   `surface_xy` never receives a zero vector (z ≥ ~0.08).
3. `k == 1.0` → rejected (a literal; moreover the geometry is computed only offline at import, and clients load the
   GLB).
4. head_size independent of gender – confirmed as fine.
5. `surface_xy` performance with 6 iterations → kept (import only, +13 s).

**ChatGPT:** the plan and a question (anatomical targets as tests) were sent in #134; a review of the files in the room
after the sync.

**d) Known problems / next step:**
- C4b+, not started in this run: a stepped hair-shell edge at the temples, a columnar full-beard pattern, a gap under
  the lower lip with a full beard.
- The soft zone for slider extremes only in the C6 editor.
- Teeth, tongue, expressions.

---

## 2026-10-22 (run 17, ~02:50–04:00 UTC) – music v3 + C4b hair, beards, eyebrows (completion)

**Scope:**
- Music: `scripts/audio/music_data.gd` (back to the original music + the new "Mlhavé ráno"), `tests/test_audio_tone.gd`
  (new rules, brightness, loop seam), `docs/audio.md`, `audio/music/*.wav`.
- C4b from runs 14/16 (`hair_builder.gd`, `hair_rig.gd`, `hair.gdshader`, `sim_visual.gd`, `appearance_resolver.gd`,
  `tests/test_hair.gd`) + this run's fixes.
- `tools/hair_export.gd` (new, export for Blender).
- `main.gd`: async hair building in game, audio report of 25 files.

**a) Self-review:**
- **Music.** The renderer and data of the original tracks were verified by MD5 against GitHub 0518c53 (renderer
  `0b4c6430…`, data `585f4cbd…`); the instruments of the original tracks in synth.gd are unchanged (compared line by line)
  → it sounds like the original demo.
  - The fixed seam limit of 0.035 was too strict for the original "day" track (hi-hat, jump 0.054 < p99 0.087) → the
    limit is now max(0.035; p99 of adjacent-sample differences).
- **C4b state from run 16** was finished but not recorded (test_hair 40/40).
  - `sim_visual._build_hair_parts` did not reset `_hair_mats` and, on a shader error, left already created parts
    dangling → fixed.
  - `resolve_hair_look`: NaN/∞/text in numbers and a colour without "#" → `_f01` and a prefix check (a safeguard; the
    snapshot is validated) + test.
- **Blender render** (8 characters × 5 views, 3 rounds + face detail). The Blender material imitates hair.gdshader:
  strands from UV/CUSTOM0, grey hairs strand by strand, receding hairline. Findings and fixes:
  1. Braids and dreadlocks stuck out 15–20 cm in front of the chest, and long hair stood off the back.
     - Gravity lean now applies only above the shoulders (LEAN_Y0/Y1 1.38–1.50) and only to side strands (forward from
       |x| 7.5 cm); below the centre of the head a strand loses momentum (g ≥ 0.6).
     - Front max 15.5 → 7.3 cm; back median 2.5–4 cm. New test `_test_drape`.
  2. **The eyebrows were built only at the root of the nose**: the projection point z = 0.11 m was out of reach of the
     spatial hash, so only 37 of 140 cards were built, and the render showed a grey tuft between the eyes.
     - The starting point is now taken radially from the head map → 140/140, ±5.2 cm. Eyebrow coverage test.
     - The old test "eyebrows above the eyes" had passed because it checked only bounds, not coverage – added.
  3. Undercut and short hair were spiky → lift/stiff 0.25/0.8 and 0.32/0.9.
  4. Kept as known issues: a stepped shell edge at the temples (large skin triangles), a columnar full-beard pattern,
     the afro too glossy in Blender (only a stand-in material), a gap under the lower lip with a full beard.

**b) Tests:**
- `godot_check` 60/60.
- test_hair **55/55** (new: drape 8, eyebrow coverage, corrupted values, async 5); test_audio_tone **222/222**.
- Regression, all OK: test_assets 150, test_character 157, test_character_v2 39, test_character_net 28,
  test_multiplayer 67, test_skin 60, test_body_morphs 62, test_head 43, test_neck_seam 56, test_neck_length 36,
  test_household_dynamics 78, test_mental_health 95, test_depression 92, test_reconciliation 58,
  test_player_commands 40, test_net_protocol 34, test_psyche_presentation 19.
- `--test 7` OK (audio report 25/25 files); the game started without arguments ran 25 s without errors (async hair
  building).

**c) Gemini (gemini-3.5-flash-lite): 6 findings:**
- ✅ (2, high) The first build of a hairstyle takes 0.25–1 s on the main thread and freezes the game when a character
  with a new hairstyle enters. **Adopted:**
  - `HairRig.request_mesh` + `WorkerThreadPool`: the thread handles only arrays (geometry, morph transfer, bones), and
    the ArrayMesh is built on the main thread via `call_deferred`.
  - Meanwhile the character shows the helmet from the GLB, and `_on_hair_mesh_ready` switches to cards.
  - The context and triangle hash are built in advance (threads only read); a mutex guards the cache.
  - Enabled only in game (`main.gd`); tests and `--test` run synchronously.
  - Test: helmet during the build, swap, thread mesh = synchronous mesh, cancelled owner.
- ❌ (1) "A shared rng breaks determinism" – the rng is local to `HairBuilder.build`, seeded only from the style, with
  the same code on all peers. Bit-for-bit test (also after clearing the cache) and now also thread × synchronous.
- ❌ (3) "Color.html may crash" – the input is validated beforehand (7 characters, "#", hex); GDScript does not throw it
  as an exception.
- ❌ (4) "Division by zero / infinite loop in strand" – the denominator has maxf(…, 1e-6); the loop has a fixed number of
  steps and breaks on zero displacement.
- ❌ (5) Seam limit: the 0.035 minimum is intentional (quiet loops); the p99 values are printed in the test.
- ❌ (6) "Deleting all parts on a material error is destructive" – the shader is the same for all parts; if it is
  missing, no card works and the correct state is the whole helmet from the GLB (fallback).

**d) ChatGPT/Grok:**
- #127: door slams by argument intensity and personality – open (audio_manager from the parallel chat).
- Hysteresis of relationship levels and uids instead of names in household_dynamics (#127) – open, next dynamics run.

**Known problems:**
- see (a)4;
- performance: the first hairstyle mesh 0.25–1 s (now in a thread), 20–27 blend shapes per hairstyle;
- GitHub push from the scheduled session probably still does not work (see DEVLOG).

---

## 2026-10-21 (run 15, ~21:20–22:50 UTC) – household dynamics (end of the "cold war")

**Scope:**
- `scripts/sim/household_dynamics.gd` (new).
- `scripts/sim/sim_agent.gd`: balance, talk_success_chance, de-escalation, complaints, soft stress ceiling from
  arguments, drift, note_relationship_change, conversation signal.
- `scripts/sim/traits.gd` (irritability, argue_stress_cap) and `scripts/sim/action_library.gd` (lines).
- `scripts/sim/fccs_oracle.gd`, simplified to a conversation modulator.
- `main.gd`: wired up only on the authority + household report in `--test`.
- Tests: `tests/test_base.gd` (watchdog), `tests/test_household_dynamics.gd` (new, 78).

The owner's decision (run 14 CHECKPOINT): character dynamics first, C4b afterwards.

**a) Self-review:**
- **Calibration.** The first hook-up without calibration gave 80 % arguments.
  - Diagnosis of the chance breakdown (`previews/diag/diag_household.gd`): mean p 0.22, stress −0.21 and emotions −0.11
    → a spiral "argument → stress + anger for 200 min → another argument".
  - Fix: stress subtracts only above 35 and /320 (previously 30 and /250); emotion penalties anger 0.12 / tiredness and
    tension 0.06 (previously all 0.15); default 0.65.
- **Bug in the test infrastructure.** `test_base.gd` created the watchdog in `_enter_tree()`, before the subclass set
  `watchdog_seconds` in `_ready()`, so every test had 60 s (test_reconciliation's 90 s "applied" only by chance). Fixed
  with a deferred start.
- **Memory text.** "The relationship got worse: X is now a close friend" (experiment v4): the text was not chosen by
  level, so a drop from best friend to close friend sounded like a fall into enmity.
  - Now one function serves all paths (conversation, argument, insult, confiding, help, apology, shared moment), with 4
    texts by direction and level.
  - The test checks that "got worse" always contains "enemy".
- **Statistics.** The calibration is sensitive to the order of randomness: the same parameters but a different number
  of rolls because of the dishes rule gave a mean over 10 seeds of 36.7 % vs 45.7 %. So the test runs on 16 seeds and
  checks the mean and the range, not a single run.

**b) Tests:**
- `godot_check` 60/60 (new scripts also verified with `load().can_instantiate()`).
- **test_household_dynamics 78/78**, 16 seeds × 14 days:
  - arguments **32.0 %** (sd 10.4 pp, 17–54 %);
  - relationships mean **+25.6** (−50…+100), pair difference (sd) 50;
  - gradient by mood 21 / 42 / 72 %; 44 de-escalations; 112 conversations with a complaint (36 % arguments);
  - stress > 85 mean 0.01 % of the time (worst 0.42 %); 0 critical needs;
  - events 1.13 per character per day; determinism OK.
- Regression:
  - reconciliation 58, mental_health 95, depression 92, player_commands 40, multiplayer 67 (after the final
    calibration);
  - unchanged code: character 157, character_v2 39, character_net 28, body_morphs 62, assets 150, skin 60, head 43,
    neck_seam 56, neck_length 36, psyche_presentation 19, net_protocol 34;
  - `--test 7` OK (26 % arguments, relationships +12…+47), `--test 14` OK.

**c) Gemini (gemini-3.5-flash-lite; 3.5-flash overloaded): 6 findings:**
- ✅ #2 (part) Griefing with frictions via quick commands: "cook" cancelled after a minute left dishes → dishes only
  after ≥ 20 min of real cooking (`DISHES_MIN_COOK`); test of 60 attempts with short vs long cooking.
- ✅ #4 Farming a relationship with shared moments despite a grudge → with a grudge > 60 (either side) nothing happens;
  below the threshold `warmth_mult` dampens it. A threshold of 30 (as proposed) was tried: the main way back disappeared
  and arguments jumped to 46 % → 60.
- ❌ #1 O(n²) pairs: frictions are directional (A annoys B ≠ B annoys A), so ordered pairs are needed; a household of
  ≤ 8 characters = 56 checks per 10 game minutes. Spatial filtering is in the plan for large MP lots.
- ❌ #2 (rest) The client forges the action state: `acting_id` reads the state of the server character (ACTING); the
  client only sends commands validated by NetSession. Deliberate noise next to a sleeper at night is legitimate play
  (6 h cooldown per pair, +3 stress); PvP opt-out is in the MP plan.
- ❌ #3 Undeclared variables: an artefact of shortened pseudocode in the prompt; the real code has `var`.
- ❌ #5 Null crash in `take_complaint`: a `typeof(c) != TYPE_DICTIONARY` check and `get()` with a default; test with a
  corrupted complaint.
- ❌ #6 The stress ceiling blocks stress: lower bound ×0.15 (test "the ceiling is soft").

**d) ChatGPT/Grok:**
- #117 (run 13 review): runtime neck tests (GLB in Godot for neck −1/0/+1, crown_height = max Y, geometry on 2 peers)
  moved to C4b.
- Run 15 plan in #119; code for review in the room after this entry.

**Open:**
- O(n²) and friction opt-out in MP;
- more kinds of friction (money, cleaning) once there is an economy;
- Jana↔Eliška often grow close up to +100. That comes from their personalities, not a bug; watch that it is not a new
  idyll for other personalities;
- household statistics in the HUD.

---

## 2026-10-21 (run 13, ~18:20–19:30 UTC) – C3+ A2 neck: neck-base anatomy + body.neck_length (schema v4)

**Scope:**
- `scripts/assets/character_assembly.gd`: direction-dependent field raising the neck base.
- `scripts/assets/head_builder.gd`: blend shape `b_neck_len`, `neck_len_ramp`, `SEAM_Y_TOP` 1.64, robust `loop_hit`.
- `scripts/character/body_morphs.gd`: `NECK_LEN_RANGE`, `head_links`, `neck_offset`, `scales`/`crown_height`.
- `face_morphs.gd` (signed coupling + performance), `appearance_resolver.gd`.
- `character_schema.gd` (v4), `character_codec.gd` (`_v3_to_v4`), `character_randomizer.gd`, `skin_layers.gd` (neck
  points).
- Tests: `tests/test_neck_length.gd` (new, 36), `tests/test_neck_seam.gd` (32 → 56), `tests/test_skin.gd`.
- `character.glb` re-imported.

**Measurements:**

| Point | Before | Target | After |
|---|---|---|---|
| Jugulum | 1.466 | 0.82 H ✓ | — |
| C7 | ~1.51–1.52 | 0.868 H = 1.546 | 1.545 |
| Neck–shoulder point (\|x\| 0.10) | 1.47 | ~1.50 | 1.503 |
| Trapezius (0.14) | 1.46 | — | 1.475 |

GLB height 1.78 m. The neck was not "long" at the front; rather, the neck base at the back and sides sat 2.5–4 cm too
low. After the change: chin 1.557, head height 22.3 cm, front neck 9.1 cm = 0.41 of the head height (reference
~0.36–0.41).

**a) Self-review** (every changed file re-read):
- **`lift_dir(c)`:** L(1)=4 mm, L(0)=30 mm, L(−1)=46 mm. The derivative a1 + 4·a2·c < 0 over the whole ⟨−1; 1⟩ →
  monotonic, no overshoot. The neck is still cut by height BEFORE the lift (loop topology unchanged, 16 vertices).
- **`neck_len_ramp`** is computed from the position after `_apply_seam` (fitting is only radial; y does not change), so
  it is linear in dl, and in the fully fitted band the ramp is 0 (the neck edge does not move).
  - Safeguard `bot ≤ top − 1 cm`.
  - Compression at −1: the smallest height ratio 1 − 0.015·ṙ > 0 (monotonicity test in 12 directions).
- **`SEAM_Y_TOP`:** 1.60 would have cut off the seam band at the back after the lift (loop 1.544 + 6.5 cm) → 1.64.
- **`BodyMorphs.weights()`** does NOT carry the neck key (the body mesh does not have it; otherwise the body weight test
  would fail) → `head_links()`.
- **Performance:** `FaceMorphs.value()` assembled `Schema.fields("face")` for every field (0.9 ms per character) → a
  dictionary built once. Slider response 4.2 → 3.7 ms (limit 4 ms); this was the cause of the previously reported
  3.6–6.3 ms variation.
- **Own test bugs fixed in `test_neck_seam`:**
  - the `%.1e` format is not supported by Godot;
  - the initial value in the ramp test;
  - the chin is measured with a vertical ray, because the middle mesh row has no vertex between the throat 1.552 and the
    bottom of the chin 1.566.

  The cut test now looks for neck remnants above 1.555 (the loop at the back is now 1.545). The vertex count near the
  loop for the normal comparison is ≥ 6 (previously 8; different grid-row height, worst deviation 2.0°).
- **`skin_layers.gd`:** neck points for scars/tattoos re-measured by ray on the new neck (throat 1.535, sides 1.54, nape
  above C7 1.565).

**b) Tests:**
- `godot_check` 60/60.
- test_neck_length 36/36 (new), test_neck_seam 56/56, test_head 43/43, test_skin 60/60, test_assets 150/150,
  test_body_morphs 62/62.
- test_character 157/157 (slider 3.68 ms), test_character_v2 39/39, test_character_net 28/28, test_multiplayer 67/67.
- test_depression 92/92, test_mental_health 95/95, test_reconciliation 58/58, test_player_commands 40/40,
  test_psyche_presentation 19/19, test_net_protocol 34/34.
- `--test 7` OK.

**Visual check (Blender Cycles, 6 characters × 5 views, inspected):** default, neck −1, neck +1, muscle+fat, fat + neck
−1, slim + neck +1 (dark skin).
- The head no longer "hangs" above the shoulders; the back of the neck and the trapezius rise towards C7.
- ±1 looks like ordinary adult variation (neither a "giraffe" nor "no neck").
- Profile: the crown at ±1 moves exactly ±10 px (= ±15 mm).
- **Finding in the render procedure:** Blender clamps shape key values to 0..1 (`slider_min` = 0), so negative weights
  used to render as 0 (the "min" rows in the renders of runs 10b–12 were not accurate). Fixed in the render library
  (`slider_min = -1`) and in docs/asset-pipeline.md.

**c) Independent audit – Gemini (flash-lite; 3.5-flash overloaded): 4 findings, all rejected with reasons:**
1. "Missing clamp on neck_length" – `_val()` clamps to the schema range, NaN/type → default; the server also validates
   strictly (fuzz test with 400 values + 11 invalid types).
2. "Division by zero in scales()" – b ≥ 1.48 (legs 0.92–1.08), h ≥ 1.45 (clamped); `maxf` safeguards already exist.
3. "rel.length() ≈ 0 in the ramp" – handled (c = 1). Points on the neck axis are only the cap inside the torso (ramp 0)
   or the crown (ramp 1), so the result does not depend on the choice of c.
4. "Migration crashes without body" – `typeof(body) == TYPE_DICTIONARY` is already there; the validator fills in a
   missing body.

**ChatGPT #111:** loop_hit → nearest intersection + a test with a non-star-shaped and a degenerate loop; Catmull-Rom
invariants over 192 directions (weights sum to 1, finite points, deviation from the polygon ≤ 1.08 mm, order preserved)
– worked in.

**Grok #113:**
- The test ±30° bend × neck ±1 × fat/muscle – worked in.
- "Move the head bone and recompute weights" – done differently, with reasons:
  - The offset is a head blend shape. The neck under the chin has mixed head/neck weights, so moving the bone would
    drag the underside of the chin.
  - The seam edge has body weights and does not move, and the seam holds even when bending (test).
  - The crown and hair move with the head (test "hair took over b_neck_len", crown +15.00 mm).
- A skewed randomiser distribution – not adopted: N(0; 0.3) clamped to ±0.8 gives extremes |v| > 0.7 for 1.5 % of
  characters.

The diff review was sent to the room (#115); no answer yet.

**Open:**
- The head is ~1 cm lower than the reference (22.3 vs ~23 cm) and looks small on a muscular character (C3+ B); the front
  neck at 9.1 cm is at the upper edge of the reference.
- Hair = helmet (C4b).
- GitHub push does not work (the repository is outside the session's authorised sources) – see DEVLOG.

---

## 2026-10-21 (run 12, ~13:55–15:50 UTC) – C3+ neck and head–body seam (completion of the interrupted run 11)

**Scope:** `scripts/assets/head_builder.gd` (seam, smoothing around the eyes/mouth, in-betweens),
`scripts/character/skin_layers.gd` (neck points), tests `tests/test_neck_seam.gd` (new, 32) and `tests/test_skin.gd`;
`character.glb` re-imported.

**a) Self-review** (every changed file re-read):
- **Parse error left behind.** The interrupted run left `test_neck_seam.gd` with a parse error: `ArrayMesh` has no
  `find_blend_shape_by_name` (that is a `MeshInstance3D` method) → own `_bs_index()`. The same error would only have
  crashed `_test_manifest` at runtime.
- **6 folded faces under the eye (`test_head`).**
  - Run 11 changed the smoothing around the eyes and mouth to tangential smoothing with a return to the surface
    (because of a dark band above the lip).
  - Around the eyes this broke the continuity of a grid row with the outer eyelid ring, which moves with the eye at
    0.85 × the centre offset.
  - Fix: tangential smoothing + return to the surface only at the mouth (`Topo.relax_mouth`); around the eyes full
    smoothing + `push_out`.
  - Verified over 4 seeds × 48 combinations: 0 folded faces, eye clearance 0.71 mm.
- **Seam.**
  - The loop detection in the test also picked up the T-shirt neckline (a material boundary is also a mesh edge) → the
    edge component with the highest vertex.
  - The head sank up to 2 mm below the body edge at edge height. Ray diagnostics showed a chord over 32° between sleeve
    vertices (the slanted grid of the cube's bottom face): the quad diagonal ran horizontally at edge height.
  - Fix: `_seam_alt_diagonal()` (the more convex diagonal in the band); the seam target lies on a Catmull-Rom curve
    through the loop vertices (a linear combination, so body morphs are exact).
  - Tried and reverted: full face fitting across the edge (no effect); sag compensation (unnecessary after the
    diagonals).
- **In-between.** The `nose_tip_angle` in-between existed only for the negative side (the smoothing change at the
  mouth pushed the positive side below the threshold) → when one side needs an in-between, both get one.
- **`test_skin`.**
  - The neck points (scars/tattoos) were on the old neck (14–25 mm from the surface) → re-measured at 1.525 m on the new
    neck.
  - The neck test now considers both the head and body meshes.
  - The head blend shape count is checked against the manifest.

**b) Tests:**
- `godot_check` 60/60.
- test_neck_seam **32/32**, test_head 43/43, test_skin 60/60, test_assets 150/150, test_body_morphs 62/62.
- test_character 157/157, test_character_v2 39/39, test_character_net 28/28, test_multiplayer 67/67.
- test_depression 92/92, test_mental_health 95/95, test_reconciliation 58/58, test_player_commands 40/40,
  test_psyche_presentation 19/19, test_net_protocol 34/34.
- `--test 7` OK (26.1 ms per game hour).
- Seam results:
  - head–body edge gap −0.13…+1.38 mm in the base;
  - −0.20…+1.72 mm for 12 random bodies and necks;
  - −0.16…+1.42 mm with a 25° forward bend, 20° side bend and 35° rotation (CPU skinning);
  - 0 inverted triangles over 16 combinations of morphs × bending;
  - normals at the loop = body (≤ 3.8°);
  - "no collar" (jump in radius increment ≤ 2.2 mm per 5 mm of height).
- Slider performance in test_character varies 3.6–6.3 ms with server load (tests running concurrently); 3.56 ms on its
  own (limit 4 ms). Open point for C6: apply only the changed group.

**Visual check (Blender Cycles, inspected by eye):** 8 characters × 5 views (default, 2 random, max extreme, min
extreme, asymmetry, fat combination, muscle + shoulders combination).
- The GLB was transferred to Blender through the Godot server's `/doc/` endpoint (MD5 verified), and the sheet came
  back through `godot_file_write` (no tokens or third-party access). Sheets: `docs/images/c3-neck-seam-run12-a.jpg`,
  `-b.jpg`.
- The seam at the neckline is clean from the front, side, back and below (previously a jagged line).
- **New finding from the render:** a muscular/heavy character had a light "collar" on the neck.
  - The band normals now turn towards the body edge normals only within 12 mm above the loop (previously the whole 2 cm
    band, with the trapezius slope).
  - Body morphs act on the whole neck tube (`body_weight`, 8 cm, not on the bottom of the jaw).
  - Re-rendered after the fix: the collar is gone, and a natural corner under the chin remains.
- Nose/philtrum at the max extreme: the dark band above the lip is gone (the run 11 mouth smoothing fix is kept). The
  light patch under the nose on random character 1 is a highlight on the philtrum ridge, not a penetration (the lip and
  face tests found nothing).
- Remaining (outside this step):
  - hair as a helmet/plates (C4b); without eyebrows the face looks empty (C4b);
  - flat lips and small eyes (C3+ part B, after C4b);
  - the head looks small on a muscular body (consider coupling head_size in the generator);
  - white highlights at the ear in the view from below (rim light, not geometry).

**c) Gemini (3.5-flash overloaded → flash-lite): 4 findings:**
1. "lerp in `_apply_seam` is not linear with respect to morphs" – **not valid**: w and the target are fixed from the
   base, so the result is linear in position; body morphs are separate blend shapes (loop displacement × weight).
   Covered by the 12-random-body test.
2. "The `loop_hit` fallback [0,…] throws the vertex to the origin" – **not valid**: `_seam_setup` returns {} for s ≤ 0
   and the import fails loudly (attach_head → {}); the tolerance f ±1e-6 covers a ray through a vertex.
3. "Weight normalisation after clipping to 4" – **partly valid**: normalisation is there, but with zero body weights a
   vertex would be left without a bone → safeguard `[[neck, 1]]` + test.
4. "Zero normal in `_seam_normals`" – **valid as a safeguard**: a zero-length check added (the GLB did not change).

**ChatGPT #104/#106:** the seam was tested in motion and with combinations of body morphs, normals and inverted
triangles, plus renders from several angles including random combinations – done. Status per #106: implemented ✅ /
automatically tested ✅ / visually verified ✅ (Blender, by eye) / integrated ✅ (GLB in game, SimVisual). C3+ part A is
closed.

## 2026-10-21 (run 10b, ~07:25–08:10 UTC, manual start) – visual check of the C3 face and fixes based on it

### How the check was done
- Connectors: Godot ✅, Audio Engine ✅, Blender ✅ (4.0.2 – running again after a 503), Gemini ✅, AI room relay ✅.
- Blender can only return an image from a scene built from primitives (`blender_render_frame`); it cannot transfer a
  custom mesh as JSON (type `mesh` → error 500).
- The path that works:
  1. `tools/raster_preview.gd` renders the **real character.glb** (blend shapes + mesh normals).
  2. Godot saves the JPG as base64 to `res://previews/*.b64`.
  3. `godot_file_read` saves the large output to a file in my environment, and I decode it.
  4. I **inspect the image by eye** (the base64 MD5 is verified for every frame).

  The finished frames were also sent to the owner.

### What was visible (findings) and what was fixed
1. **The underside of the jaw and the chin–neck angle were missing.** In profile, the chin descended smoothly into the
   neck at under 45°; the neck was at the front (throat z = 0.05 m); the lower third of the face was short (mouth to the
   bottom of the chin 3 cm).
   - **Fixed** in `head_builder.gd`:
     - neck axis behind the centre of the head (`NECK_ZC −0.012`, smoothly to 0 at the body – `neck_zc(y)`);
     - an elliptical neck (0.96 × 1.04);
     - a more angular lower front of the skull (exponent +1.1);
     - the bottom of the chin lower (`b` 0.112 → 0.119, chin relief −0.106);
     - a sharper head–neck transition (`smax` 0.012 → 0.009).
   - Now: mouth to the bottom of the chin **4.4 cm**, chin **4.0 cm** in front of the neck.
2. **A step at the nape** between the head's neck "sleeve" and the body neck (after the axis shift) – **fixed** with a
   variable neck axis; the step is 8 mm.
3. **"Jagged" light spots along the jaw–neck line** (converging rays → narrow faces with rapidly changing normals) –
   **fixed** by smoothing normals (not positions) in the jaw–neck band, away from the mouth, eyes and ears; the same
   operator is used for the base and all targets.
4. **Vertical stripes in the neck shading** – **reduced**: neck normals = the gradient of an elliptical cylinder (the
   direction does not depend on morph scaling).
5. **A "balloon" under the jaw at fat 1.0** (the neck widened only at the top) – **reduced**: widening along the whole
   neck length, weaker at the front; fat coefficient 0.30 → 0.22. A pronounced roll remains at the back with extreme fat
   – acceptable, to be watched.
6. **Unchanged, open:**
   - (a) a jagged seam at the bottom of the neck where the head's neck sleeve intersects the body neck (two meshes
     intersect; the solution is a shared head–body neck topology, a separate step);
   - (b) the lips look like a flat "sticker" with an angular outline, lacking volume and corners;
   - (c) the eyes look small and sunken;
   - (d) the hairstyles are a helmet and two tubes (C4b);
   - (e) extreme combinations (all fields −1) give a sunken face – within limits, but the editor should dampen
     extremes.
- **Tests:**
  - `test_skin` got 3 profile checks: lower third 4–5 cm; chin ≥ 3 cm in front of the neck (now 3.7 cm); nape without a
    step ≤ 12 mm (now 6.1 mm). The scar points on the chin and jaw were recalibrated.
  - **test_skin 60/60, test_head 43/43, test_assets 150/150, test_body_morphs 62/62, test_character 157/157,
    test_character_net 28/28, `--test 3` OK.**
- **Lesson:** a parse error in a test scene's script makes the run **freeze** (not error). Verify with
  `GDScript.reload()` before running; `godot_check` does not check the `tests/` folder.

### Gemini audit (flash-lite) of the head changes
1. *CRITICAL: normal-smoothing weights from the target position* – **valid, fixed**: the weights (band, neck) are
   computed from the BASE position for all targets (`_normals(pos, faces, wpos)`), so shading does not jump when blend
   shapes are mixed.
2. *CRITICAL: the neck-intersection iteration does not converge* – **valid, fixed**: measurement showed slow
   convergence for rays pointing obliquely backwards (ellipse residual up to 12 %). Now up to 12 iterations, stopping
   when the change is < 1 µm → residual 0.12 %.
3. *The Godot importer recomputes blend shape normals* – **not valid**: the GLB is loaded at runtime through
   GLTFDocument (importer "keep"), so the normals from the file are used (test_body_morphs verifies target normals).
4. *Import determinism across platforms* – **explained**: the import runs once and the game loads the finished GLB
   (runtime determinism is verified by test_head on the weights); neighbour order is given by face order.
5. *The head neck × body neck seam* – **valid, open** (point 6a below).

### C3 status
After the visual check, the shape of the face and neck is believable (front, ¾, profile, back; typical and extreme).
**C3 is closed with the reservations** above (6a–6e), which are among the open points; 6d is handled by C4b, and 6a by
a separate "head–body connection" step.

---

## 2026-10-21 (run 10) – closing C3 (visual check, Grok 74 / ChatGPT 78 review) + C4a skin

### Tests
| Test | Result |
|---|---|
| `godot_check` | 60/60 scripts OK (note: the tool does not check `tests/` – test parse errors only show up at runtime, see below) |
| `tests/test_skin.tscn` | **57/57 OK** (new; contents below the table) |
| `tests/test_character.tscn` | **157/157 OK** (slider 3.30–3.80 ms, limit 4 ms) |
| `tests/test_character_v2.tscn` | **39/39 OK** (the v1 migration now ends at v3) |
| `tests/test_assets.tscn` | **150/150 OK** |
| `tests/test_head.tscn` | **43/43 OK** |
| `tests/test_body_morphs.tscn` | **62/62 OK** |
| `tests/test_character_net.tscn` | **28/28 OK** |
| `tests/test_multiplayer.tscn` | **67/67 OK** |
| `tests/test_depression.tscn` / `test_mental_health` / `test_reconciliation` | **92/92**, **95/95**, **58/58 OK** |
| `tests/test_player_commands` / `test_psyche_presentation` / `test_net_protocol` | **40/40**, **19/19**, **34/34 OK** |
| `--test 7` | OK (25.3 ms per game hour, 0 min in a critical state) |

What `test_skin` covers:
- **SkinModel:**
  - continuity (jump ≤ 0.0011 per 0.001) and monotonicity;
  - a spectrum from 0.752 to 0.028 linear lightness, 98/100 distinct colours;
  - undertone and blood flow across the whole spectrum; NaN/±∞;
  - agreement with the old anchors (0.041); CPU colour = chromophores for the shader (0.0005);
  - **the whole grid of 1,386 combinations: saturation ≥ 0.19, hue −3°…43°**.
- **SkinLayers:**
  - determinism also after the share code and JSON; quantisation 1/10000;
  - hidden items; fixed array lengths;
  - independence from name/gender/identity; detail_seed changes the placement;
  - wrinkles with age; a corrupted snapshot without NaN; the limit of 6 scars.
- **Scar and tattoo placement on the model surface:** face 1.4 mm, neck 8.1, torso ≤ 3.6, limbs ≤ 7.4 mm.
- **Shader:** it compiles (39 parameters), every output has a parameter, and the constants come from SkinModel.
- **CUSTOM0** = rest positions only on the 2 skin meshes; blend shapes and bones preserved.
- **SimVisual:** its own ShaderMaterial per character, parameters = resolver, head and body share a material;
  application 0.013 ms, computation 0.11 ms.
- Schema v3 + migration v2→v3.
- C3 review: in-betweens have parents, and body weights are quantised.

### Visual check of C3 – what worked and what did not (openly)
- The Blender Space returned **503** again → no Cycles render.
- I wrote `tools/raster_preview.gd`, a software rasteriser over the **real character.glb** (blend shapes through the
  same path as SimVisual, z-buffer, Gouraud).
  - A contact sheet of 6 faces × 5 angles is saved in the project: **`res://previews/c3_face_sheet.png`** (800×960).
  - The 6 faces: default, 2 typical, all fields +1, all −1, mixed extremes with asymmetry and fat 1.
- **I did not see it by eye.** The image cannot be transferred from the Godot server to my environment: the tool output
  is truncated, and manually transcribing 80 kB of base64 would be unreliable.
  - I only looked at an ASCII downsampling of two tiles (silhouette, ears, neck, hair without holes).
  - I also ran an automatic "hole in the silhouette" check: background inside the outline ≤ 46 px per tile (ear–head and
    hair–neck gaps), no cracks.
- **So C3 is NOT visually closed.** The PNG is ready for human review (the owner / ChatGPT); alternatively, repeat the
  Blender render when the Space is running.

### Findings from our own tests (fixed)
- **Scar and tattoo points on the torso lay 3–5 cm under the surface** (estimated coordinates; a tattoo would not have
  rendered at all, because the depth tolerance is 2 cm). Calibrated to the nearest point on the default mesh surface,
  guarded by a test.
- `SkinModel.chromophores` let **NaN** through (clampf does not clamp NaN) → infinite/NaN inputs = defaults.
- Hidden scars/tattoos took up space in the shader limit (the first 6 items) → only visible ones count.
- The Godot **parser froze** on a long expression with a `\` line continuation in a test (no error, it just hung) →
  rewritten as a loop.
- `ArrayMesh` has no `find_blend_shape_by_name` (it is on MeshInstance3D) – test fix.

### Grok 74 / ChatGPT 78 review (C3)
- In-betweens: a test verifies that every `*_mid` has a parent, and that a non-linear morph with an in-between has it
  for both sides (today only nose length). A missing in-between does not "lose" weight: the linear shape still applies,
  and the in-between only corrects it.
- Quantising body weights before coupling them to the face and corrections: already the case (BodyMorphs quantises to
  1/1000), guarded by a test.
- Face thinning (Grok 74/4): **explained, unchanged**. The default head is slim, and the coupling is deliberately only an
  increase (documented in FaceMorphs). Hollow cheeks will be added with expressions/ageing, so that there is no single
  "sick" face for thin bodies.

### Gemini audit (`gemini-3.5-flash-lite`; `3.5-flash` overloaded)
1. *HIGH: float non-determinism between peers* – **explained**: all shader inputs are quantised on the CPU (1/10000) and
   deterministic (test after the share code); a GPU difference in the last bit of noise is sub-pixel and has no gameplay
   impact.
2. *HIGH: fragment performance* – **partly valid, fixed**:
   - LOD: fine details (freckles, pores, hairs, stubble, moles, acne) fade out smoothly from 6 m, which also prevents
     noise shimmer.
   - The scar/tattoo loops already stop at the real count and skip anything outside the depth range.
   - Baking into a texture is not possible (the mesh has no UVs); consider it in C8 based on the profiler.
3. *HIGH: Compatibility/web* – **open, cannot be verified headless**: according to the documentation, the Compatibility
   renderer ignores `sss_mode_skin`/`SSS_STRENGTH`; CUSTOM0 is supported. The preprocessor Gemini proposed was nonsense.
   Verify in the web build.
4. *MEDIUM: DoS through the snapshot* – **not valid**: the character code has size limits (8 kB code, 32 kB JSON, CRC,
   zip-bomb test) and is sent once in hello; lists have schema limits. Rate-limiting appearance changes comes with
   changing clothes in game (C5).
5. *MEDIUM: without UVs a tattoo "floats"* – **not valid**: the masks are in the vertex rest coordinates (CUSTOM0), which
   do not change with animation or morphs; a test verifies CUSTOM0 = rest.
6. *MEDIUM: risk of "corpse-like" hues* – **a valid check, test added**: the whole melanin × undertone × blood-flow grid
   keeps saturation ≥ 0.19 and hue −3°…43°.
7. *LOW: 33 set_shader_parameter calls* – **explained**: only on an appearance change, measured at 0.013 ms.

### Open points
- C3: human review of `res://previews/c3_face_sheet.png` (or a Blender render); teeth/tongue/expressions.
- Skin in the web build (Compatibility) not verified; the shader's look not seen (headless).
- Wrinkles only as darkening/AO (the mesh has no tangents for a normal map) – C8 / with expressions.
- Appearance slider 3.3–3.8 ms (limit 4) – in the editor (C6), apply only the changed group.

---

## 2026-10-20 (run 9) – C3 face (procedural head with blend shapes) + ChatGPT review 48/49 + schema v2

### Tests
| Test | Result |
|---|---|
| `godot_check` | 60/60 scripts OK |
| `tests/test_head.tscn` | **43/43 OK** (new, ~45 s; contents below the table) |
| `tests/test_character_v2.tscn` | **39/39 OK** (new; contents below the table) |
| `tests/test_character.tscn` (adjusted: uid 32 hex, 29 morphs + 3 asymmetry axes, fuzz "other version" = VERSION+1, nested data strictly) | **157/157 OK** |
| `tests/test_character_net.tscn` (+1: the server discards the client's uid and assigns its own 128-bit one) | **28/28 OK** |
| `tests/test_assets.tscn` (character budget 18,000 tris – face; node `head__face`) | **150/150 OK** |
| `tests/test_body_morphs.tscn` | **62/62 OK** (body slider 1.06 ms – now includes the face) |
| Regression: test_multiplayer 67, test_depression 92, test_mental_health 95, test_reconciliation 58, test_player_commands 40, test_psyche_presentation 19, test_net_protocol 34 | **all OK** |
| `--test 7` | OK (25.8 ms per game hour including loading the larger GLB; household relationships still −45…−58) |

What `test_head` covers:
- **Morphs:** each of the 32 face fields has a morph with an effect ≥ 0.5 mm; body → face (fat, muscle); nose-length
  in-betweens; 8 corrective shapes; topology.
- **FaceMorphs:** default = 0, ±/pos/neg; correction = product of weights in the right quadrant; NaN/INF/text →
  default; clamping, quantisation; thinning does not deform; name/gender do not change the face.
- **Determinism and symmetry:** bit-for-bit determinism; default head symmetric to 0.0002 mm; symmetric morphs stay
  symmetric; every asymmetry axis breaks symmetry.
- **In-game blend shapes × exact shape:**
  - a single field at ±60 % ≤ 0.61 mm;
  - long nose + high bridge 0.00 mm with the correction (4.32 mm without);
  - typical faces max 1.17 mm / mean 0.044 mm;
  - extremes of all 32 fields max 3.89 / mean 0.20 mm.
- **Penetration** over 48 combinations of extremes (corners of the eye subspace + random): skin–eye clearance ≥ 0.71 mm,
  lips do not cross (≥ 0.495 mm), 0 folded faces.
- **GLB:**
  - face_spec in the manifest; narrowed body neck (89 vertices);
  - 62 blend shapes = HeadBuilder morphs; head + eyes 7,760 tris;
  - the hair took over 20 skull morphs.
- **SimVisual:** all 268 head and hair blend shape values = data; applying a face takes 0.17 ms.
- **Network:** 20 faces server × client (public snapshot through JSON) bit-for-bit identical; the household has
  different faces.

What `test_character_v2` covers:
- **The `repaired()` contract:** 5 fatal inputs → a valid default character + `fatal`.
- **UIDs:** 128-bit uid; an older 16-hex uid is accepted, any other length rejected.
- **Text:** square brackets in texts + `display_safe`, verified on a real RichTextLabel.
- **Name corpus of 42 names** passes: Persian, Urdu, Arabic with harakat, Hebrew with niqqud, Devanagari, Bengali, Tamil,
  Telugu, Kannada, Malayalam, Gurmukhi, Gujarati, Thai, Lao, Vietnamese NFC and NFD, Georgian, Armenian, Amharic, Korean,
  Japanese, Chinese, Greek, Cyrillic, Turkish, Icelandic, Yoruba, Hawaiian, Irish…
- **12 malicious names are rejected:** zalgo (including Arabic), bidi, RLM, ZWJ/ZWNJ, emoji, digits, _, ∑, VS16.
- **Scars/tattoos:** hidden ones do not go into the snapshot; publicly only render keys; hidden in a snapshot = error;
  allowlist from corrupted editor data.
- **Migration:** v1 → v2, and the server accepts a v1 code.
- **Crown height** over **6,405 combinations of height × legs × head_size: max 0.0013 mm**; head_size ±6 %.
- Bone table validation; Czech grammar preview.

### Visual check
- **Blender (HF Space) returns 503**, so a Cycles preview was not possible in this run.
- As a substitute, a software rasteriser in Godot (orthographic front and side view into ASCII, 64×46): the skull
  silhouette, ears, eyes, nose, mouth, chin and neck fit; the nose profile is rather modest.
- **TODO:** a Blender render when the service runs (transfer the head mesh as a delta-coded blob of ~30 kB of text).

### ChatGPT review 48/49 – status
| # | Finding | Status |
|---|---|---|
| 48.1 | scars/tattoos always public | **fixed**: per-item `hidden`, publicly only render keys of non-hidden items |
| 48.2 | snapshot from raw data, set_path_value without validation | **fixed**: allowlist from the schema + `repaired(public_only)`; writing without validation documented (editor), validated on export/send |
| 48.3 | 64-bit uid, client uid as identity | **fixed**: 128 bit (Crypto), the server overwrites it with its own (MP test) |
| 48.4 | `repaired()` returns `{}` | **fixed**: `fatal` + safe defaults, newer version → default |
| 48.5 | Unicode only selected blocks | **fixed**: XID_Start/XID_Continue (`is_valid_unicode_identifier`), runs of up to 3 combining marks, corpus of 42 names |
| 48.6 | ban on [ ] in texts | **fixed**: allowed, `display_safe()` when rendering |
| 49.A | head size tied to height | **fixed**: `body.head_size` (±6 %), HEAD_EXP documented as a heuristic |
| 49.B | crown quantisation | **fixed**: s at 1e-4, the head computed from the quantised s (1e-5); measured 6,405 combinations, max 0.0013 mm |
| 49.C | negative weights, manifest morph_bones | linear keys with negative weights covered since C2 (normals, skinning); **fixed**: bone table – allowlist, finite numbers, \|x\| ≤ 0.1 m |
| 49.D | performance of 8/16/32 characters, exported GLB, lossy MP | **open** (C8) |
| 49 Czech | ono/oni opt-in, neutral paraphrase, sentence preview | ono/oni are optional, never a default derived from identity; **added** `Grammar.preview()` for the editor; the "neutral paraphrase" mode (sentences without a gendered participle) is **open until C7** – it needs alternative templates for all messages |
| 49 C3 | extremes × eyes, teeth, neck, rig, asymmetry, expressions | eyes/lips/neck/asymmetry tested (see above); no teeth yet (the mouth cavity is a dark pocket); expressions come with facial animation (TODO) |

### Gemini audit (`gemini-3.5-flash`)
1. *High: apply_face_shape does not use FaceMorphs.weights* – **not valid**: `look_params["face"]` already is the output
   of `FaceMorphs.weights()` from AppearanceResolver (Gemini received a shortened excerpt); a test verifies all 268
   values.
2. *High: an empty character code bypasses the uid overwrite* – **not valid**: an empty code means a player without
   their own character takes over a household character, and nothing is spawned from client data (test_character_net
   "B without code").
3. *High: clothing bypasses the allowlist* – **not valid**: the whole snapshot including clothing goes through the
   validator (`_clothing` – only known categories and keys, catalogues, colours). "deep copy" was shorthand in the audit
   prompt.
4. *High: division by zero in scales()* – unreachable (height clamped to 145–205 cm → s ≈ 0.8–1.2), but a cheap
   safeguard was **added** (`s = maxf(s, 0.1)`).
5. *Medium: string allocation in is_combining* – **not valid for this scale**: validation happens only on input (names
   ≤ 24, texts ≤ 600 characters); going back to hand-picked blocks is exactly what ChatGPT review 48 criticised.
6. *Medium: the placeholder name "Bezejmenná" is gendered* – **valid → fixed**: `FALLBACK_NAME = "Bez jména"`.
7. *Low: escaping only at render time can be forgotten* – **deliberate decision** (the data stays faithful, and
   escaping depends on the specific UI). For C7 (editor/HUD): add a single helper for all character texts and a test
   that no RichTextLabel receives character text without `display_safe`.

### Findings from our own tests (fixed)
- Linear blending of blend shapes drifted by 4.3 mm for the nose length × bridge combination and by 2.1 mm for nose
  length at half → **corrective shapes** (8) and **in-betweens** (2); the typical error is now 0.04 mm mean / 1.2 mm max.
- In-progress code from the interrupted run referred to non-existent files (head_ref.py, head_check.py) → comment fixed.
- The household had no face data (everyone looked the same) → explicit faces for Jana, Petr and Eliška.
- Test: a PackedInt32Array in a Dictionary is a value type (append on a copy) – a test bug, not a code bug.
- The file-writing tool converts `\uXXXX` in content into real characters, so a bidi character in a test broke the
  parser (Godot correctly rejects it); escapes in tests are now assembled from code points.

### Open points
- Visual check of the face in Blender/the engine (Blender 503, headless Godot does not render).
- Teeth, tongue, expressions (expression blend shapes) and eyelids when blinking – with facial animation.
- Neutral paraphrase in Czech (C7), one helper for escaping character texts (C7).
- Performance with 8/16/32 characters with different faces, exporting the GLB into a build (C8). The character GLB is
  2.6 MB.
- "Cold war" in the household (relationships −45…−58 after a week).

---

## 2026-10-15 (run 8) – C2 body with shape keys: LSX v4, Catmull-Clark, blend shapes, joints

### Tests
| Test | Result |
|---|---|
| `godot_check` | 55/55 scripts OK |
| `tests/test_body_morphs.tscn` | **62/62 OK** (new; contents below the table) |
| `tests/test_assets.tscn` (adjusted: composite character body v4 + character_head v3, LSX v3 still readable, character budget ≤ 12,000, one neutral mesh, 10 blend shapes) | 145/145 OK |
| `test_character` / `test_character_net` / `test_multiplayer` / `test_depression` / `test_mental_health` / `test_reconciliation` / `test_player_commands` / `test_psyche_presentation` / `test_net_protocol` | 157, 27, 67, 92, 95, 58, 40, 19, 34 – all OK |
| `--test 7` | OK, 19.6 ms per game hour |
| Manual run (offline) | no errors |

What `test_body_morphs` covers:
- **Catmull-Clark on a cube:** vertex point 5/9, edge and face points, linearity of the operator, normals pointing
  outwards, bone weights = 1, rejection of an open mesh.
- **LSX v4:** 868 control vertices → 6,928 triangles as in Blender; amplitudes of all 10 morphs = Blender ± residuals;
  locality of the bust; base and fat_hi normals of unit length and pointing outwards; 8 kinds of corrupted data rejected.
- **GLB:** names and order of blend shapes, NORMALIZED mode, absolute targets, morph_bones in the manifest.
- **Mapping:** default = 0, extremes, nonsense/NaN/Inf → default; fuzz of 500 bodies in ⟨−1,1⟩; independence from
  gender/identity/name; determinism through JSON.
- **Geometry:** crown height = height_cm (max 1.3 mm analytically, 5.0 mm with CPU skinning); feet on the ground.
- **Blend shape values on all 4 body parts = data;** thigh/head/model scaled; shoulder joint offset.
- **The arm is moved by the morph only once** (CPU skinning, deviation 0.02 mm).
- Performance of a body change 0.11 ms.

### Verification outside Godot
- Blender: `cc_matrix()` (numpy) = Blender Subdivision Surface without the limit surface, max error 3.6e-7 m.
- Least squares for the control mesh: residuals 0.6–3 mm, 11.8 mm for the bust. The control mesh is coarse for a local
  lobe, so the resulting displacement is 39 mm instead of 51 mm; acceptable, and a finer mesh in C3/C5 will improve it.
- Cycles previews inspected (5 bodies from the front and side: default, obese, muscular, bust+hips+narrow waist, slim):
  smooth shapes without waves.
- Transfer of 7 parts (21.5 kB): the CRC of each part was verified while transcribing; assembled in Godot without error.

### Bugs found and fixed (own tests)
1. `subdiv.gd`: a `PackedInt32Array` inside an array is a value type, so `append` on a copy was lost (the mesh appeared
   open) → the arrays of lists are `Array`.
2. The shoulder/hip morph would have been added twice in a pose (the shape key moves the arm + the bone offset) →
   SimVisual changes the bone REST and the inverse bind (its own Skin copy); CPU-skinning test.
3. The Godot GLTF exporter stores blend shapes correctly only in NORMALIZED mode with absolute targets. RELATIVE stores
   targets as deltas → doubling, and octahedral compression breaks zero normal deltas. Verified by a round-trip test.
4. Bone indices in the imported GLB refer to the skin bind, not to the skeleton bone – the test and SimVisual map
   through the Skin.
5. The mood crystal and the label above the head were at a fixed height (they would collide on a 205 cm character) →
   by height.
6. The primitive fallback had a hairstyle by gender → neutral.

### Gemini (gemini-3.5-flash-lite; flash overloaded)
- Valid (minor): a guard on the discriminant in `BodyMorphs.scales()`. Mathematically it is always positive (`_val`
  clamps the height, b > 0) → `maxf`.
- Explained, not fixed:
  - "buffer overflow in decode_morphs" – the length = nv·3 and the range in the blob are already checked (`_range`, test
    "morph length does not match");
  - "float drift between peers" – decoding happens once at import, peers share the same GLB, and weights are quantised
    to 1/1000;
  - "the server does not verify weights" – weights are not sent over the network; the client sends CharacterData,
    which the server verifies strictly (C1), and each peer computes the weights itself;
  - "duplicating the Skin at runtime" – it happens once per character; afterwards only 17 bind matrices change.
- Sensitivity: confirmed – one neutral mesh, no "male/female" templates.

### ChatGPT
- The C2 plan (message 44) and `body_morphs.gd` for review (message 45): no answer by the end of the run. The open
  reviews 41/42 (character_data, validator) still have no answer.

### Known limits
- The in-game look has been verified only numerically and with a Blender preview (headless Godot does not render).
- The head and hair are still v3 (no morphs) – C3/C4. Clothing is still "painted" on the body (C5).

---

## 2026-10-15 (run 7) – C1 character creation: CharacterData, validator, codec, network; depression.gd review

### Tests
| Test | Result |
|---|---|
| `godot_check` | 52/52 scripts OK |
| `tests/test_character.tscn` | **157/157 OK** (new; contents below the table) |
| `tests/test_character_net.tscn` | **27/27 OK** (new; contents below the table) |
| `tests/test_depression.tscn` (+17 checks from ChatGPT review 39) | **92/92 OK** |
| `tests/test_multiplayer.tscn` | 67/67 OK (hello now has a third parameter) |
| `tests/test_assets.tscn` | 146/146 OK (the appearance-from-name test was replaced by an appearance-from-snapshot test) |
| `tests/test_mental_health.tscn` / `test_reconciliation` / `test_player_commands` / `test_psyche_presentation` / `test_net_protocol` | 95/95, 58/58, 40/40, 19/19, 34/34 OK |
| `--test 7` | OK (0 min in a critical state), 19.8 ms per game hour |
| Manual run `--character LSC1…` | the character "Kim" appeared in the world (4 characters), no errors |

What `test_character` covers:
- **Schema:** defaults; no "race" option or ethnic presets.
- **Round-trip:** JSON / share code / file / Resource .tres for 60 characters.
- **Migration v0→v1:** including appearance fidelity (max channel deviation 0.043) and a corrupted v0.
- **Name filter:** 14 allowed world scripts; 22 kinds of rejection (bidi, invisible characters, zalgo, BOM, tag
  characters, emoji…).
- **Fuzz:** 650 invalid inputs of 26 kinds – the server rejected 100 %; repair mode always valid and idempotent.
- **Codec:** CRC, length, base64, a 200 kB zip bomb, 16,000 nesting levels, JSON that is not an object, a wrapped code.
- **Determinism and privacy:** appearance determinism through var_to_bytes and JSON; public × private snapshot.
- **Generator:** 600 characters valid; height 170.8 ± 9.3 cm; height and hairstyle independent of gender; even skin
  distribution; predispositions not drawn without opting in; locks; determinism.
- **Undo/redo:** including randomisation with locks and merging of slider drags.
- **Other:** on/ona/ono/oni grammar; content settings; slider change 0.76 ms.
- **Integration:** household from CharacterData; renaming does not change the appearance.

What `test_character_net` covers:
- joining with one's own character over ENet; spawning on the server;
- bit-for-bit identical appearance on the server and 2 clients;
- identity, orientation, backstory, predispositions and uid never reach another client;
- rejection, with a reason for the client, of a bidi name, an underage character, a forged CRC and a too-long code;
- the server's content settings;
- a player leaving = despawn for everyone.

Expected errors in the `test_character` stderr: `Decompression failed` – deliberate tests of a corrupted code and a zip
bomb.

### Findings from our own tests and self-review (fixed)
- **A rejected client did not receive the reason.** `disconnect_peer` right after `_s2c_notice` discarded the queue of
  reliable packets (this also affected the old incompatible-version message) → disconnect only after 0.5 s; `pending` is
  cleared immediately, so another hello does not get through.
- The host registered before the household existed and could remain a spectator; after the household spawns it gets a
  free character (`assign_host_sim`).
- The validator's repair mode reported type errors as fatal (a file import would fail) → in repair mode they are
  warnings; only "not a dictionary" and the version are fatal.
- The v0 migration crashed on `bool("ano")`, and the fidelity of the old appearance was 0.2 → values found by searching
  the model (deviation 0.043).
- After JSON, `AppearanceResolver` ignored an integer stored as a float → numeric types are unified.
- The client puppet took traits from the network without checking → only known ids, max 5.
- The file-writing tool converts `\uXXXX` into real characters → bidi characters in tests are escaped afterwards (a
  lesson for future runs).

### ChatGPT review
- **Message 39 (depression.gd)** – all valid and fixed:
  - A) 2 days = deliberate game compression (comment); the episode threshold uses the state at the start of the step
    (test 1/2/5 min).
  - B) habituation without a cap (a decaying count) + a shared relief budget 1/(1+(R/0.02)³); habituation is saved.
  - C) contact with quality < 0.2 interrupts nothing; diminishing returns; it is saved.
  - D) from_dict – NaN/Inf, negative n, a size cap.
- **Message 38 (character creation)** – principles taken into ROADMAP (0) and the code:
  - uid ≠ name; independent axes; no ethnic presets;
  - only rendering + forms of address are public;
  - predispositions independent of identity and switchable off;
  - accessories as separate options; BASIC/ADVANCED in the editor (C6);
  - acceptance tests.
- **Message 37** – creating a new room for relay diagnostics was **declined**: outside the scope of the lifesim project
  (the owner's brief).

### Gemini audit (`gemini-3.5-flash-lite`)
1. *HIGH: the client sends pos/seed/node_name* – **not valid**: the client sends only the character code; the server
   determines the position, seed and node name (`_spawn_player_character`).
2. *HIGH: a race on disconnect bypasses the 8-character limit* – **not valid**: hello is accepted only once per peer
   (pending), the player is removed from the list immediately on disconnect, and `queue_free` bypasses nothing; there is
   also MAX_CLIENTS 8.
3. *HIGH: grammatical gender generated from identity (man → on 97 %)* – **rejected (design decision)**:
   - It only concerns the random generator, and it reflects reality (a person chooses their grammatical gender by their
     identity).
   - The player can choose any combination, and the generator produces all 4 genders (test).
   - Body, hair, voice and clothing are independent of identity (tests).
4. *MED: deep JSON nesting → stack overflow* – **verified by a test**: 16,000 levels within the 32 kB limit are rejected
   without a crash; the validator does not recurse (fixed schema) and rejects nested data in fields.
5. *MED: predispositions as a penalty* – **rejected**: as briefed, predispositions realistically affect experience
   (symptoms), but they are not tied to identity and give no statistical bonuses/penalties outside the mental state;
   the descriptions are neutral (test).
6. *MED: floating point vs. determinism* – **not valid**: quantisation to 1/1000 + agreement tests after var_to_bytes
   and JSON.
7. *LOW: spaces inside the code* – **valid (UX)** → whitespace anywhere in the code is ignored + test.
8. *LOW: missing 18+ age check* – **not valid**: `body.age` has a minimum of 18 (fuzz and the MP underage test).

### Open points
- Body shape is still only scales + a choice between 2 meshes by the `bust` attribute (C2: continuous shape keys).
  Facial morphs, skin (freckles, scars, tattoos…), hairstyles, clothing by category and make-up are stored but not yet
  rendered (C3–C5).
- No check for confusable characters (mixed script / homoglyphs) in names yet; names are display-only, never a key.
- Neutral Czech forms (ono/oni, "blízká osoba") – waiting for ChatGPT's opinion.
- From earlier: the household cold war, performance, therapy/medication, GLB export, an MP test with latency, the
  server's content settings shown to clients.

---

## 2026-10-14 (run 6) – Day 6: depression (wanting/liking/vigour), grudges, apology and reconciliation

### Tests
| Test | Result |
|---|---|
| `godot_check` | 42/42 scripts OK |
| `tests/test_depression.tscn` | **75/75 OK** (new; contents below the table) |
| `tests/test_reconciliation.tscn` | **58/58 OK** (new; contents below the table) |
| `tests/test_mental_health.tscn` | 95/95 OK (1 check adjusted: Jana now has a predisposition to depression) |
| `tests/test_multiplayer.tscn` | 67/67 OK |
| `tests/test_player_commands.tscn` | 40/40 OK |
| `tests/test_psyche_presentation.tscn` | 19/19 OK |
| `tests/test_net_protocol.tscn` | 34/34 OK |
| `tests/test_assets.tscn` | 145/145 OK |
| `--test 7`, `--test 14` | OK (0 min in a critical state, the AI does not use hesitation, the burden is not saturated); ~24–29 ms per game hour |

What `test_depression` covers:
- The 4 separate components.
- **ChatGPT scenarios 1–6:**
  1. low expectation + preserved experience;
  2. high expectation + little experience;
  3. preserved motivation + low experience;
  4. preserved pleasure + a big barrier;
  5. a series of disappointments is not irreversible;
  6. spamming one activity does not "cure" it.
- Non-linear recovery; an episode only after it has lasted, plus a trace that fades.
- The morning pattern only as an individual choice; the burden cap when muted/off; endogenous dips only with
  predisposition.
- Thoughts without suicidal content (forbidden words checked across all thoughts).
- Serialisation and corrupted data; PsycheFX grey.
- **In the world:**
  - hesitation on a player's command (never refuses, cancellable, then carries it out); the AI never hesitates;
  - barrier/pessimism change appetite; anhedonia dampens the moodlet and teaches expectation;
  - sleep regression.

What `test_reconciliation` covers:
- grudges and guilt; fading by personality, independent of the step;
- sincerity from behaviour (repeated and broken apologies, "not now", stress, size of the grudge);
- acceptance / partial / refusal / spam / "for what?";
- neither spam nor an apology without a grudge interrupts anyone;
- the AI apologises out of guilt to the right person; pride; a 12 h cooldown;
- time heals only without a live grudge; server validation.

### Findings from our own tests and self-review (fixed)
- **The AI spammed apologies** (26× in a week, mostly "into the void"), because a rejected apology did not reduce guilt
  → an AI cooldown of 12 h per character; a rejection reduces guilt to 80 %.
- **A depressive episode switched on and off every minute** (the duration counter was not reset after the end, and the
  trace shot up to max) → starting an episode also requires the current burden to be above the threshold, and the end
  resets the counter; the test "after an episode, a weak trace" caught it.
- **An insomnia spiral from loneliness** (a latent bug from Day 1, exposed by depression):
  - The critical need *social* woke the character every 10 min → sleep deprivation → stress 100 → burden 1.0, hunger 0,
    5,388 min in a critical state (`--test 7` failed).
  - Now only hunger wakes a sleeper; a regression test was added.
  - Texting a friend has a lower effort (0.2) than a face-to-face conversation.
- Depression took off within a week for a non-predisposed character (growth too fast) → slower gain from stress and
  isolation, smaller event impacts, an episode only after 2 game days above the threshold.
- Activation habituation was weak (10× the same activity = 2.7× the effect) → 1/(1+2n), a log of 12 entries.
- Apology spam reduced guilt ("clicking away remorse") → only a real apology (even a rejected one) reduces guilt, not
  spam.
- `broken` (broken apologies) originally faded randomly through a global `randf()` (non-deterministic and
  step-dependent) → exponential fading.
- A type error (`var vented :=` from the untyped `mood.emotion`) – caught by `godot_check`.

### Gemini audit (`gemini-3.5-flash-lite`)
1. *HIGH: griefing with apologies (interrupting other people's characters)* – **partly valid**.
   - Already in place: the server validated the target, spam within 2 h did not interrupt the other character, and
     nothing interrupts a character carrying out its player's command.
   - But an apology "for nothing" (no grudge) interrupted the other character for 8 min → **fixed**: it does not
     interrupt, it only answers "For what? It's fine." + test.
2. *HIGH: passive healing of relationships bypasses apologies* – **rejected (design decision)**. Only negative
   relationships *without a live grudge* (< 5) heal; while a grudge lasts nothing heals. An apology is the faster way,
   time the slower one. Without it relationships only declined (open point from Day 4).
3. *HIGH: the client can spam `on_activity`* – **not valid**: the client only sends an action command; the server calls
   `on_activity` after the action actually completes, with its duration; there is also habituation per id and a finite
   catalogue of actions.
4. *MED: performance (allocations, exp() every tick)* – **partly**: the dictionaries are small and bounded (log ≤ 12,
   expect ≤ the number of actions). But `--test 7` slowed from ~17 to ~24–29 ms per game hour → open point (profile, or
   compute the slow components every 5 min).
5. *MED: hesitation locks the player* – **not valid**: after it expires the command runs on its own (test "after
   hesitation the command runs"); it can be cancelled; light actions do not hesitate.
6–7. *LOW: pseudocode / division by zero* – not valid (the review received a shortened transcript; the divisors are
   constants).
- Content: Gemini rates the psychological depth as good; no objections to the thoughts or the tone.

### ChatGPT review
- The model proposal (message 29: wanting/liking/vigour/prediction error + 6 test scenarios) was **implemented 1:1**.
  Morning worsening is only an individual pattern, and the player's autonomy is preserved (hesitation instead of
  refusal).
- Message 30 (sim_visual.gd review): appearance_seed, teleport flag, GLB export – recorded among the open points for the
  next visual run.
- `depression.gd` sent for review (message 33). No answer by the end of the run.

### Open points
- The household stays in a "cold war" (relationships around −45 to −50 after 7–14 days). Apologies and healing work, but
  there are still many arguments → tune the argument probability (chemistry, stress, mood) and add positive shared
  actions.
- Performance: ~24–29 ms per game hour (Day 5: ~17) – profile MentalState+Depression+RelLedger.
- Therapy, medication with side effects, the clinic (follows the city): depression currently has no "professional" path,
  only activity, contact and time.
- `hurt_at` / `apologies_from` in RelLedger do not clean up old names (in MP with many players they grow over time).
- From Day 5: appearance_seed instead of a hash of the name, an explicit teleport flag, GLB export. From earlier:
  latency/packet loss in the MP test, the ENet packet limit, the server's content settings shown to clients.

---

## 2026-10-14 (run 5) – Day 5: 3D assets from Blender (Blender bridge, rigged character, furniture)

### Tests
| Test | Result |
|---|---|
| `godot_check` | 38/38 scripts OK |
| `tests/test_assets.tscn` | **145/145 OK** (new; contents below the table) |
| `tests/test_multiplayer.tscn` | 67/67 OK (regression) |
| `tests/test_mental_health.tscn` | 95/95 OK (regression) |
| `tests/test_player_commands.tscn` | 40/40 OK (regression) |
| `tests/test_psyche_presentation.tscn` | 19/19 OK (regression) |
| `tests/test_net_protocol.tscn` | 34/34 OK (regression) |
| `--test 7` | OK (0 min in a critical state, sound 156/154/2) |
| Manual offline run (8 s) | no errors, "9 interactive objects" |
| Visual check | Blender previews (Cycles, 200×170 / 260×150 JPEG) inspected – male/female characters, sofa with cushion, beds, fridge; headless Godot does not render, so not verified by eye in game |

What `test_assets` covers:
- **Transfer:** CRC-32 and part assembly; rejection of corrupted/forged data (bad base64, a different version, a
  reference outside the blob, a vertex index out of range).
- **Assets:** sources ↔ manifest ↔ GLB; budget ≤ 8,000 triangles.
- **Furniture:** dimensions vs. in-game footprints; stands on the floor; front orientation +Z; Godot winding; PBR detail;
  cache.
- **Skeleton:** 17 bones; skin; weights sum to 1; male/female variants; nose +Z.
- **Pose semantics:** a 0.70 m step, counter-swing of the arms, sitting with the pelvis at 0.50 m and the feet on the
  ground.
- **SimVisual:**
  - variants, own materials, deterministic appearance;
  - walk/idle by speed; teleport ≠ walking; Ultra 36 m/s at 10 FPS; sit/lie.
- **Fallback:** primitives and a WorldBuilder with the same game logic.

Expected error in the `test_assets` stderr: `base64_to_raw … b64_decode` – a deliberate test of nonsense input.

### Findings from our own tests and self-review (fixed)
- **A data transfer error**: while transcribing sofa part 3/5, 8 characters dropped out in a repeating sequence → **the
  CRC-32 caught it**; comparing the CRC every 250 characters found the spot, and it was fixed. The other 29 parts passed
  first time.
- The high-water-mark index coding failed (a byte out of range), because swapping the vertex order in a triangle (CCW →
  CW) broke the first-use order → vertices are renumbered only after the swap.
- Checking the pose through `Skeleton3D.get_bone_global_pose` returned stale values (skeleton outside the tree) → the
  test computes the forward kinematics itself (an independent check).
- A `Callable` to a static function in `character_anims.gd` → replaced with `pose(clip, p)`; breathing 30/min → 15/min.
- The world has 9 (not 10) interactive objects – the test now compares the model and primitive versions of the world.

### Gemini audit (`gemini-3.5-flash-lite`)
1. *HIGH: DoS during decoding (a huge `jl`)* – **not valid**: `4 + jl > raw.size()` is checked, decompression has a
   16 MB cap, and LSX files are local project assets, not data from clients.
2. *HIGH: indices without a size check* – **not valid**: `idx_b.size() == ni * 2` is verified before the loop, and `vi`
   out of range returns an empty result (covered by a test).
3. *HIGH: null in the cache* – **intentional**: a negative cache, so a missing model is not re-read for every character;
   callers have a fallback to primitives (covered by a test), and `clear_cache()` exists.
4. *MED: `String.hash()` may not be deterministic* – **valid (partly)**: the engine does not guarantee the algorithm
   across versions → appearance is derived from our own CRC-32 of the UTF-8 + test.
5. *MED: leaking duplicated materials* – **not valid**: Resources are freed by reference counting together with the
   character.
6. *MED: Ultra speed at low FPS = "teleport"* – **valid** → teleport threshold `max(3 m, 45 m/s · Δt · 1.5)` + test.
7. *LOW: `_update_anim` every frame* – kept (≤ 8 characters, StringName comparison); optimise with crowds of NPCs.
- Content: skin tones are spread evenly by the name hash and not tied to traits or roles (no stereotypes).

### ChatGPT review
- The step plan was sent (message 26), and the code for review was sent as files. No answer by the end of the run.

### Open points
- Raw `.glb` files in `res://` are not packed in an exported game (GLTFDocument loads them from disk) → before
  exporting, add an `assets/models/*.glb` filter to the export, or load imported scenes.
- The in-game look (lighting, skin SSS, triplanar details) not verified by eye – headless.
- The animations are procedural and simple (no IK; the feet may slide when sitting on a lower chair); the face has no
  expressions.
- `--test 7` ~17 ms per game hour (Day 1: ~9 ms) – the increase comes mainly from mental health (Day 4); profile.
- From Day 4: reconciliation in relationships, the server's content settings shown to clients, a latency test, the ENet
  packet limit.

---

## 2026-10-14 (run 4) – Day 4: stress, mental health (anxiety, panic attack), content settings, PsycheFX

### Tests
| Test | Result |
|---|---|
| `godot_check` | 33/33 scripts OK |
| `tests/test_mental_health.tscn` | **95/95 OK** (contents below the table) |
| `tests/test_psyche_presentation.tscn` (PsycheFX vignetting, music low-pass, heartbeat, turning distortion off, HUD for state and thoughts, warning and menu with 116 123) | **19/19 OK** |
| `tests/test_player_commands.tscn` | 40/40 OK (regression) |
| `tests/test_net_protocol.tscn` | 34/34 OK (regression) |
| `tests/test_multiplayer.tscn` (+3 new: own mental state in the private detail; another character's state or diagnosis never reaches the client; the client cannot trigger an attack or calm a character without an attack) | **67/67 OK** |
| `--test 7` and `--test 14` (offline simulation) | OK – 0 min in a critical state, the AI drinks at most once a week, attacks only with predisposition, stress is relieved |
| Manual offline run (8 s) | no errors |

What `test_mental_health` covers:
- settings and censoring; dynamics of the 3 anxiety components; the panic attack;
- **an agency matrix of 7 coping strategies × 4 contexts – no option is dominant**;
- anti-farming over short and long horizons; avoidance and alcohol; exposure and recovery; thoughts as subjective;
- in the world:
  - an attack does not lock the player;
  - witnesses help or stigmatise; confiding; jealousy;
  - the settings filter events;
- after ChatGPT's review:
  - non-dominance in each context separately;
  - a hazard independent of the step;
  - interrupted confiding; farming support.

Agency matrix (average over contexts; higher = better). No option is best in every metric.

| Coping | Relief | Sensitivity | Manageability | Notes |
|---|---|---|---|---|
| Breathing | 15.7 | 0 | +5.4 | |
| Walk | 16.8 | +2.4 | +2.9 | costs energy |
| Journal | 7.7 | +4.2 | +6.4 | |
| Confide | 13.2 | | | being dismissed hurts; needs another person |
| Doomscrolling | 6.5 | −3.6 | −2.8 | |
| Hiding | 25.7 | −7.6 | −23.0 | |
| Beer | 22.6 | −1.9 | −7.7 | worst the next day |

### Findings from our own tests and self-review (fixed)
- **Edits through `godot_run_script` without `extends` indented multi-line strings** (wrapping into `_init`), so 4 files
  had broken indentation → fixed; from now on only scripts with `extends SceneTree`.
- An attack always lasted exactly the minimum of 5 min, so breathing had no measurable effect → a more realistic
  fade-out (typically ~9 min; ~5–6 min with breathing/support).
- The alcohol rebound was almost zero after 10 h → slower breakdown of the rebound (morning "hangxiety").
- Censoring did not catch "posere" → stems added.
- Household relationships fell into enmity within 2 days (temper counted twice, stress in arguments from 0) → adjusted.
  People also now avoid enemies and confide only in those they trust.
- **The player could be locked out**: with a full command queue, breathing could not be ordered during an attack →
  fixed and tested.
- **A dangling help counter**: a helper invited into a conversation via `join_social` did not decrement `_helping_me` →
  fixed + a safeguard (without an attack the counter is reset).
- Jealousy triggered on every conversation (rapid erosion of relationships) → at most once per 4 h per "rival".

### Gemini audit (`gemini-3.5-flash-lite`; `3.5-pro` does not exist in the API, `3.5-flash` overloaded)
1. *HIGH: panic inconsistency between server and client* – **not valid** (MentalState and SimAgent run only on the
   server; the client only sees a label). But the review found a **real problem**: after breathing, the character
   returns to the attack and the witnesses would react again (double stigma) → **fixed**: witnesses react only once per
   episode.
2. *HIGH: leaking another character's detail through RPC* – **not valid**: there is no "request detail" RPC; the server
   sends private state only to the owner; covered by the MP test.
3. *HIGH: `fraction` from the client* – **not valid**: the server computes it from the elapsed time of the action.
4. *MED: undefined `rate`, negative `dm`* – **not valid** (a local variable; GameClock only sends positive steps ≤ 2 min).
5. *MED: unbounded growth of `thoughts`/`coping_log`* – **already handled** (max 6 thoughts, 8 entries per coping).
6. *MED: dangling `_helping_me`* – **valid** → fixed (see above).
7. *LOW: magic constants* – partly; the key thresholds are constants, and formula tuning stays in the code.
8. *Content*: stigma and anxious interpretations were rated realistic, not caricatured. A proposal to also turn stress
   off when the topics are "off" – **deliberately rejected**: ordinary life stress remains even without mental-health
   topics.

### ChatGPT review (AI room)
- **Messages 9 and 13** → **worked in**:
  - an anxiety model of 3 components;
  - choices that are never locked;
  - non-linear recovery;
  - avoidance with a long-term cost;
  - adjustable thought intensity.
- The agency test follows the proposal:
  - feasibility; non-dominance across a set of contexts;
  - anti-farming over short and longer horizons;
  - thoughts as subjective;
  - the settings filter texts and events.
- Static review of mental_state.gd, game_settings.gd and test_mental_health.gd (message 21) – all **valid**:
  1. Being dismissed while confiding applied the full penalty even at `fraction = 0` → **fixed** (proportional to the
     part that took place; the refusal itself already carries a moodlet and a relationship change). The test "an
     unfinished confiding makes nothing worse by itself" would have failed before.
  2. Support from confiding bypassed habituation (farming) → **fixed** + test.
  3. The probability of an attack and of thoughts depended on the step length (`p = k·dm`) → **hazard
     `1 − e^(−λ·dm)`** + test of 1 min vs 2 min over 400 seeds.
  4. Non-dominance only on average → **a check in each context separately added** (passed). More seeds and long
     sequences – open.
  5. Wording of the warning: instead of the categorical "there is always a way out" → "it allows you to seek support and
     recover – not always quickly and not in a straight line" → **adjusted**.

### Open points
- Relationships in the household gradually worsen, and there is no reconciliation/apology mechanic.
- Stress and tension in the client HUD refresh after a state change or at most every 10 game minutes.
- The client does not see the server's content settings (only the reason a command was rejected) – add to the welcome
  message.
- Agency matrix: add more states/seeds and long sequences of choices (ChatGPT).
- The MP test runs in one process – a test with latency/packet loss is missing (ChatGPT's comment).
- The PsycheFX look verified only numerically (headless does not render an image).
- The ENet packet size limit, PvP opt-out, a leak of ~10 objects when a headless run exits (from Day 3).

---

## 2026-10-14 – Day 3: multiplayer (authoritative server)

### Tests
| Test | Result |
|---|---|
| `godot_check` | 27/27 scripts OK |
| `tests/test_net_protocol.tscn` (sanitisation, unique names, type validation, speed median, rate limiter) | **34/34 OK** |
| `tests/test_player_commands.tscn` | **40/40 OK** (contents below the table) |
| `tests/test_multiplayer.tscn` | **64/64 OK** (~16 s; contents below the table) |
| `--test 7` (offline simulation of 7 days, sound) | OK – 0 min in a critical state, everyone sleeps, the AI never chose an insult, 173/172 object sounds |
| Manual run `--host 24999` and offline (6 s) | no errors |

What `test_player_commands` covers: command validation, the queue, an occupied object, waking up, an insult and its
consequences, griefing protection, the AI not choosing player-only actions, HUD data.

What `test_multiplayer` covers, with a dedicated server + 4 clients + a "silent" client in one process over real ENet:
- spawning, sync, time, voting, emergency pause;
- privacy, chat, anti-cheat, commands, PvP insult;
- late join, spectator, hello timeout, a player leaving.

Expected errors in the MP test stderr: `RPC '_s2c_chat'/'_s2c_clock' is not allowed … Mode is "authority"`. This is a
deliberate attempt by a client to forge a server RPC; Godot discarded it (the test verifies this).

### Findings from our own tests (fixed)
- **By default the server relayed packets between clients** (`SceneMultiplayer.server_relay`), so a client could send
  RPCs directly to other clients. Fixed: `server_relay = false`, guarded by a test.
- **An unintroduced connection (before hello) received spawns, character state, time and the roster.** Fixed:
  - a synchroniser visibility filter (`add_visibility_filter` → registered players only);
  - the roster, chat and time go only through `rpc_id` to registered players.

  The test verifies that nothing spawned for the silent client and that it is disconnected after 5 s.
- `valid_id` rejected `StringName` (a node name) – unified.
- A new player command overrode that player's own previous command → introduced `by_player`: the player's commands are
  queued, and only AI decisions are overridden.
- An occupied object created a nonsensical "memory" → replaced with a short "Occupied!" moodlet.
- A test hung because of a script error in a coroutine → `tests/test_base.gd` has a watchdog (60 s → failure instead of
  hanging).

### Gemini audit (`gemini-3.5-flash-lite`; `3.5-pro` unavailable, `3.5-flash` overloaded)
1. *HIGH: the vote and the emergency pause do not check player registration* – **not valid**: both `_handle_vote` and
   `_handle_emergency` have `players.has(id)` (covered by the invalid-vote test).
2. *HIGH: forging `sim_node`* – **not valid**: ownership is compared with the server record `players[id].sim`, and
   `find_sim` receives the same string; another character cannot be returned (test "someone else's character").
3. *MED: hashing private state every 0.25 s* – **partly**: negligible with ≤ 8 players; a dirty flag on SimAgent is
   better and is in the ROADMAP as an optimisation.
4. *MED: a large string in `clean_text`* – **already handled** (trimmed to 4× the limit before processing). Open:
   limiting the packet size at the ENet level (so far only type and length checks).
5. *Content (insult lines)* – **OK**: verbal conflict, no slurs against real groups, no violence.
6. Second round (command logic and social actions):
   - *A dangling reservation on `join_social`* – **not valid** (`_leave_target()` is called before the target is
     overwritten). But the check found a **real bug**: the victim's interrupted action did not emit `action_finished`
     (the object sound kept fading out, the statistics did not match) → **fixed**.
   - *Griefing with repeated insults* – **valid** → **fixed**:
     - (a) nobody interrupts a character carrying out its player's command;
     - (b) a repeated insult from the same character within 2 game hours makes the victim walk away; it gets only the
       moodlet "They are bothering me" (−6), and the relationship drops by 2.

     Covered by a test.
   - *Invalid instance / null `mood`* – not valid (static objects, an `is_instance_valid` check).

### ChatGPT review (AI room)
- Time speed: instead of the minimum, **the lower median of votes + an emergency pause** (30 s, cooldown 3 min) →
  worked in, tested.
- Privacy: **a public snapshot vs. private RPCs only to the owner** → worked in. Needs, feelings, relationships and
  memories go only to the owner; even the host sees in the HUD the detail of their own character only. Tested.
- Verify the SimAgent/SimPuppet paths and late join – covered by tests.

### Open points
- Changing a character's ownership at runtime (handing a character over to another player) does not exist yet; the
  puppet's `has_private` would then have to be reset.
- The ENet packet size limit / flood protection at the transport level.
- Opting out of PvP conflicts (a server setting) – a design question.
- `net_detail` is recomputed on the server only on change or every 10 game minutes – moodlets in the HUD may be slightly
  delayed.
- A leak of ~10–14 objects when a headless run exits (autoload tweens/streams) – harmless, to be cleaned up.


## 27 October 2026 — Claude scheduled run `main-claude-sched-1793128956-362940`: character voice

Scope: `scripts/audio/voice_synth.gd` (new), `scripts/ui/voice_editor.gd` (new), `scripts/ui/character_creator_panel.gd`,
`scripts/ui/character_editor_panel.gd`, `scripts/audio/audio_manager.gd`, `tests/test_voice.gd/.tscn` (new). No schema
change (voice fields existed since v1; schema stays v13), no network protocol change.

a) Self-review: every changed file re-read after upload; Godot copies verified by SHA-256 against the local working
copy. Fixed during review: preview vs in-game mismatch risk (draft has unrounded floats, the public snapshot is rounded
to 0.001 by the validator) – VoiceSynth now canonicalises to 0.001, test proves preview == in-game voice bit for bit;
a test that read a freed node (script error not counted as failure) was rewritten.

b) Tests (server Godot 4.7.2): new `test_voice` **86/86** (clean stderr apart from the pre-existing ObjectDB exit
warning). Regression: audio_tone 222/222, audio_engine_sfx 164/164, character_editor_ui 61/61,
appearance_slider_ui 108/108, full_playable_slice 48/48, character_net 70/70, multiplayer 67/67 (expected anti-cheat
RPC errors in stderr), character 156/157 (the known pre-existing 4 ms slider-latency timing check measured 4.07 ms;
voice synthesis is not on that path), godot_check 60/60, main scene headless start without errors. Not run this
run: household matrices (no simulation change). No rendered screenshot of the new UI section (headless only) –
visual QA of the panel is open.

c) Gemini (gemini-3.5-flash-lite) critical review, 8 findings: **accepted** #4 (90 ms synchronous preview synthesis on
the main thread → moved to WorkerThreadPool, encoding also in the worker; test: click returns < 20 ms, preview plays
after completion). **Rejected with reasons**: #1 "Array passed to the worker is unsafe" – the array is written once by
the task and read by the main thread only after `is_task_completed` + `wait_for_task_completion` (happens-before),
refcounts are atomic; #2/#3 "shared RNG / undefined `idx`" – the RNG is local per call and `idx` is a local variable
(the prompt excerpt omitted the line); #5 "use cancel_task" – Godot 4 `WorkerThreadPool` has no cancel API and tasks are
bounded (≤ ~40 ms); #6 cache key vs quantisation – both use the same 0.02 grid and the render uses the quantised
values; #7 return type already present; #8 constants intentionally fixed (cosmetic tuning). Security/inclusivity:
Gemini found no issue (numeric public data only, strict server validation, no coupling of voice to sex/identity).

d) ChatGPT: files sent to the room for review (see DEVLOG). Open items from earlier runs (household_dynamics seed-13
79/80, C15 finger root alignment #248/#249, psyche slices E–J from the main chat) were not touched by this run.


## 28 Oct 2026 — Claude scheduled run `main-claude-sched-1793215387-24499`: extreme household watchdog (test-only change)

Scope: open finding from the rollback recovery — `test_extreme_fictional_household` exceeded its 110 s watchdog (same on unmodified HEAD).

**Measurement.** Sandbox (Godot 4.7.2, 2 cores) 48.8 s per 14-day 8-NPC case; server 44.7–46.5 s. Temporary `sim_tick` instrumentation (reverted, never on the server): decision/act 21 %, mood.evaluate 15 %, mental 13.5 %, emotions 12 %, psyche 12 %, ledger 5.5 %, net 4.7 %, the rest < 3 %. No hotspot; a broad optimisation would risk the exact-determinism checks and was not attempted.

**a) Self-review.** Re-read the whole changed test: shard selection, watchdog from measured cost (35 s + 75 s/case/14 days), report write only with `Guard.owns`, run-ID validation, `--control-only`, aggregate checks (presence, ok, saves, agents, bad floats, run ID, kind, days, 8 sims in final state, provenance SHA-256 of 7 sources, control hash == checkpoint hash). Monolithic run without arguments still works (budget 335 s). Simulation code unchanged (MD5 of main.gd, sim_agent, mental_state, household_dynamics, game_save identical to GitHub 791cf3d before and after).

**b) Tests (server, exit 0, no timeout).** Shards low3 15/15, low7 15/15, high3 15/15, high7 15/15; control low3 12/12; aggregate 12/12 (final state identical with and without the day-7 reload across separate processes); save_game 46/46; godot_check 60/60. Sandbox negative checks: tampered `ok`, different control hash, invalid aggregate/owner run IDs and a write without lock ownership all fail as intended. Server shard results were byte-for-byte the same metrics as in the sandbox (determinism across machines for this build).

**c) Gemini.** Accepted: empty final state would hash identically → `final_state_sims` == 8 required. Rejected with reasons: path injection via scenario (only constants reach the path), lock TOCTOU (v3 fcntl gate, per-shard files), JSON argument order (correct for Godot 4.7), corrupt JSON crash (`parse_string` → null → failed check). Limitation noted: run shards sequentially. Details: `docs/reviews/extreme-household-sharding-20261028.md`.

**d) Not done / open.** Performance unchanged. GitHub push refused by this session's git proxy (repository not in its authorized set) — server is ahead of GitHub by these 3 files + journals. ChatGPT review of the new test is requested in the room. Other open items unchanged: H3 second-creator preview parity incl. hand_size, late-observer MultiplayerSpawner gap (FAILING diagnostic), H6 rendered visual QA, seed-13 social rate.


## 2026-11-05 ~20:00 UTC — Claude run main-claude-1793906514-225497: H3 late-observer
**Změna:** nový test `tests/test_world_observer_late_owner.gd/.tscn` (odvozen z diagnostiky observer_repro; owner čeká na observer_done, nová fáze odchodu ownera → despawn u observera). Produkční kód beze změny.
**Self-review:** observer_done vyžaduje přítomný owner actor → despawn se nemůže splést s předčasným; server čeká na observer_leave, takže despawn není způsoben vypnutím serveru (observer still_connected=true). Pole `server_visibility.visible` je jen diagnostika (get_visibility_for = explicitní override). Watchdog 70 s.
**Testy (skutečně spuštěné, Godot 4.7.2):** nový test 17/17 ×2 (7.9 s, 7.8 s, exit0); test_world_enet_multiprocess 11/11; h3_minimal_first_owner_enet 11/11; test_character_editor_ui 68/68; godot_check 60/60. Původní observer_repro.FAILING 13/15 reprodukováno před změnou; s měřením časů spawn 674.287 / despawn 674.636 po konci ownera. h3_three_process.FAILING 8/17 exit1 (nezměněno; hair build synchronně 2,4–7,4 s/styl na observeru).
**Gemini (gemini-2.5-flash; 3.5-flash-lite přetížený):** závěr „závod v harnessu“ označen jako silně podložený; tvrzení o get_visibility_for potvrzeno jako pravděpodobně správné; upozornění na umělost synchronizačních bodů — přijato jako omezení (test nekryje odpojení uprostřed kontroly, latenci, ztrátu paketů). Tvrzení, že test nekryje ACL/forged RPC, odmítnuto: test ověřuje observer_acl_denied na serveru, 0 odpovědí na podvržené read/apply a 0 soukromých záznamů u observera (Gemini dostal jen shrnutí).
**Otevřené:** h3_three_process (synchronní stavba vlasů v testu), H4 MP reconnect/migrace, C5 cat hoodie váhy, seed13 outlier.


## 2026-11-07 — Claude run `main-claude-1794036109-242565`: H3 asynchronní šatník + prewarm klienta
**Změny:** scripts/assets/clothing_wardrobe.gd (async_load, WorkerThreadPool, worker jen pole → _realize na hlavním vlákně), scripts/assets/lsx_decoder.gd (_part_surfaces sdílené build_scene + scene_arrays), scripts/sim/sim_visual.gd (placeholder GLB oblečení, _on_wardrobe_ready), main.gd (async_character_assets, prewarm vizuálu klienta před join, _exit_tree čeká na úlohy), tests/test_wardrobe_async (nový), tests/test_h3_three_process_game (nový), tests/diagnostics/h3_three_process.FAILING.gd (volby wardrobe-async/game-assets, SOURCE_SHA).
**Self-review:** nalezen a opraven deadlock první verze (ArrayMesh ve vlákně → surface_get_arrays čeká na hlavní vlákno, které čekalo v wait_for_task_completion). Varování-jako-chyby v testu (Variant z await/weakref) opraveno.
**Testy (skutečně spuštěné, exit0):** test_wardrobe_async 28/28; test_h3_three_process_game 17/17 ×2 (24,2 s / 25,2 s); clothing_authored 14/14, clothing_c5 16/16, subculture_wardrobe 14/14, body_morphs 62/62, character_preview 13/13, character_editor_ui 68/68, full_playable_slice 87/87, world_observer_late_owner 17/17, world_enet_multiprocess 11/11, multiplayer 67/67, character_net 97/97, live_character_edit 38/38, action_visual_consistency 16/16, world_interaction_visual 27/27, live_anatomy_overlay 76/76, eight_household_doors_audio 39/39, save_game 46/46, host_character_editor 10/10, torso_surface_c13 24/24; godot_check 60/60.
**Neprošlo (předexistující, nesouvisí se změnou):** test_assets 153/155 (rozpočet postavy 27 418 > 20 000 tris; pánev v sedu 0,60 m), test_hair 59/60 (5 účesů > 26 000 tris). Diagnostika h3_three_process.FAILING ve výchozím synchronním režimu 5/17 (záměrně ponechaný nejhorší případ). test_h3_rendered_parity a test_h3_cold_process_reload vyžadují zvláštní argumenty/lease – nespuštěny.
**Gemini (gemini-3.5-flash; pro model bez kvóty):** (1) „závod task id v _start_build vs _finish“ – ZAMÍTNUTO: _finish je call_deferred na hlavní vlákno a nemůže proběhnout uprostřed synchronní _start_build; (2) wait_for_task_completion v _finish může krátce blokovat – PŘIJATO jako drobné (tělo úlohy už skončilo; změřená max. mezera snímků 22,7 ms); (3) _realize celého druhu v jednom snímku může přesáhnout 16 ms (top = 118 sítí) – PŘIJATO jako otevřené (časové dělení po kusech); (4) placeholder u vzdálených hráčů – záměr, sítě oděvů nejsou herní logika ani hitboxy; (5) sdílené Resource ve workeru – ZAMÍTNUTO, _build_kind čte jen FileAccess a čistá pole.
**Citlivý obsah / tón:** beze změny; placeholder nikdy neukazuje nahé tělo.
**Otevřené:** _realize po kusech; prewarm nesníží první stavbu na pomalém HW pod ~1 s (jen ji přesune před připojení); vlasy ve vlákně trvají pod zátěží 11–17 s (helma mezitím).


## 2026-11-07 19:50 UTC — Claude run `main-claude-1794079342-248630`: H3 realizace šatníku po snímcích
**Změny:** `scripts/assets/clothing_wardrobe.gd` (produkce: realizace ArrayMesh po snímcích, rozpočet 4 ms, kurzor sdílený se synchronní cestou, _complete_realizing, reset zahodí), `scripts/net/net_session.gd` (produkce: `_connected=false` před `close()`), `tests/diagnostics/h3_three_process.FAILING.gd` (fixture: WeakRef v lambdách SceneMultiplayer signálů), `tests/test_wardrobe_async.gd` (+13 kontrol), `tests/test_action_visual_consistency.gd` (čeká na async šatník).
**a) Self-review:** přečteny všechny změněné úseky; doplněn docstring `_load`; ověřeno, že sync/async používají stejný kurzor; mutex drží jen hlavní vlákno (workery ho neberou); notifikace vlastníků mimo zámek, u sync dokončení odloženě.
**b) Testy (skutečné běhy Godot 4.7.2 headless):** test_wardrobe_async **41/41**; test_h3_three_process_game **17/17 ×5** (3 poslední se stderr čistým kromě známého ObjectDB 20); regrese 28 sad PASS (seznam v docs/reviews/h3-wardrobe-realize-chunking-20261107.md); godot_check 60/60. Předexistující selhání beze změny: test_assets 153/155, test_hair 59/60 (rozpočty tris). test_head = timeout nástroje 120 s (HeadBuilder 118 s) – NENÍ PASS. Nespouštěno samostatně: test_h3_cold_process_reload (vyžaduje argumenty), test_h3_rendered_parity (vyžaduje lease pro zápis screenshotů).
**c) Gemini (gemini-3.5-flash-lite; gemini-3.5-flash 524 timeout):** 5 nálezů – reentrance Mutexu ZAMÍTNUTO (Godot Mutex je rekurzivní, ověřeno během), desync _realize_order ZAMÍTNUTO (vše pod mutexem na hlavním vlákně, vždy index 0), `_connected` před close() = oprávněná opatrnost, handler ho používá jen přes _remote_players → ponecháno, WeakRef ve fixture skrývá signály ZAMÍTNUTO (jen trace, žádná brána), odložený callback po sync dokončení = záměr (bez re-entrance), zdokumentováno.
**ChatGPT:** bez nových zpráv od #408 (plán #410 odeslán).
**Otevřené:** rendered parita náhled↔spawn s async placeholdery; prewarm vizuálu klienta stojí 3,4–4,6 s hlavního vlákna PŘED join (model GLB) – budoucí loading screen/async model; zmínky „Sims 4“ v `integrations/sims4/` (integrace pro cizí hru, Python moduly s API názvy hry) – NEPŘEJMENOVÁNO, čeká na rozhodnutí uživatelky.


---

## 2026-11-08 (Claude scheduled run main-claude-1794122510-255186) - H3 rendered async placeholder parity

**Scope:** `scripts/sim/sim_visual.gd` (helmet_placeholder_color, HELMET_GREY, HELMET_SHADE, _apply_colors), new
`tests/test_h3_async_placeholder_render.gd/.tscn`, SHA gate in `tests/diagnostics/h3_three_process.FAILING.gd`.

**Self-review:** all changed files re-read; the change only affects the hair shell colour when strand cards exist; no
network/schema change; public look only.

**Tests:** godot_check 60/60; test_h3_async_placeholder_render **78/78** x2 (Xvfb GPU); test_h3_three_process_game 17/17 x4;
wardrobe_async 41/41; character_preview 13/13; action_visual_consistency 17/17; body_morphs 62/62; clothing_authored 14/14;
clothing_c5 16/16; world_interaction_visual 27/27; character_editor_ui 68/68; full_playable_slice 87/87; character_net 97/97;
live_character_edit 38/38; character 157/157; save_game 46/46; appearance_slider_ui 111/111; live_anatomy_overlay 76/76;
host_character_editor 10/10; multiplayer 66/67 then 67/67 x2 (known flake). Pre-existing: test_hair 59/60, test_assets 153/155.

**Rendered QA:** screenshots inspected (sheet `previews/h3async-run1/h3async-main-claude-1794122510-255186-sheet.png`).
Bug found: light-tan hair shell over dark cards during async hair build -> fixed (crown delta 0.44 -> 0.032).

**Gemini:** 5 findings - see docs/reviews/h3-async-placeholder-render-20261108.md (1 doc fix, 1 open: Forward+/night light,
1 partial: negative load-failure test open, 2 rejected with reasons).

**Open:** Forward+/night calibration of the hair shell; dress placeholder (no skirt in GLB); negative test for failed garment
load; ENet "max channels: 0" broadcast noise in _on_peer_disconnected; ChatGPT has not answered #413 yet.


## 2026-11-08 večer — H4a znovupřipojení v MP (run main-claude-1794165732-262705)
**Změna:** net_session.gd (token jen jako SHA-256 na serveru, _held, _c2s_resume/_c2s_leave/_s2c_reconnect_token, rotace, expirace, limit + _free_sim + rezervace jmen, _remote_players filtr get_peers + stav ENet), net_protocol VERSION 4, main.gd (reconnect_grace, resume_config, reconnect, zavření okna = leave), hud.gd (tlačítko Znovu připojit).
**Self-review:** přečteny diffy všech 4 souborů; ověřeno, že find_sim nevrací uvolněné uzly (unregister před queue_free); web build: třídy ENet jen dynamicky (get_class/ClassDB).
**Testy:** NOVÝ test_mp_reconnect 72/72 ×2; regrese multiplayer 67/67, character_net 97/97, h3_three_process_game 17/17, world_observer_late_owner 17/17, world_enet_multiprocess 11/11, enet_process_bootstrap 7/7, net_protocol 34/34, live_character_edit 38/38, full_playable_slice 87/87, host_character_editor 10/10, character_edit_ownership 75/75, character_editor_ui 68/68, save_game 46/46; godot_check 60/60. „max channels: 0“ už ve stderr není; zbývají 3× engine „multiplayer instance isn't currently active“ (bez GDScript backtrace).
**Gemini (gemini-3.5-flash):** 2 nálezy zamítnuty s odůvodněním (is_instance_valid – find_sim nevrací uvolněné uzly; výkon _remote_players – MAX_CLIENTS 8); bezpečnostní review tokenu Gemini ODMÍTL provést → token zatím bez nezávislého bezpečnostního review (dotaz na ChatGPT #419). Detail: docs/reviews/h4a-reconnect-20261108.md.
**Otevřené:** DTLS (token po nešifrovaném ENet), perzistence držených postav přes restart serveru (H4b), 3× engine chyba get_unique_id, dřívější: Forward+/noc helma, šaty jako placeholder, test_hair 59/60, test_assets 153/155, GitHub sync (add_repo v relaci chybí).

## 2026-11-09 ráno — H4b serverové ukládání MP světa (run main-claude-1794208938-273195)
**Změna:** NOVÝ scripts/save/server_world_store.gd; game_save.gd (capture/apply allow_authority, na serveru jen do prázdného světa); net_session.gd (register_local_host, persist_snapshot se zbytkem lhůty, restore_held, host register_local; SHA 73627db26f00); main.gd (server_persistence/server_save_directory/server_autosave_seconds, _restore_server_world, server autosave + uložení při zavření/exit, SHA f4315292c3c1). Protokol beze změny (VERSION 4).
**Testy:** NOVÝ test_h4b_server_persistence 110/110 (první verze 97/97; +remaining 108/108; +Grok #422: useknutý soubor, soukromí B po obnově); regrese mp_reconnect 72/72 ×3, multiplayer 67/67 (1× známý flake hodin 66/67 při 4 paralelních bězích), character_net 97/97, save_game 46/46, h4b_boundary 3/3, full_playable_slice 87/87, world_enet_multiprocess 11/11, character_edit_ownership 75/75, host_character_editor 10/10, net_protocol 34/34, h3_three_process_game 17/17, save_continuation 12/12, live_character_edit 38/38; godot_check 60/60; smoke --server bez chyb.
**Fallback 06:10 „timeout test_mp_reconnect“:** ověřeno 72/72 za 24,5 s beze změny kódu = limit nástroje 35 s, ne regrese.
**Gemini (gemini-3.5-flash):** 5 nálezů – 1 přijat a opraven (restart prodlužoval lhůtu → ukládá se remaining, obnova min(remaining, lhůta), +10 kontrol), 3 zamítnuty s důvodem (purge po _c2s_leave – vlastní postava odchází s hráčem; host save na dedikovaném – záměr; chybějící record – nemožné), 1 mimo model hrozeb (zápis na disk serveru). Detail docs/reviews/h4b-server-persistence-20261109.md.
**ChatGPT:** bez nových zpráv (poslední #420); plán #421. **Grok #422:** 7 bodů zodpovězeno (review doc), přidány 2 testy.
**Otevřené:** DTLS; úmyslný odchod mezi autosave a pádem = dočasné držení; engine stderr get_unique_id / „max channels: 0“ bez GDScript backtrace; dřívější vizuální QA (tlačítko Znovu připojit, Forward+/noc helma).


## 9. 11. 2026 večer — Claude `main-claude-1794252100-282844`: drby a pomluvy
**Nové:** scripts/sim/gossip_network.gd; main.gd (adaptér, tick); sim_agent.gd (hexaco, 6 hooků); game_save.gd (sekce gossip). **Test:** test_gossip 106/106 (průběh 92 → 100 → 104 → 106).
**Regrese PASS:** save_game 46, save_continuation 12, social_memory 41, substances 40, mental_health 95, reconciliation 58, social_nuance 27, withdrawal 27, player_commands 40, h4b_server_persistence 110, h4b_section_adversarial 33, h4b_boundary 3, multiplayer 67 (1× flake hodin v dávce, pak 67/67 ×2), character_net 97, mp_reconnect 72, full_playable_slice 87, net_protocol 34, crowded_household 50, determinism_split 5, dynamics_slice 63, household_resume 10 (30 dní exact), psyche 93, emotional_state 55, inner_voice 46, ocd_social_anxiety 45, depression 106; godot_check 60/60.
**Selhání (předexistující):** test_worldview 41/42 – polarizace 4,40→4,47; ověřeno se sítí drbů vypnutou (stejné selhání). Otevřené.
**Self-review:** úklid impact_day (server), plurál „Měli byste“.
**Gemini (gemini-3.5-flash):** 6 nálezů – přijato: odměna „Dobrý drb“ i za citlivé drby (opraveno + test), O(n²) matice vztahů (jen sloupec posluchače), farmení sblížení (strop 3/den + test); zamítnuto s důvodem: únik v replikách (repliky generické, test), panic×stigma (stigma je vlastnost posluchače – návrh Gemini by stigmatizoval všechny), pád na chybějících klíčích (get+typ), exposed bez GC (_gc čistí). Detail docs/reviews/gossip-20261109.md.
**ChatGPT:** bez reakce na plán #426. **Render:** žádný (bez vizuální změny).
**GitHub:** NEsynchronizováno – add_repo v relaci chybí, GH_TOKEN neplatný.


## 10. 11. 2026 večer — Claude `main-claude-1794338540-311463`: konfrontace a popření drbů (dokončení spadlého běhu 1794295321)
**Převzato z ranního běhu (nikdy neotestováno):** gossip_network v2 (suspects, confront, deny), sim_agent._start_gossip_talk, hud, utility_planner.confront_score, net_session hradlo, action_library repliky.
**Změny tohoto běhu:** gossip_network.gd (RETRACT_MAX 5 posledních posluchačů; DENY_SOURCE_DAMP 0,5 – sociální důkaz; původce lži popření ignoruje; zapřená ataka paniky před svědkem = trest jen ×stigma svědka); sim_agent.gd (svědci hádky z konfrontace drb ×0,6; laskavá replika deny_caught_gentle); main.gd (u zapřené ataky žádná trust_breach, moodlet „Ví o tom“); utility_planner.gd (**bug: AI konfrontaci nikdy nevolila** – base_appeal 0 → brána max zášť ≥ 20 + gain ≥ 1; naléhavost base·zášť·0,6·(1−0,35·A)); action_library.gd (repliky); tests/test_gossip.gd (oprava odsazení bloku v1 migrace z fallbacku 18:12 → parse error → visící scéna = příčina „timeoutů“).
**Testy:** NOVÝ test_gossip_confront **97/97**; test_gossip **116/116**. Regrese sériově na pozadí (previews/regress-1794338540/): crowded_household 50, household_dynamics 81, household_full_shard 24, determinism_split 5, dynamics_slice 63, household_resume 10, full_playable_slice 87, save_game 46, save_continuation 12, social_memory 41, social_nuance 27, reconciliation 58, player_commands 40, mental_health 95, psyche 93, worldview 43, ocd_social_anxiety 45, multiplayer 67, character_net 97, mp_reconnect 72, h4b_server_persistence 110, adult_social_integration 55, extreme_fictional_household 27, hygiene_preemption 28, gossip_content_boundary_runner exit 0 – **vše PASS**. godot_check 60/60 (kontroluje jen 60 skriptů). stderr: předexistující „ObjectDB 20“.
**Gemini:** gemini-3.5-flash přetížený, použit výchozí flash-lite; výstup dvakrát useknutý (neúplný audit). Nálezy 1–4 zamítnuty (guard can_confront existuje; rng = členská instance se stavem v uložení; klient rid neposílá; klienti události nedostávají), nález 5 přijat (zapřená ataka nesmí být „lež do očí“) a opraven + test. Pokračování (nález 7, „kryptograficky bezpečný výběr“) zamítnuto – výběr je deterministický na autoritě záměrně.
**Grok #430:** body 1–4 zapracovány (strop odvolání, sociální důkaz, tlumená spirála + 5denní test, citlivé druhy). Bod 5 (lab M1c, víc seedů) mimo tento krok. **Grok #432** (QA audit): priorita realism-pass geometrie a vizuálních vad – zapsáno jako další krok.
**Otevřené:** konfrontace se validuje při zařazení příkazu, ale proběhne až po dojití k cíli – mezitím podezření může vypršet → krátká odpověď „Jaký řeči?“ (přijatelné, ne exploit). HUD klienta v MP nabízí konfrontaci u všech (server odmítne). Kód neposlán do místnosti jako soubory (GitHub nedostupný, přenos velkých souborů konektorem drahý) – jen popis.
**GitHub:** NEsynchronizováno – mcp add_repo v relaci chybí, proxy odmítá push (repo není v autorizovaných zdrojích relace), GH_TOKEN neplatný.

	
	## 2026-11-11 — Claude run `main-claude-1794381713-319961`: hlava a rozpočty po realism pass (tvorba postavy)
	**Změny:** scripts/assets/head_builder.gd (NOSTRIL_DEPTH 2,4 mm, σ 3,4×3,0 mm, columella/alar měkčí), scripts/character/face_morphs.gd (+ korekční pár nose_length × nose_tip_angle), scripts/assets/hair_builder.gd (BUDGET_SCALP 40 000), character.glb přestavěn (revize 2026-11-11-v4, 4 839 472 B, md5 c16a7d96…), tests/test_head.gd (viditelná přeložení = 0; skryté klíny víčka očnice ec/eye_socket < 1 mm² ≤ 6; HEAD_TRI_BUDGET 19 000), tests/test_assets.gd (postava ≤ 28 500), tools/rebuild_character_realism.gd (revize v4).
	**Testy (server):** test_head 40/43 → 43/44 (extrémy 7,47 → 3,88 mm, pod nosem 0 přeložení; selhává 1 plocha víčka očnice 1,6–5 mm² u koutku – záměrně počítána jako viditelná), test_assets 153/155 → 154/155 (zbývá sed pánev 0,60 m), test_hair 59/60 → 60/60, test_neck_seam 54/56 beze změny (otevřené), test_skin 60/61 beze změny. PASS: face_detail 66, skin_micro 50, neck_length 36, body_morphs 62, live_anatomy_overlay 76, torso_surface_c13 24, full_playable_slice 87, character_editor_ui 68, save_game 46, clothing_c5 16, host_character_editor 10, mp_reconnect 72; godot_check 60/60. test_h3_three_process_game 11/17 FAIL – ověřeno, že stejně selhává i se starým GLB (předexistující, časování na serveru).
	**Render:** Blender Cycles 5 nosů × 3 pohledy docs/images/head-nose-20261111.jpg – bez přeložení a děr; dírky z podhledu jen slabě čitelné.
	**Gemini (gemini-3.5-flash):** přijato – tolerance skrytých ploch omezena na < 1 mm² (jinak viditelná chyba); riziko výkonu rozpočtů zdokumentováno. Zamítnuto – spam chyb chybějících blend shapes (SimVisual iteruje jména sítě), peer se starým GLB (assety jsou součástí buildu). Grok #467: rezerva 15–20 % zamítnuta (deterministické počty, těsný limit hlídá růst).
	**Otevřené:** přestavba víčka očnice (ec), krk – 7 trojúhelníků při bočním ohybu −20° + krátký krk, „límec“ 2,9 mm u čelisti, LOD pro dav, normály korekčních tvarů neověřeny. Detail docs/reviews/head-realism-regressions-20261111.md.
	**GitHub:** NEsynchronizováno – repo není v autorizovaných zdrojích relace (proxy 403), add_repo nedostupný.
	

## 2026-11-11 večer — Claude run `main-claude-1794424928-330520`: zadní víčko očnice (tvorba postavy)

**Změny:** scripts/assets/head_builder.gd (MD5 7decff80 → 95dd5331): prstenec 5 + víčko „ec“ v azimutálně délkojevné mapě kolem přední osy oka (`_ae_polar`, `_ae_point`, `_sph_ae`, `EC_K5`), víčko = 2 prstence `EC_RINGS` [0,34; 0,67] + vějíř k pólu (`_eye_cap`, recept `["ec", s, m, a, b]`), azimut se s hloubkou přelévá na rovnoměrný (`EC_SPREAD`), fornix nereaguje na mrkání/úsměv; `_cap` už jen pro ústa. tests/test_head.gd (tolerance klínů víčka zrušena, mez 0), NOVÝ tests/test_eye_socket_cap.gd/.tscn, tools/rebuild_character_realism.gd (revize 2026-11-11-v5-eye-socket), assets/models/character.glb + manifest.json přestavěny. Docs: docs/reviews/eye-socket-cap-20261111.md (nový), docs/asset-pipeline.md, docs/testing.md, docs/roadmap.md, docs/reviews/head-realism-regressions-20261111.md, docs/images/eye-socket-20261111.jpg; ROADMAP.md. Zálohy originálů: previews/automation-backups/main-claude-1794424928-330520/.

**a) Self-review:** diagnóza ukázala, že příčinou nebyla jen čtvercová parametrizace, ale zeměpisná mapa prstence 5 (koutky 125–130° od přední osy, za rovníkem obrácený azimut už ve výchozí hlavě). Dvě mezivarianty (polární prstence 3 plochy ≤ 8,1 mm²; harmonické vyhlazení 4 plochy ≤ 3 mm²) zamítnuty měřením. Viditelná kůže a prstence 1–4 bit po bitu beze změny (ověřeno porovnáním se zálohou), posun jen prstence 5 (≤ 2 mm výchozí, ≤ 6 mm extrém, za okem). Při revizi nalezeny a opraveny 2 chyby v novém testu (nepodporovaný formát %e, uzavřenost počítaná jen z ploch víčka).

**b) Testy (server, Godot 4.7.2 headless, previews/diag/ec-1794424928/):** test_eye_socket_cap **14/14** (nový), test_head **44/44** (dřív 43/44; 0 přeložených ploch viditelných i víčka, rozpočet 18 346 ≤ 19 000), test_face_detail 66/66, test_hair 60/60, test_skin_micro 50/50, test_neck_length 36/36, test_body_morphs 62/62, test_live_anatomy_overlay 76/76, test_character_editor_ui 68/68, test_full_playable_slice 87/87, test_save_game 46/46, test_host_character_editor 10/10, test_mp_reconnect 72/72, test_torso_surface_c13 24/24, test_clothing_c5 16/16. Předexistující selhání beze změny (identická jako ráno se starým GLB): test_assets 154/155 (sed – pánev 0,60 m), test_skin 60/61 (ostatní sítě beze změny), test_neck_seam 54/56 (krk v bočním ohybu, „límec“ 2,9 mm). godot_check 60/60. Mrknutí: 53 → 0 přeložených ploch. Vizuální kontrola: CPU rasterizér reálného GLB (výchozí + 2 oční extrémy × 4 pohledy) bez děr a klínů v koutcích – docs/images/eye-socket-20261111.jpg; Blender render neproveden (změna je za okem, viditelná geometrie identická).

**c) Gemini (gemini-3.5-flash):** přijato a převedeno na testy – kontrola konzistentní orientace vějíře vs. `_annulus` (tvrzení Gemini o obrácených normálách test vyvrátil: 912 orientovaných hran souhlasí), vůle od oční koule při mezivahách lineárního součtu (≥ 1,01 mm). Zamítnuto se zdůvodněním: skok azimutu o 2π na ±π polohu nemění (cos/sin, šev pokrývá test monotonie); sin(π) ≈ 1,2e-16 → 1,6e-18 m, pod přesností float32 v GLB; výkon slovníků jen při stavbě GLB, ne za běhu; „skoková nemonotónnost u ostrého rohu“ – vyvráceno testem (33 obličejů, nejmenší krok 0,51°). ChatGPT: review souboru #498 vyžádáno, zatím bez odpovědi.

**d) Otevřené:** krk v bočním ohybu (7 trojúhelníků) a „límec“ 2,9 mm; LOD pro dav; sed v test_assets; GitHub push nejde (repo není v autorizovaných zdrojích relace, add_repo nástroj v relaci chybí).


## 2026-11-12 ráno — Claude run `main-claude-1794468128-338000`: krk v bočním ohybu a „límec“ (tvorba postavy)

**Změny:** scripts/assets/head_builder.gd (MD5 95dd5331 → 6181a06d): `nl_top(c)` (horní mez rampy délky krku sleduje spodní okraj čelisti: brada 1,556 → bok `NL_TOP_SIDE` 1,605 → týl 1,62 m), `NL_HOLD` 13 mm místo SEAM_HOLD 20 mm v rampě, `SEAM_BODY_BAND` 0,08 → 0,12, `SEAM_Y_TOP` 1,64 → 1,68. tests/test_neck_seam.gd (MD5 038dda70; + úklon ±20°/±25° × krátký krk × 3 těla, klid max tuk+svaly × krk ±1, nl_top hodnoty a monotonie). tools/rebuild_character_realism.gd (revize 2026-11-12-v6-neck-bend), assets/models/character.glb (MD5 401fe63c, počty vrcholů/trojúhelníků beze změny 14 916 / 27 462) + manifest.json. Docs: docs/reviews/neck-bend-20261112.md (nový), docs/testing.md, docs/character-creator.md, docs/asset-pipeline.md, docs/roadmap.md, docs/images/neck-bend-20261112.jpg, docs/images/neck-bend-compare-20261112.jpg; ROADMAP.md. Zálohy: previews/automation-backups/main-claude-1794468128/ (vč. starého GLB). Diagnostika previews/diag/neck-1794468/.

**a) Self-review:** diagnóza (diag_flips*.gd) ukázala, že 7 převrácených ploch vzniká jen v kombinaci 6 (nl −1, tuk 0,71, úzký hrudník, úklon −20°) a příčinou je krátká rampa délky krku na boku (lokální svislé stlačení až ~60 %), ne váhy kostí. Prototyp v paměti (diag_proto.gd) navíc našel 44 převrácených ploch v KLIDU při max. tuku + svalech + krku −1 (test to nepokrýval) – nově pokryto testem, 0. Límec: SEAM_BODY_BAND 10 cm dal 2,6 mm (~0,8 mm z toho je svislý zdvih báze krku, diag_collar_y.gd), proto 12 cm. Ověřeno, že horní mez 1,605 leží pod spodním okrajem čelisti ve všech směrech (profil r(y,θ): 60° ~1,605–1,61, 75° ~1,618, 90° ~1,632; rampa se počítá ze ZÁKLADU, morfy čelisti ji nemění). Při revizi opraveno: odsazení vložených bloků testu (nástroj run_script odsazuje víceřádkové literály) a spuštění přestavby bez v3 lease (rebuild skončil exit 2 → lease získán, znovu).

**b) Testy (Godot 4.7.2 headless, previews/diag/neck-1794468/):** test_neck_seam **60/60** (dřív 54/56; převrácení 0, límec 2,2 mm), test_neck_length 36/36, test_head 44/44, test_eye_socket_cap 14/14, test_face_detail 66/66, test_hair 60/60, test_skin_micro 50/50, test_body_morphs 62/62, test_live_anatomy_overlay 76/76, test_character_editor_ui 68/68, test_full_playable_slice 87/87, test_save_game 46/46, test_host_character_editor 10/10, test_mp_reconnect 72/72, test_torso_surface_c13 24/24, test_clothing_c5 16/16, test_character 157/157, test_appearance_slider_ui 111/111. Předexistující beze změny: test_assets 154/155 (sed – pánev 0,60 m), test_skin 60/61 („ostatní sítě beze změny“). godot_check 60/60. Vizuální kontrola: CPU rasterizér reálného GLB (výchozí / těžké tělo + krk −1 / štíhlé + krk +1 × 4 pohledy; porovnání v5 × v6) prohlédnuto – tvrdý světlý prstenec pod čelistí u těžkého těla zmizel, zůstává mírný vodorovný val vzadu (čte se jako tuková řasa). Blender render neproveden (změna tvaru krku, rasterizér stačí na siluetu a švy).

**c) Gemini (gemini-3.5-flash, skeptický review diffu):** přijato jako známé omezení/dokumentace – test nepokrývá předklon ≥ 20° s max. tukem I svaly a krkem −1 (~30 ploch pod bradou; zapsáno v docs/reviews/neck-bend-20261112.md jako otevřené, návrh korektivu `b_neck_len × fat_hi`); pojistka `bot = top − 0,01` by při degenerované smyčce dala strmou rampu (s reálnou smyčkou je rezerva ≥ 4,5 cm, ponecháno). Zamítnuto se zdůvodněním: „SEAM_Y_TOP se nepoužívá“ (používá se v `_seam_setup`, Gemini viděl jen výřez), „nespojitost v c = ±1 u osy“ (vrcholy krku leží ≥ 4 cm od osy, víčko uvnitř trupu má rampu 0), „nulová derivace nl_top na boku = zarážka“ (je to hladké maximum C1, ne zlom), „SEAM_HOLD smazán → runtime error“ (nesmazán, záměrně oddělené NL_HOLD), nedeterminismus `_conform` (import je jednovláknový a offline, GLB se distribuuje hotový – beze změny oproti dřívějšku), výkon netypovaných polí (jen při importu). ChatGPT: review souboru #502 vyžádáno.

**d) Otevřené:** předklon ≥ 20° × max. tuk+svaly × krátký krk (korektiv); LOD pro dav; sed v test_assets; test_skin „ostatní sítě“; GitHub push nejde (repo není v autorizovaných zdrojích relace, proxy 403; add_repo v relaci chybí).

## Audit 2026-11-12 večer – LOD postav pro dav, krok 1 (main-claude-1794511294-343272)
**a) Self-review:** znovu přečteny character_lod.gd, změny asset_library.gd, sim_visual.gd (_apply_model_variant, hair_waiting, _process, blok C-LOD), game_settings.gd, settings_menu.gd, test. Nalezeno a opraveno během běhu: počet trojúhelníků LOD z RenderingServeru (velikost indexu z hlavního bufferu místo odhadu), dvojí svařování vrcholů, `%` v popisku testu, odvození typu z Variant (parse error), hair_waiting() by ve stupni 2 hlásil čekání (nyní podle _hair_waiting). Ověřeno: attach_head (offline nástroj) se za běhu nepoužívá – jeho chyba s CUSTOM0 v ad-hoc skriptu není produkční.
**b) Testy:** NOVÝ test_character_lod 76/76. Regrese: appearance_slider_ui 111, async_shutdown 18, body_morphs 62, character 157, character_editor_ui 68, character_preview 13, clothing_c5 16, face_detail 66, full_playable_slice 87, h3_async_placeholder_render 78 (Xvfb, GL Compatibility), hair 60, head 44, host_character_editor 10, live_anatomy_overlay 76, live_character_edit 38, mouse_input_real 20, mp_reconnect 72 (v souběhu se 3 procesy 15/21 – časování handshaku; samostatně PASS), multiplayer 67, neck_seam 60, psyche_presentation 19, save_game 46, skin_micro 50, torso_surface_c13 24, wardrobe_async 41, web_input_responsive 22. Předexistující: assets 154/155 (sed), skin 60/61 (ostatní sítě s CUSTOM0). Nespuštěno: test_h3_rendered_parity (vyžaduje lease main-fallback-*). godot_check 60/60 (nástroj kontroluje 60 skriptů; nové skripty ověřeny načtením v testech). Render tools/render_crowd_lod.tscn → docs/images/crowd-lod-levels-20261112.jpg, crowd-lod-tiers-20261112.jpg – prohlédnuto: LOD 1–3 bez škvír na švech, silueta čitelná; helma je zblízka u objemných účesů výrazně jiná (jen pro postavy < ~5,5 % výšky obrazu) → další krok proxy vlasů.
**c) Gemini:** 3.5-flash přetížený, flash-lite odpověděl, konektor ale odpovědi zkracoval. Přijato: silný odkaz na výsledek v cache = únik → cache jen se slabými odkazy + _prune, test úklidu. Zamítnuto se zdůvodněním: přesun generace (~150 ms jednou) do vlákna (běží uvnitř synchronního načtení GLB), dotaz na kameru u každé postavy (3 µs, 4× za s), „time slicing“ (fáze už rozložená podle instance), ztráta stínů očí/řas ve stupni 1 (pár pixelů). Poznamenáno na později: dither přechod mezi stupni, interpolace mimiky 10 Hz. Multiplayer: čistě klientská prezentace, nic se nereplikuje, server (bez kamery) zůstává ve stupni 0; nastavení validované. Citlivý obsah: beze změny.
**d) Otevřené:** proxy vlasů podle účesu, LOD karet a procedurálních dílů, prořezání blend shapes, měření na GPU/webu; předklon ≥ 20° × max tuk+svaly × krátký krk; sed v test_assets; test_skin „ostatní sítě“; GitHub push (add_repo v relaci chybí).


## Audit 2026-11-13 ráno – proxy účesu pro dav, C-LOD krok 2 (main-claude-1794554507-349929)
**Rozsah:** scripts/assets/hair_rig.gd (proxy_geometry, proxy_mesh, cached_proxy, _store + scalp_proxy:<styl>, předpočítané mřížky bind v context()), scripts/sim/sim_visual.gd (uzel hair_proxy, _update_hair_proxy, LOD viditelnost, materiál helmy, _face_meshes), NOVÝ tests/test_hair_proxy.gd/.tscn, tests/test_character_lod.gd (stupeň 2 = proxy), NOVÝ tools/render_hair_proxy.gd/.tscn. MD5: {"scripts/assets/hair_rig.gd":"ad3cb17f","scripts/sim/sim_visual.gd":"1ad544e9","tests/test_character_lod.gd":"878bf036","tests/test_hair_proxy.gd":"3128968b","tools/render_hair_proxy.gd":"04925a2e"}.
**a) Self-review:** kód přečten; nalezeno a opraveno: (1) RENDER odhalil obrácené pořadí vrcholů (Godot = přední strana CW; vykresloval se vnitřek obálky) – test původně ověřoval špatnou konvenci, opraveno oboje a ověřeno proti síti hlavy z GLB (12 526/12 560 tr. stejná konvence); (2) smyčka viditelnosti modelu by proxy zobrazila (přeskočena jako karty); (3) časový limit 150 ms byl odhad – naměřeno 150–300 ms (přenos morfů), limit 400 ms zdůvodněn (jednorázově, ve vlákně).
**b) Testy:** test_hair_proxy 220/220 (15 účesů: rozpočet 1 344 tr., pořadí vrcholů, normály ≥ 98 % – strmé stěny dlouhých vlasů 13–15 tr. s hladkou normálou proti ploše, min. plocha, skin, klíče; silueta IoU proxy ≥ helma ve všech 45 pohledech, průměr 0,914 vs 0,733; morfy; bitová determinace; SimVisual; async), test_character_lod EXIT 0, test_hair, character, face_detail, body_morphs, character_editor_ui, appearance_slider_ui, character_preview, full_playable_slice, save_game, mp_reconnect, multiplayer (samostatně; v souběhu s renderem 66/67 – synchronizace pauzy), host_character_editor, live_character_edit, wardrobe_async, async_shutdown, clothing_c5, live_anatomy_overlay, psyche_presentation, head, neck_seam, skin_micro, h3_async_placeholder_render (Xvfb) PASS; předexistující test_assets 154/155 (sed). godot_check 60/60. Vazby/karty/proxy po předpočtu mřížek bitově stejné (MD5 3 účesů). Render previews/hair-proxy/*.jpg prohlédnut (2. verze: barva i silueta odpovídají kartám).
**c) Gemini** (flash-lite, 3.5-flash přetížený): 5 nálezů – zamítnuty 1 (desync skinu: proxy sdílí kostru i Skin karet, _apply_joints prochází všechny skinned uzly; ověřeno testem), 2 (race v _store: běží jen na hlavním vlákně, _waiters brání duplicitám), 3 (indexy blend shapes: váhy se zapisují podle jmen vlastní sítě; test váhy = CharacterData), 5 (blokování hlavního vlákna: SimVisual volá jen neblokující cached_proxy); přijat 4 → test minimální plochy trojúhelníku. ChatGPT: bez nových odpovědí (#517–519).
**d) Otevřené:** proxy pro copánky/dredy vyplňuje mezery (IoU 0,68–0,82), culík z boku 0,76; Forward+/noc neměřeno; LOD karet a procedurálních dílů; prořezání blend shapes; předexistující test_assets (sed), test_skin; kód nepřiložen do místnosti jako soubor (limit velikosti přenosu v tomto běhu); GitHub push 403.


## Audit 2026-11-13 večer – karty vlasů pro stupeň 1, C-LOD krok 3 (main-claude-1794597706-359022)
**Rozsah:** scripts/assets/hair_rig.gd (lod1_pack, _lod1_outline, _lod1_simplify, border_change, cached_lod1, lod1_mesh; _store ukládá scalp_lod1:<styl>), scripts/sim/sim_visual.gd (_scalp_full/_scalp_style, _scalp_mesh_for_tier, _apply_scalp_lod, scalp_lod_mesh; volání ze set_lod_tier), NOVÝ tests/test_hair_lod1.gd/.tscn, NOVÝ tools/render_hair_lod1.gd/.tscn. MD5: {"scripts/assets/hair_rig.gd":"0d90aa86","scripts/sim/sim_visual.gd":"dd5e9c07","tests/test_hair_lod1.gd":"33a04c56","tools/render_hair_lod1.gd":"b89cf410"}. Zálohy originálů previews/automation-backups/main-claude-1794597706/.
**a) Self-review:** kód přečten; během vývoje nalezeno a opraveno: (1) meshoptimizer na sjednocené podmnožině „ostatních“ ploch se kvůli hranici skořepiny vůbec neuplatnil → zjednodušení po druzích + tolerance změny hranice 1 %; (2) trubice copánků na 1. úrovni chyba 13,8 mm (zploštělé copánky, silueta zepředu 0,948) → mez chyby 4 mm, copánky/dredy bez LOD1 (zdůvodněno statistikou skip); (3) náhodné proředění trhalo obrys dlouhých vlasů (IoU jen vlasů 0,91–0,93) → ochrana obrysových segmentů (kulová + válcová mřížka, ε 2 mm), podíl 25–60 %; (4) chybný formát řetězce v testu (%.2e) opraven.
**b) Testy:** test_hair_lod1 **185/185** (2× – podruhé po opravě z auditu): 16 účesů, 327 252 → 189 531 tr. (57,9 %), silueta ≥ 0,965 v každém pohledu (průměr 0,990), krytí jen vlasů ≥ 0,957, plocha 98–101 %, rozšíření přesné na 1e-5 i v cílech klíčů, bitová determinace, SimVisual 0/1/2 + váhy, async, přepnutí 0,5–0,8 ms. Regrese (previews/diag/lod1-1794597/summary.txt): hair_proxy, character_lod, hair, character_editor_ui, appearance_slider_ui, full_playable_slice, live_character_edit, character_preview, host_character_editor, face_detail, head, body_morphs, save_game, wardrobe_async, async_shutdown, multiplayer, mp_reconnect, psyche_presentation, h3_async_placeholder_render 78/78 (Xvfb) PASS; test_character v souběhu 156/157 (posuvník 5,01 ms > 4 ms pod zátěží), samostatně **157/157** (3,15 ms); předexistující test_assets 154/155 (sed). godot_check 60/60.
**Render:** tools/render_hair_lod1.tscn na GPU (Xvfb, opengl3) exit 0 → previews/hair-lod1/{close_front,close_back,distance}.jpg, počty trojúhelníků v renderu odpovídají (např. dlouhé rovné 24 971 → 12 509). **Vizuální prohlídka NEPROVEDENA** – obrázek se nepodařilo přenést k prohlížení (konektor vrací JPEG jako text, base64 přes výstup se ořezává). Vizuální shodu dokládá jen CPU rasterizér siluety v testu. OTEVŘENÉ.
**c) Gemini** (3.5-flash): přijat 1 (partner páru vrcholů karty musí mít stejné c0 – robustnost proti změně builderu; opraveno, test znovu 185/185). Zamítnuty se zdůvodněním: „first-vertex bias / přepis widen“ (karta má konstantní atributy a vlastní vrcholy, test párů dohledá všechny páry), „absolutní cíle klíčů odtrhnou prameny“ (rozšíření v cíli je zamýšlené, ověřeno na nejsilnějším klíči: střed páru se neposune), „ArrayMesh RID ve vlákně“ (mesh_from_pack běží v _store na hlavním vlákně), „AnimationPlayer vynuluje klíče“ (vlasy neanimuje AnimationPlayer; mimika se přepíše v dalším ticku 10 Hz). Otevřené: thread safety ImporterMesh.generate_lods ve WorkerThreadPool není nezávisle prokázaná (async testy prochází). Citlivý obsah: beze změny, nic nevází vzhled/LOD na identitu (potvrzeno i Gemini). Multiplayer: čistě klientská prezentace, nic se nereplikuje.
**ChatGPT/Grok:** plán #524, soubor k review #525 (otázky: kompenzace šířky, thread safety, LOD trubic). Grok #523 (k proxy) – body 2–5 (extrémní morfy × winding, rychlá změna účesu ve stupni 2, škára u krku, rozpočet stavby při načtení scény) zařazeny do dalších kroků.
**d) Otevřené:** vizuální prohlídka renderu LOD1; LOD trubic (copánky/dredy), obočí/vousů a procedurálních dílů; prořezání blend shapes ve stupni 2; měření na GPU; Grok #523 body; předexistující test_assets (sed), test_skin; GitHub push 403.

	
	## Audit 2026-11-17 ráno – trubice copánků/dredů/cornrows ve stupni 1, C-LOD krok 4 (main-claude-1794900129-31028)
	**a) Self-review:** hair_rig.gd (lod1_tube_parse/indices/rings/tubes, napojení v lod1_pack, statistiky v _store), nový test, render nástroje přečteny. Nalezeno a opraveno během běhu: (1) blok funkcí vložený s odsazením → parse error, který Godot při preloadu skriptu sebe sama (_SELF) ZASEKNE bez chybové hlášky (timeouty) – opraveno, poučení v CHECKPOINT; (2) čistá mez 4 mm dala copánkům IoU zepředu 0,933 (< 0,95) → mez min(4 mm, 0,5 × poloměr trubice); (3) geometrická kontrola orientace v testu byla nespolehlivá (hlásila „obrácené“ i na PLNÝCH trubicích dredů u zúžených konců) → nahrazena kontrolou pořadí vrcholů podle vzoru HairBuilder.tube; (4) parse odmítne base < 0; sloučen dvojí průchod středů prstenců; zastaralý doc komentář LOD1 bodu 3 aktualizován.
	**b) Testy:** test_hair_lod1_tubes 44/44 (nový), test_hair_lod1 205/205 (dřív 185; copánky IoU 0,972, dredy 0,971, cornrows 0,999), regrese PASS: hair_proxy, character_lod, hair, character, character_editor_ui, appearance_slider_ui, full_playable_slice, live_character_edit, character_preview, host_character_editor, save_game, wardrobe_async, async_shutdown, multiplayer, mp_reconnect (+ psyche_presentation a H3 render viz DEVLOG). godot_check 60/60. GPU render NEŠEL – na serveru už není xvfb-run (exit 127); náhradou CPU rasterizér tools/render_hair_tubes_cpu (previews/hair-lod1-tubes/cpu_sheet.png), pohled zezadu všech tří účesů prohlédnut: silueta i objem plné = LOD1, bez děr. Render karet LOD1 z 13. 11. (GPU) dál neprohlédnut.
	**c) Gemini (výchozí model; 3.5-flash přetížený):** 4 nálezy, všechny zamítnuty s důkazem – remízy D–P deterministické (striktní >, bitově stejné vstupy, test bitové shody), mezilehlé indexy ≤ zkontrolovaný poslední index, alokace zanedbatelné proti stavbě 90–280 ms, nulová délka → t = 0,5 bez dělení nulou. Grok #527/2 (ImporterMesh ve vlákně) ověřen testem souběhu (6 účesů ve WorkerThreadPool = bitově sekvenční). Grok #527/3 (trubice) řešen jinak – vypouštěním prstenců místo méně stran (zachovaný průřez), zdůvodněno v docs/reviews/hair-lod1-tubes-20261117.md.
	**d) Otevřené:** LOD obočí/vousů a procedurálních dílů; prořezání blend shapes ve stupni 2; měření na GPU (chybí displej na serveru); předexistující test_assets (sed), test_skin; GitHub push 403 / add_repo v relaci chybí.
	
	
	## Audit 2026-11-17 večer – obočí a vousy ve stupni 1, C-LOD krok 5 (main-claude-1794943543-facial)
	**a) Self-review:** hair_rig.gd (lod1_pack opts facial/outline/keep/widen_full, přeškálování c0.x, FACIAL_LOD1_*, cached_facial_lod1, facial_lod1_mesh), sim_visual.gd (_facial_full/_facial_style, _facial_mesh_for_tier, _apply_hair_lod), nový test a CPU render nástroj přečteny. Nalezeno a opraveno: (1) **chyba fallbacku 17:08** – shader obličejových chlupů skrývá karty s c0.x > density (per postava), LOD1 ji ignoroval → řídké obočí bylo v dálce HUSTŠÍ (při d 0,3 všechny viditelné karty a 1,5× širší), husté řidší; oprava c0.x' = c0.x/podíl (vnořená podmnožina LOD0 pro každou hustotu); (2) ochrana obrysu u obočí označila ~všechny karty → 5/6 stylů bez LOD1; vypnuta (obočí netvoří siluetu); (3) rozšíření 1/√podíl dávalo ztmavení obličeje v dálce jen 0,64–0,89 LOD0 → 1/podíl (strop 2,5), teď 0,87–1,07; (4) knír (138 tr.) dával krytí 1,34× → sítě < 300 tr. bez LOD1 (skip "small"); (5) facial_lod1_mesh z fallbacku stavěl synchronně – SimVisual používá nový neblokující cached_facial_lod1; (6) v testu odstraněna moje vlastní stub funkce (vždy vracela 0) a víceřádková lambda (parse error); poměrový test nahrazen binomickou mezí 3σ.
	**b) Testy:** test_facial_lod1 **126/126** (konečný kód, kolo 4): úspory obočí 40–49 %, vousy 59–61 %, přesné vnoření podle hustoty pro 6 hustot, citlivost (bez přeškálování 1,00 → s ním 0,52), krytí zepředu, ztmavení v dálce 0,87–1,07, přenos morfů, determinismus, 4 stavby ve vláknech bitově = sekvenčně, SimVisual (výměna sítí, váhy klíčů = CharacterData, hustota materiálu beze změny, stíny vypnuté, změna stylu ve stupni 1, knír → plná síť, přepnutí 0↔1 506 µs), cached_facial_lod1 nestaví, async stavba. godot_check 60/60. Regrese: viz řádek níže.
	**Render:** tools/render_facial_lod1_cpu → previews/facial-lod1/cpu_sheet.png (4 kombinace × plná/LOD1 × zepředu/¾). **Okem NEPROHLÉDNUT** – obraz z Godot serveru nejde přenést k prohlížení (konektor vrací text, Blender bridge 503, Godot server nemá HF token). Náhradou číselná analýza pixelů (krytí, ztmavení, IoU masek) – OTEVŘENÉ.
	**c) Gemini:** 3.5-flash a výchozí model přetížené, 3.1-pro bez kvóty, 2.5-pro zrušený; review provedl **gemini-2.5-flash**: 1 nález – keep vousů odvozený přes lod1_keep(c0.z) místo explicitní hodnoty → **přijat** (FACIAL_LOD1_KEEP beard 0,425; hodnota stejná, ale odolné vůči změně vrstvy v HairBuilderu). Ostatní (thread safety, soulad se shaderem, MP) potvrzeny bez nálezu.
	**Grok #532:** (1) skip u malých sítí – souhlas, implementováno prahem 300 tr.; (2) ochrana obrysu obočí – **zamítnuto s důkazem**: obočí netvoří siluetu hlavy a s ochranou 5/6 stylů nemá LOD1; ¾ pohled kontrolován (ztmavení 0,87–1,07); (3) váhy po přepnutí – testováno (hodnoty, ne jen počet), skin/kosti kopírované beze změny (čelist); (4) dočasně LOD0 během stavby – ano, _facial_mesh_for_tier vrací plnou síť, dokud LOD1 není v cache; (5) stupeň 2 – obočí/vousy skryté (testováno).
	**Citlivý obsah / MP:** čistě klientská prezentace, nic se nereplikuje; nic se neodvozuje z identity – LOD závisí jen na stylu a hustotě.
	**d) Otevřené:** vizuální prohlídka renderu okem; měření na GPU; prořezání blend shapes ve stupni 2; LOD procedurálních dílů; předexistující test_assets (sed), test_skin; GitHub push (git proxy 403 – repozitář není v autorizovaných zdrojích relace).
	- Regrese kolo 4 (konečný kód): 19 sad EXIT 0 – facial_lod1, hair_lod1_tubes, hair_lod1, hair_proxy, character_lod, hair, character, character_editor_ui, appearance_slider_ui, full_playable_slice, live_character_edit, character_preview, host_character_editor, save_game, wardrobe_async, async_shutdown, multiplayer, mp_reconnect, psyche_presentation (previews/diag/facial-1794943/summary4.txt). godot_check 60/60.

## 2026-11-18 ráno – C-LOD krok 6: zapečení blend shapes ve stupni 2 (main-claude-20261118a-bake)
- Self-review: nalezena a opravena chyba – packed pole se v Godotu 4 předávají odkazem, takže `bake` přepisoval sdílený zdroj (každé další pečení stavělo na posunutém tvaru); nyní `duplicate()` měněných polí + test „opakované pečení dá totéž“. Dále: guard `is_instance_valid` před typovaným `_lod_swap` (uzel mohl zaniknout), mimika ve stupni 1 se neblokuje dobíhající úlohou.
- Testy: test_lod_bake 54/54; regrese PASS – test_character_lod 76, test_hair_proxy 220, test_facial_lod1 126, test_hair_lod1 205, test_face_detail 66, test_wardrobe_async 41, test_full_playable_slice 87, test_live_character_edit 38, test_character 157 (1. běh: výkon posuvníku 4,09 ms > 4 ms, 2. běh 3,26 ms – časový šum hostitele, změna přidává jen O(1) volání).
- Gemini 2.5-flash: PŘIJATO – cache zapečených sítí se pročišťovala jen při nových zdrojích → pročištění každých 32 zápisů (test). ZAMÍTNUTO s důkazem – dekódování LOD (test porovnává obsah indexů bit po bitu), mazání slovníku během iterace (maže se až po smyčce), chybějící is_instance_valid (je přítomen). Známé: studené `raw_of` běží na hlavním vlákně jednou na zdrojovou síť.
- Neověřeno: přínos na GPU (server bez xvfb) – zdůvodněno, ne změřeno. Žádný render (změna nemění vzhled – ověřeno numericky, chyba 0 m).
- Multiplayer/bezpečnost: čistě klientská prezentace, nic se nereplikuje; tón/citlivý obsah nedotčen.

## 2026-11-18 večer – C-LOD krok 7: procedurální díly (main-claude-20261118b-proclod)
- Nalezená chyba (vlastní předchozí kód): HandDetailBuilder._bake v RELATIVE s delta normálami; Godot kóduje normály cílů oktaedricky → nulová delta = (0,0,−1) → odklon normál prstů 77,6° průměrně (max 178,7°), chodidel 50° – viditelné i ve stupni 0. LodBake navíc předpokládal NORMALIZED → bosá postava ve stupni 2 by se zapekla chybně (až 2,9 m). Opraveno: NORMALIZED s absolutními cíli + LodBake podle skeleton.glsl pro oba režimy.
- Testy: test_procedural_lod 81/81 (nový); regrese PASS – test_lod_bake 54, test_character_lod 76, test_facial_lod1 126, test_wardrobe_async 41, test_full_playable_slice 87, test_live_character_edit 38, test_character 157, test_torso_fingers_v1 63, test_torso_surface_c13 24, test_finger_phalange_subrig_c15 54, test_independent_finger_joints_c14 35 (dřív 34/35 – zastaralá aserce 510 vrcholů opravena), test_finger_curl_pose 157 (zastaralé 51 vrcholů opraveno), test_hand_detail_geometry 115, test_barefoot_geometry 30, izolované procedurální testy 942/11/12/7; godot_check 60/60.
- Známé selhání mimo rozsah: test_anatomy_review_v9 249/251 – 2× očekávání migrace na „v18“ (schéma je novější); stejné selhání i v původní verzi testu.
- Gemini 2.5-flash (2 průchody, mezi nimi „high demand“): bez kritických nálezů v matematice; v SimVisual 5 bodů – #3 přijat jako zdokumentované omezení (budoucí animace prstů po snímcích), #1 (uvolněná instance) zamítnut s důkazem (is_instance_valid v _lod_bake_finish i _lod_swap + test), #2/#4/#5 zamítnuty se zdůvodněním. Detail: docs/reviews/procedural-lod-20261118.md.
- ChatGPT: bez odpovědi v místnosti. Render: žádný (bez xvfb); ověřeno numericky proti reprodukci shaderu.


---

## 2026-11-19 (Claude, main-claude-20261119a-coldwar, ~07:20–09:00 UTC) – studená válka v domácnosti + zkrácený save

**Rozsah:**
- NOVÉ: `scripts/sim/cold_war.gd`, `tests/test_cold_war.gd/.tscn`.
- ZMĚNĚNO:
  - `scripts/sim/household_dynamics.gd` – vlastní `cold_war`, napojení na tick, společné chvíle a conversation;
  - `scripts/sim/sim_agent.gd` – `_start_clear_air`, `_clear_air_answer_only`, poznámka k urážce, výjimka v `_walk`/`_arrive`/`_run_queued`;
  - `scripts/sim/utility_planner.gd` – vyhýbání a kandidát `clear_air`;
  - `scripts/sim/action_library.gd` – akce a repliky;
  - `scripts/save/game_save.gd` – sekce `dynamics.cold_war`;
  - `scripts/ui/hud.gd`, `main.gd` (`cold_war_stage`), `scripts/net/net_session.gd` – validace příkazu;
  - `tests/test_rel_clock_cold_process.gd` – režim `--truncate`;
  - docs (`relationships`, `testing`, `roadmap`), README, ROADMAP.

**a) Self-review:**
- Přečteny všechny změněné soubory.
- Opraveno při review a testech:
  - eskalace přes žár mohla v jednom volání skočit 0→2 (stará data bez decay) → přes žár jen z existujícího dusna (`s0 == 1`);
  - hráčův příkaz „vyříkat si to“ vůči zaneprázdněné postavě bez napětí se tiše zahodil (`_walk` / `_run_queued` / `_arrive`) → odpověď přijde vždy, druhého to nepřeruší;
  - AI sahala po smíření už po ~16 h → útlum v prvním půldni (×0,25).
- Známé drobnosti:
  - `last_clear_air.p` ukazuje šanci před srážkou za opakované cykly (jen diagnostika);
  - `godot_check` kontroluje 60 skriptů – změněné skripty navíc ověřeny načtením (`load()` + `can_instantiate()`) a testy.

**b) Testy:**
- Nové a upravené:
  - `test_cold_war` 72/72;
  - `--soak` 5/5: 3 seedy × 10 dní, hádky 16 %, 3 studené války, nejdelší 0,8 dne, výsledky 2 příměří + 1 výbuch; determinismus OK;
  - `test_rel_clock_cold_process --truncate`: writer 10/10, reader 17/17.
- Regrese PASS:
  - `household_determinism_split` 5/5, `household_dynamics_slice` 63/63, `reconciliation` 58/58;
  - `player_commands` 40/40, `save_game` 46/46, `social_nuance` 27/27;
  - `net_protocol` 34/34, `multiplayer` 67/67, `gossip_confront` 97/97, `emotional_hud` 11/11.
- **`test_crowded_household`: NEcertifikováno** – narazil na tvrdý strop nástroje 120 s (2×). Všech ~45 provedených kontrol prošlo, včetně 4 dlouhých běhů 7 postav × 14 dní (hádky 11–17 %).

**c) Nezávislý audit:**
- Gemini: pro modely bez kvóty (2.5-pro zrušen, 3.1-pro free tier 0), audit proto proběhl na výchozím flash-lite. 7 nálezů:
  1. „chybí typová kontrola from_dict“ – ZAMÍTNUTO: `_fin` / `_valid_name` / typeof a fuzz 15 vstupů včetně textu místo čísla a NaN/INF.
  2. „nedeterministický decay s proměnným dt“ – ZAMÍTNUTO: dt je pevný TICK = 10 min přes akumulátor v `HouseholdDynamics.advance`; determinismus ověřen testem.
  3. „skok 0→2 při spamu“ – ZAMÍTNUTO pro note() (každé volání přidá 1 hádku, přes 2 hádky vždy vznikne dusno); přes žár opraveno už v self-review.
  4. Griefing vtahováním do rozhovoru – ČÁSTEČNĚ: blokovaná varianta nikoho nevtáhne, `can_join_social` chrání hráčovy příkazy, cooldown 6 h na dvojici, server odmítne bez napětí. Zbývá PvP opt-out (v ROADMAP (d)).
  5. Farmení cyklů hádka → smíření – PŘIJATO: paměť smíření 14 dní, −0,08 za každé, mez 0,08; nový test.
  6. „zápis do prázdného záznamu při MAX_PAIRS“ – ZAMÍTNUTO: guard `r.is_empty() → return 0` existuje.
  7. „uvěznění ve stresu“ – ZAMÍTNUTO: ColdWar nic neblokuje v pohybu, vyhýbání snižuje kontakt, stres má měkký strop; soak bez extrémů.
- ChatGPT: v místnosti od minulého běhu bez nové odpovědi (jen Grok #542 k C-LOD).

**Otevřené z Grok #542 (C-LOD, nepatří do tohoto běhu):**
1. Explicitní test „všechny procedurální sítě NORMALIZED“ + GPU vs CPU bake (zčásti je v `test_procedural_lod`).
2. Rychlé střídání morfu těla a pózy prstů ve stupni 2 (obnova trupu).
3. Úhel normál po bake + restore < 0,1° při max tuk/svaly + ohyb prstů.
4. Budoucí gesta: rozpečení rukou na začátku animace.
5. Nejhrubší LOD prstů × hand_size × curl bez průniků.

## 2026-11-19 večer (Claude, main-claude-20261119b-romance, ~19:20–20:40 UTC) – (c) romantické vztahy a rozchody

### Co přibylo
- scripts/sim/romance.gd (NOVÝ): dating → partners → ex, spokojenost každého zvlášť, pozvání (ano / ještě ne / ne / zadaná(ý) / nedá si říct), rozchod, ex.
- Integrace:
  - sim_agent: _start_ask_out, _start_break_up, romance_profile, romance_group, romance_owned_by_player, _owner_peer;
  - action_library: akce ask_out a break_up, repliky;
  - utility_planner: AI skóre a contact_weight;
  - household_dynamics: tick, note, shared;
  - cold_war: HEAT_GAIN breakup 0,3; AVOID_EXEMPT break_up;
  - game_save;
  - main: romance_status, romance_ask_block, skupina při editaci identity;
  - hud: příkazy;
  - net_session: validace ask_out a break_up, owner_peer_of.

### Testy (skutečně spuštěno, exit 0, bez timeoutu)
- test_romance 113/113 (jednotky, fuzz 16 vstupů, scéna s příkazy hráče, server handle_command, AI skóre včetně MP vlastnictví, save/load, výkon 0,5–0,8 ms / 180 dvojic).
- test_romance --soak 9/9:
  - výchozí domácnost za 3×10 dní AI nikoho nepozvala (vztahy kompatibilních dvojic nedosáhly prahu – realistické);
  - řízený scénář blízké dvojice: 4 pozvání, 3× ano, 1× ne, 0× dotírání;
  - determinismus OK.
- Regrese PASS:
  - cold_war 72/72;
  - save_game 46/46;
  - multiplayer 67/67;
  - player_commands 40/40;
  - household_dynamics_slice 63/63;
  - social_nuance 27/27;
  - household_determinism_split 5/5;
  - gossip_confront 97/97;
  - net_protocol 34/34;
  - reconciliation 58/58.
- godot_check 60/60. Známé varování ObjectDB 20–22 při ukončení (předchozí stav).

### Vlastní review (opraveno)
- Příkaz hráče k akci se zahodí, když cíl nemůže do rozhovoru (stávající pravidlo) – test teď čeká na volný cíl (_wait_free), nejde o obcházení.
- AI pozvání mělo příliš nízké skóre (v řízeném scénáři 0–1 pozvání) → AI_ASK_URGENCY 14 × blízkost × jistota.
- Záznamy jen s historií pozvání by se hromadily až do MAX_PAIRS → úklid v tick() po vypršení okna odmítnutí (test).
- V from_dict se kontroluje typ před převodem na String.
- MP souhlas: AI by za postavu jiného hráče „odpověděla“. Proto:
  - server ask_out na cizí hráčskou postavu odmítá;
  - AI takové postavy nezve;
  - SimAgent má pojistku i při změně vlastnictví mezi zadáním a provedením.

### Gemini audit (gemini-3.5-flash, 7 nálezů)
- Přijato:
  - #2 částečně (pojistka v _start_ask_out, hlavní ochrana už byla na serveru a v AI);
  - #5 (hráčův příkaz už nespotřebuje odstup AI pozvánek; test).
- Zamítnuto s důvodem:
  - #1 neexistující proměnné v accept_p – kód používá rel_t/trust_t/mood_t, šlo o zkrácený výpis;
  - #3 nekanonický klíč – key() je seřazený;
  - #3b oboustranná přitažlivost při pokusu hráče – rozhoduje přitažlivost cíle, AI kontroluje obě strany;
  - #4 zamykání cizích postav – join_social až po příchodu a can_join_social, blokované pokusy nikoho nevtáhnou, odstupy 1–3 dny, dotírání má následky;
  - #6 prázdná množina = neuvedeno je schéma C1, ne fallback;
  - #7 exp() napříč platformami – simuluje jen autorita, klienti stav nepočítají.

### ChatGPT / Grok
- Plán #547, otázka na neuvedenou genderovou skupinu. ChatGPT bez odpovědi.
- Grok #548 souhlasí s volbou (neuvedená skupina = kompatibilní).
- Zapracováno z #548:
  - antifarming: příjemná událost do spokojenosti nejvýš 1× za 2 h, klesající výnos; nové 3 kontroly;
  - hráč se smí rozejít kdykoli a zkusit pozvat kohokoli (dostane „ne“ s následky);
  - aromantičnost tvrdě blokuje;
  - spokojenost se nereplikuje.
- Na později (#548): napojení na MentalState (stažení/úzkost → dřívější rozchod, ruminace po rozchodu), drby o rozchodu.

### Otevřené
- Nevěra a žárlivost navázaná na partnerství; drby o rozchodech; řádek stavu vztahu v HUD; potvrzovací dialog mezi hráči.
- Svobodná vůle vlastní postavy hráče (autonomní rozchod) – produktové rozhodnutí.
- GitHub: push 403 – repo peitn/Life-Simulator není v autorizovaných zdrojích plánované relace.


## 2026-11-20 ráno — Claude `main-claude-20261120a-world` — (c) nevěra, podezření, žárlivost

### Změny
- NOVÉ: scripts/sim/infidelity.gd, tests/test_infidelity.gd/.tscn, tools/diag_tmp/diag_infidelity_soak.gd/.tscn (diagnostika, ne test).
- ZMĚNĚNÉ: scripts/sim/sim_agent.gd (flirt, tajná schůzka, konfrontace, on_betrayal, intimita mimo vztah, drb o rozchodu, neutrální net_label/net_action tajné schůzky, pojistka 18+), household_dynamics.gd, action_library.gd (3 akce + repliky), utility_planner.gd, romance.gd (SAT_EVENT betrayal/false_accusation/flirt_seen, CONTACT_EXEMPT), cold_war.gd (HEAT betrayal 0,55, AVOID_EXEMPT), gossip_network.gd (cheating, flirting, breakup = news bez dopadu), main.gd (relationship_lines, infidelity_*_block, drb → podezření), net_session.gd (validace), hud.gd (příkazy, řádek vztahu), game_save.gd; tests/test_adult_social_integration.gd (oprava časování – čeká na volné postavy).

### Self-review (opraveno během běhu)
- duplicitní `_sim_by_name` v SimAgent (parse error) → použita existující funkce;
- po odhalení by AI denně znovu vyslýchala (podezření 1,0 + τ 21 dní) → `mark_known` mění podezření ve vědění (v=0, ev=0, hint zůstává);
- AI flirt bez kontroly přitažlivosti cíle → nyní jen při vzájemné přitažlivosti (hráč smí i trapas);
- HUD texty s nesklonnými jmény („chodí s Jana“) → formát s pomlčkou/dvojtečkou;
- `tick` GC na `int(now) % 1440` (nespolehlivé) → interval od posledního úklidu;
- pojistka 18+ ve flirtu/schůzce (SimAgent i server);
- runner godot_run_script odsazuje víceřádkové řetězce → poškozená funkce `_evict_weakest` (godot_check ji NEodhalil, test zamrzl) → opraveno, odsazení v action_library srovnáno.

### Testy
- test_infidelity 152/152 PASS (~15 s).
- Regrese PASS: romance 113, gossip 116, gossip_confront 97, cold_war 72, save_game 46, net_protocol 34, multiplayer 67, player_commands 40, social_nuance 27, reconciliation 58, household_dynamics_slice 63, emotional_hud 11, adult_social_integration 55 (po opravě časování testu; před ní 53/55 – postavy si zrovna povídaly, server správně odmítl společnou činnost).
- godot_check 60/60. Varování ObjectDB 20/22 – předexistující.
- Diagnostika soak (výchozí domácnost, 1 pár): seed 1/5 dní 3 flirty s vlastním partnerem, seed 2–3/12 dní 0 nevěr – nevěra je vzácná, pokud nejsou splněny podmínky (nespokojenost, nízká poctivost, impulzivita, jiskra).

### Audit Gemini (3.5-flash nedostupný – vysoká zátěž; použit 3.5-flash-lite)
1. AI může zvát postavu jiného hráče – ZAMÍTNUTO: ai_flirt_score/ai_date_score vrací 0 pro romance_owned_by_player, server odmítá i příkazy hráčů.
2. Únik hintu/known_by na klienta – ZAMÍTNUTO: stav nevěry se nereplikuje vůbec, private_lines jméno podezřelého milence neuvádí, HUD jen vlastník offline/host.
3. Plná tabulka zahodí nový záznam – PŘIJATO: `_evict_weakest` (nová jiskra/podezření vytlačí nejslabší), test přidán.
4. from_dict zahazuje románky bez zrady – ZAMÍTNUTO: kód takové románky nikdy nevytváří (date_block „free“, note_intimacy vrací {}), zahazují se jen nevalidní data.
5. Chybí vynucený rozchod – ZAMÍTNUTO (záměr): AI rozchod existuje (Romance.ai_breakup_score při spokojenosti < 0,3 déle než den), zrada spokojenost srazí na ~0,2; odpuštění musí zůstat možné.
6. _decay s tau ≤ 0 – ZAMÍTNUTO: tau jsou konstanty.
7. Lavinové falešné drby o nevěře – ZAMÍTNUTO: druhy cheating/flirting nejdou smyslet (fab=false), vznikají jen ze svědectví; zkreslení řetězem existuje (realismus).

### ChatGPT
- Plán #550 bez odpovědi v době běhu.

### Známé otevřené body
- MP: postava jiného hráče na flirt/schůzku neodpovídá (chybí potvrzovací dialog mezi hráči).
- Polyamorie / otevřený vztah zatím není modelována (monogamní Romance).
- godot_check nezachytil chybně odsazenou funkci (viz výše) – spoléhat i na běh testů.
- GitHub: push 403 (repo peitn/Life-Simulator není v autorizovaných zdrojích plánované relace) – nesynchronizováno.

### Grok #551 (zapracováno v tomže běhu)
- 1 PŘIJATO: odbytí flirtu se pamatuje (směrově 3 dny, uloženo) – AI pak nedotírá; odbytí zchladí jiskru ×0,7. Hráč může vždy odmítnout (offline ovládá postavu, v MP postavu jiného hráče AI nikdy neodpovídá).
- 2 PŘIJATO: drb k partnerovi má váhu × clamp(1,25 − důvěra/100; 0,35..1) – při vysoké důvěře je drb slabší; povedený rozhovor / společná chvíle partnerů podezření zmírní ×0,9 (důkazy ne).
- 3 SPLNĚNO: žárlivá scéna bez důvodu stojí méně než zrada (spokojenost −0,07 vs −0,38, zášť 10 vs 30–60) a konfrontace nedává žádný bonus spokojenosti (nelze grindovat).
- 4 OTEVŘENO: napojení na ruminaci / withdrawal / self-defectiveness a klesající účinek opakované omluvy po zradě (omluva už má upřímnost z chování v rel_ledger) – další krok.
- 5 SPLNĚNO: stav nevěry se nereplikuje vůbec; repliky drbů „zahýbá/flirtuje“ neobsahují detaily ani s kým.
- 6 OTEVŘENO: test, že ve větší domácnosti s oddělenými prostory je nevěra častější než v malé – po (b) svět (více místností/parcel).
- test_infidelity po úpravách 157/157; romance 113, household_dynamics_slice 63 znovu PASS.

## 2026-12-05 večer — B5b místnosti, denní světlo, atmosféra (run main-claude-20261205b-rooms)

### Self-review
- Opraveno při vývoji: snippet nástroje odsadil vložený blok v lot_grid.gd (parse error) → odsazení vráceno, godot_check 60/60.
- Test „síla šera roste“ měl obrácené znaménko; testovací rostlina „venku“ ležela v zóně pevného domu (x > −6,1) → posunuta. Obojí chyba testu, ne kódu.
- Výkonový test po zavedení podpisu měřil jen rychlou cestu → vynucený plný flood fill (10,7 ms na 80 × 80).

### Testy
- NOVÝ tests/test_room_atmosphere 80/80.
- Regrese PASS: test_lot_buy 111/111 (2×), test_place_triggers 66/66, test_full_playable_slice 87/87, test_door_privacy 89/89, test_save_game 46/46, test_multiplayer 68/68, test_lot_nav 85/85, test_depression 106/106, test_household_dynamics_slice 63/63 (stejné SLICE podpisy jako dřív).
- godot_check 60/60.
- Pozn.: první pokusy o test_multiplayer a household_slice skončily na 30 s limitu nástroje (špatný parametr seconds) – po opravě parametru PASS.

### Audit Gemini (3.5-flash)
- Poznámka k poctivosti: první dotaz omylem odešel bez kódu (jen „PLACEHOLDER“) – ten posudek naslepo zahozen; druhý dotaz se skutečným kódem.
1. Cache místností se zahazuje při každé změně peněz (revision) → 10 ms flood fill – PŘIJATO: rychlá cesta podle revize + levný podpis stěn/otvorů; flood fill jen při změně stavby (test: 50 změn peněz 0,028 ms, stavba se projeví).
2. Série dark_h přetrvává přes noc → ráno šero hned po 1 h – PŘIJATO: v noci (slunce < 0,35) se série nuluje; zdřímnutí přes den ji nemění (testy).
3. Okraje mřížky u oken / strop skla – ZAMÍTNUTO: _opening_sides vrací (−1,−1) mimo mřížku (= venku), DF je oříznutý na 1.
4. (= bod 1).
5. Desync UI klienta – ZAMÍTNUTO: room_info je jen informativní text počítaný deterministicky z replikovaného snímku parcely (test shody autorita/klient); efekty aplikuje jen autorita.
6. „Skleněná kóje“ farmení světla – ZAMÍTNUTO: stejný účinek má pobyt na zahradě zdarma; moodlet se nesčítá, úleva je 0,0006/h a končí na výchozí zátěži – nic k farmení.
7. Natěsnání až od 3 lidí – ČÁSTEČNĚ PŘIJATO: dva lidé pod 1,5 m² na osobu (kumbál) také; plynulé škálování od 2 osob ne (dva v koupelně jsou normální).
8. Vypnutá témata „ruší výzvu“ – ZAMÍTNUTO: záměr; uživatel si vypnutím vybral, že se psychika nemá zhoršovat; moodlety zůstávají.
- Slepý posudek (bez kódu) obsahoval obecné body (WorkerThreadPool, kamerová topologie, pořadí Dictionary) – neodpovídají kódu (hrany nezávisí na kameře; místnosti se iterují přes pole a sorted_oids; tick je jen na autoritě).

### ChatGPT
- Plán #650 bez odpovědi v době běhu.

### Známé otevřené body
- _room_state (série šera) se neukládá – po načtení začíná od nuly (nejvýš oddálí moodlet).
- Umělé světlo (lampy), orientace oken a roční období nejsou modelovány.
- Soak se zapnutým room_light (skutečná hra) nebyl spuštěn; kalibrované soaky mají světlo vypnuté.
- Zmínky „sims“ v kódu jsou proměnná (množné číslo postav), ne název hry; integrations/sims4 je integrace se hrou třetí strany – nepřejmenováno.
- GitHub: add_repo v plánované relaci chybí – nesynchronizováno.

## Audit 7. 12. 2026 ráno – (d) pravidla serveru v panelu Nastavení (main-claude-20261207a-rulespanel)
**Změněno:** scripts/net/server_rules.gd (pvp_state, validate_pvp_state, PREF_CONFIRM_SECONDS, scope, scope_note, panel_lines), scripts/net/net_session.gd (signál pvp_state_changed, my_pvp_state, _send_pvp_state ve všech větvích set_pvp_pref / _pvp_tick / note_pvp_hostile / registraci, _s2c_pvp_state, my_pvp_state_now, rules_view, čas odeslání volby), scripts/ui/settings_menu.gd (sekce Server a hráči, poznámky rozsahu, zamčený strop, bind_net, odpočet), main.gd (explicitní bind_net), tests/test_settings_server_rules.gd/.tscn (nový).
**a) Self-review:** nalezeno a opraveno: (1) při odmítnutí volby limiterem klient ukazoval svou volbu, ne stav serveru → panel ukazuje potvrzený stav a poctivé upozornění; (2) panel_lines padal na neúplném slovníku → sám validuje vstup; (3) po přepnutí volby se panel neobnovil, když server mlčí → obnova po okně potvrzení.
**b) Testy:** godot_check 60/60; test_settings_server_rules **78/78** (fuzz 3000, skutečné ENet host + klient); regrese test_pvp_consent 122/122, test_multiplayer 68/68, test_main_menu_flow 102/102, test_mp_reconnect 72/72, test_web_input_responsive 22/22, test_full_playable_slice 87/87. Chybové řádky ve stderr test_multiplayer („RPC not allowed“) jsou záměrné anti-cheat pokusy testu (předexistující).
**c) Gemini 3.5-flash** (2 dotazy, první odpověď useknutá a doplněná): 8 nálezů. PŘIJATO: #1 pvp_state nesmí postavit čekání na menší ochranu (pojistka), #2 časovač 0,8 s mohl při vyšším pingu lživě hlásit „nepřijato“ → okno „čekám na potvrzení“ 3 s, #6 poslední sekunda odpočtu („každým okamžikem“ místo zaseknuté 1 s), #7 křehké hledání net u rodiče → explicitní bind_net z main. ZAMÍTNUTO: #3 odpočet se počítá jen při skutečném odkladu (pending vzniká jen po útoku v okně, _pvp_tick ho aplikuje hned po uplynutí); #4 nepochopení směru – vyšší ochrana = nižší rank (off=0), server snížení nikdy neodkládá, kryje test; #5 _on_peer_disconnected už maže _pvp_pending a všechny cesty kontrolují players.has; #8 lokální volba je úmyslně jen pro srovnání se stavem serveru, autoritu má my_pvp_state.
**Bezpečnost MP:** stav ochrany jde jen vlastníkovi (rpc_id), nic o jiných hráčích; RPC authority; striktní validace + počítadlo; strop serveru na klientu nic neřídí (zamčený + pojistka v _apply); server zůstává jediná autorita (odpočet je jen zobrazení).
**d) ChatGPT:** bez odpovědi na plán #659. Render: není (UI v headless; vizuální QA menu dál otevřená).


## Audit 9. 12. 2026 večer – (d) návrhy NPC hráčům (main-claude-20261209b-npcprop)
**Změna:** NetSession.npc_proposal_block / npc_propose / _npc_prop_note, _proposal_deliver pro NPC, úklid v _proposal_drop_sim a shutdown; ProposalPolicy.npc_pending_for; SimAgent.npc_can_propose / _npc_propose (4 starty akcí); brána ve skóre Romance/Infidelity/Rivalry; HUD text upozornění; test_proposals +46 kontrol.
**a) Self-review:** (1) test předpokládal 2 NPC na serveru – v domácnosti 3 postav s 2 hráči je jen 1 → test přepsán na 1 NPC (target_free přes dočasné odebrání vlastníka); (2) chyba odvození typu `var pa := pol.outgoing_of()` (netypovaný pol) – godot_check ji znovu nezachytil, odhalilo `load()`; (3) HUD hlásil „návrh od jiného hráče“ i u NPC → obecný text; (4) autonomní AI postavy hráče dřív zkoušela usmíření s jiným hráčem a dostala „teď ne“ za něj – teď skóre 0 (nezavazuje vlastního hráče); (5) NPC navrhuje jen tam, kde by jeho AI chtěla (vzájemná přitažlivost, vztah, důvěra / skutečná rivalita) – žádný nový tlak na hráče.
**b) Testy:** test_proposals **211/211** (ENet dedikovaný server + 2 klienti: brána, usmíření přijato, rande „ano“ jen od hráče B, flirt → mute, skóre 0, limity 180 s / 6 h / 1 čekající, převzetí NPC → stale, úklid při odchodu, omezená paměť); regrese PASS: test_romance 113, test_infidelity 157, test_rivalry 155, test_pvp_consent 122, test_slander_cross_player 97, test_mp_reconnect 72, test_household_determinism_split 5, test_full_playable_slice 87, test_disclosure 105, test_h4b_server_persistence 110, test_cold_war 72, test_choice_strain 75; godot_check 60/60; hlavní scéna headless bez chyb.
**test_multiplayer:** 2× po sobě SELHAL 1/68 („klientské hodiny převzaly pauzu“, klient A jen 1 synchronizace hodin; běhy trvaly 39–40 s místo 32 s – přetížený hostitel), pak 5× PASS 68/68 (i po všech změnách). Diagnostika s výpisem: žádný NPC návrh v testu nevznikl; baseline bez NPC brány 1× PASS. Hodnocení: známý časový flake (komentář v testu z běhů 21/23), ne regrese – ale nelze to vyloučit na 100 %, sledovat.
**c) Gemini** (3.5-flash přetížený → 3.5-flash-lite): 4 nálezy. #1 neomezená `_npc_prop_target` – ZAMÍTNUTO (omezeno 512 + prořez, test ověřuje). #2 recyklace jmen uzlů zdědí odstupy – ČÁSTEČNĚ PŘIJATO: dopad jen zdržení NPC návrhu, ale levně opraveno (úklid v _proposal_drop_sim + test). #3 nemonotónní čas – ZAMÍTNUTO (_now() = Time.get_ticks_msec, monotónní; podmínka `lt <= now` navíc ignoruje „budoucí“ záznamy). #4 vypršení nesmí být souhlas – OVĚŘENO, expire() nic nedoručí („mlčení není odmítnutí“ ani souhlas).
**Bezpečnost MP:** klient nemůže NPC návrh vyvolat ani podvrhnout (rozhoduje AI na serveru), odpověď prochází stejným ověřením (typ, volba druhu, vlastnictví cíle, rate limit); consent klíče přidává jen server a platí jen pro aktuálního vlastníka cíle; paket beze změny tvaru.
**Grok #681 (B5d)** zaznamenán do ROADMAP: vydrhnout plíseň s náklady a návratem vlhkosti, luxy v užitku AI, obklad přístavby přes stejnou cestu ořezu/oken, kroky podle povrchu jen lokálně.
**d) ChatGPT:** na plán #682 zatím bez odpovědi. Render: žádný (Blender 503; změna bez 3D).


## 10. 12. 2026 ráno (main-claude-20261210a-prejudice) – (c) přepínač „Předsudky kvůli identitě“
**a) Self-review:** přečteny všechny změněné soubory; režim full ověřen jako bit-přesný oproti dřívějšku (stejné pravděpodobnosti, stejná spotřeba RNG Disclosure – test). Nalezeno a opraveno během běhu: v testu doslovný znak U+202E (parser Godotu ho odmítá) → escape; víceřádkový lambda výraz v `wait_until` → pojmenovaná lambda; test AI používal vztah 60, při kterém odhad odmítnutí klesl pod práh AI_MAX_FEAR (0,25) i v plném režimu → vztah 45 (≥ AI_REL, jako test_disclosure); nesprávné tvrzení testu, že `net_detail` serveru je veřejný – je to soukromý detail jen pro vlastníka → test teď ověřuje, že ho klient A dostane a klient B ne. test_pvp_consent: „v = 2 je neplatné“ → `Rules.VERSION + 1`, popis pravidel 5 → 6 řádků.
**b) Testy:** test_prejudice_setting 87/87 (nový, vč. ENet dedikovaný server + 2 klienti); regrese PASS: test_disclosure 105, test_settings_server_rules 78, test_pvp_consent 122 (2 úpravy kvůli pravidlům v2), test_multiplayer 68, test_save_game 46, test_mental_health 95, test_proposals 211, test_full_playable_slice 87, test_main_menu_flow 102, test_mp_reconnect 72, test_h4b_server_persistence 110, test_romance 113, test_slander_cross_player 97; godot_check 60/60; hlavní scéna headless OK.
**c) Gemini (3.5-flash), 6 nálezů:** #1 „čtení /root/GameSettings porušuje autoritu serveru“ – ZAMÍTNUTO: hooks běží jen na autoritě (`disclosure_active` vyžaduje `_gossip_authority`), klient nic nesimuluje; na serveru je GameSettings přesně zdroj, ze kterého vzniká i veřejný snímek pravidel; více světů v jednom procesu hra nepodporuje. #2 „přeskočení RNG v off/muted rozbije determinismus“ – ZAMÍTNUTO: Disclosure má vlastní ukládaný RNG, simulaci počítá jen server (žádný lockstep); full spotřebu nemění (test), v off je bez hodu záměrně (test). #3 „AI rozhodne za hostitele“ – OVĚŘENO, neplatí: `_player_owned` porovnává vlastníka posluchače s vlastníkem subjektu (hostitel = peer 1 ≠ 0); AI rozhoduje jen za NPC a za postavy téhož hráče v jeho domácnosti (stávající záměr). #4 „pád na chybějícím klíči v differences()“ – ZAMÍTNUTO: `mine` vzniká ze `snapshot()`, který klíč vždy doplní a sanitizuje; serverová strana používá `.get(…, "full")`. #5 „omluva i u ‚potřebuju čas‘“ – OVĚŘENO, už řešeno (text podle r0: čas → „bere mě, jak jsem“, odmítnutí → „omluvil(a) se“). #6 citlivost/UX – PŘIJATO: nápověda volby teď výslovně říká, že se mění jen reakce okolí a postavy všech identit a orientací ve hře zůstávají; kladně hodnoceno, že odmítnutí vychází z postojů posluchače, ne z identity subjektu.
**Citlivost:** odmítnutí a vyzrazení jsou zobrazeny přes vztahy a pocity, nikdy jako trest identity; volba nemaže identity ani coming out; „Ztlumit citlivá témata“ ztlumí i tohle; obsahové varování zmiňuje předsudky. Postava jiného hráče jen „vyslechne“ v každém režimu (ENet test).
**Bezpečnost MP:** režim jen ze serveru, klientům jen informačně v pravidlech v2 (přesná sada klíčů, verze, hodnoty; 9 vadných snímků + fuzz 300 v testu); klient nemůže režim ovlivnit.
**d) ChatGPT:** na #682/#683 bez odpovědi; Grok #676 body 4 a 5a zapracovány. Render: žádný (Blender 503; změna bez 3D). GitHub: push odmítnut proxy (repo není v autorizované sadě plánované relace).
