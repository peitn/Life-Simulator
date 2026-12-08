# Dlouhý test ukládání domácnosti ve třech procesech

`test_household_resume.tscn` bez přepínače stále provede původní celý
30denní test. Pro krátký limit jednoho běhu použij na Linuxu tři oddělené
procesy v čerstvém společném testovacím profilu:

```bash
qa_dir="$(mktemp -d)"
export XDG_DATA_HOME="$qa_dir/data"
export XDG_CONFIG_HOME="$qa_dir/config"
export XDG_CACHE_HOME="$qa_dir/cache"
for track in resumed control compare; do
  timeout 115s godot --headless --path . res://tests/test_household_resume.tscn -- "--household-resume-track=$track" || exit 1
done
```

Běh `resumed` ukládá a z disku obnovuje všech sedm postav každých pět
herních dnů. Běh `control` začíná nezávisle se stejnou sadou postav a
časem, bez uložení nebo načtení hry. `compare` v čerstvém profilu
porovná oba snapshoty přesně; jednotlivé běhy samy o sobě ještě
nepotvrzují determinismus. Každé opakování musí použít nový profil,
aby se výsledek nemohl zaměnit se starým snapshotem.
