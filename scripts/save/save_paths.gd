extends RefCounted
## Kam se ukládá offline domácnost – jediné pravidlo pro hlavní menu (Pokračovat) i svět (main.gd).
## Dřív si ho každý odvozoval sám a v okně se rozcházely: svět s osmi dospělými ukládal do
## user://saves_extreme8, menu hledalo v user://saves (QA ChatGPT #665). Výzva osmi dospělých má vlastní
## složku, aby nepřepsala staré malé domácnosti v user://saves. Bez závislosti na scéně (audit Gemini).

const SAVE_DIR_CLASSIC := "user://saves"
const SAVE_DIR_EIGHT := "user://saves_extreme8"


## Výchozí velikost domácnosti: v okně (ne headless, ne --test) osm dospělých, jinak původní tři.
static func eight_household_default(cfg: Dictionary, test_mode: bool) -> bool:
	return bool(cfg.get("eight_member_household", DisplayServer.get_name() != "headless" and not test_mode))


## Složka offline uložení pro danou spouštěcí konfiguraci; výslovná cfg["save_directory"] má přednost.
static func offline_save_directory(cfg: Dictionary, test_mode: bool) -> String:
	if cfg.has("save_directory"):
		return String(cfg["save_directory"])
	return SAVE_DIR_EIGHT if eight_household_default(cfg, test_mode) else SAVE_DIR_CLASSIC
