#!/usr/bin/env python3
"""Reproducible TS4 psychology alpha package builder (without EA game files)."""
from pathlib import Path
import json
import zipfile
import subprocess
import sys
import hashlib
import ast
import shutil

ROOT = Path(__file__).resolve().parent
PACKAGE = ROOT / "lifesim_psyche"
EXPORT = Path("/app/exports/lifesim/web")
BUILD = ROOT / "release"
SOURCE_MANIFEST = ROOT / "lifesim_psyche_catalog.json"
CATALOG_PATH = PACKAGE / "catalog.json"


def run():
    BUILD.mkdir(exist_ok=True)
    EXPORT.mkdir(parents=True, exist_ok=True)
    # Regenerate TS4-only extra social/physiological and adult-specific fields
    # from immutable Godot v20 catalog, avoiding accidental duplicates.
    subprocess.run([sys.executable, str(ROOT / "rebuild_catalog.py")],
                   cwd=str(ROOT), check=True, timeout=20)
    shutil.copyfile(SOURCE_MANIFEST, CATALOG_PATH)
    catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    py_files = sorted(PACKAGE.glob("*.py")) + [ROOT / "lifesim_psyche_bootstrap.py"]
    for p in py_files:
        ast.parse(p.read_text(encoding="utf-8"), filename=p.name, feature_version=(3, 7))
    tests = subprocess.run([sys.executable, "-m", "unittest", "discover", "-s", "tests", "-v"],
                           cwd=str(ROOT), capture_output=True, text=True, timeout=90)
    print("TEST_RC", tests.returncode, tests.stderr[-1700:], flush=True)
    if tests.returncode:
        raise RuntimeError("Unittests failed")
    template = (ROOT / "editor_template.html").read_text(encoding="utf-8")
    if template.count("__LIFESIM_CATALOG_JSON__") != 1:
        raise RuntimeError("Missing editor catalog embedding marker")
    editor = template.replace("__LIFESIM_CATALOG_JSON__",
        json.dumps(catalog, separators=(",", ":"), ensure_ascii=False).replace("</", "<\\/"))
    (BUILD / "editor.html").write_text(editor, encoding="utf-8")
    (EXPORT / "LifeSimPsychologyEditor.html").write_text(editor, encoding="utf-8")
    with zipfile.ZipFile(BUILD / "LifeSimPsychologyAlpha.ts4script", "w",
                         compression=zipfile.ZIP_DEFLATED) as output:
        for path in py_files + [CATALOG_PATH]:
            output.write(str(path), str(path.relative_to(ROOT)))
    filename = BUILD / "LifeSimPsychologyAlpha.zip"
    with zipfile.ZipFile(filename, "w", zipfile.ZIP_DEFLATED) as archive:
        for source in sorted(ROOT.rglob("*")):
            if (not source.is_file() or BUILD in source.parents or
                "__pycache__" in source.parts or source.name.endswith(".pyc")):
                continue
            archive.write(str(source), "source/" + str(source.relative_to(ROOT)))
        archive.write(str(BUILD / "LifeSimPsychologyAlpha.ts4script"),
                      "LifeSimPsychologyAlpha.ts4script")
        archive.write(str(BUILD / "editor.html"), "editor.html")
    out_path = EXPORT / filename.name
    shutil.copy2(filename, out_path)
    for p in [filename, BUILD / "LifeSimPsychologyAlpha.ts4script",
              BUILD / "editor.html", out_path]:
        data = p.read_bytes()
        print("ARTIFACT", p, "size", len(data),
              "sha256", hashlib.sha256(data).hexdigest()[:20], flush=True)
    with zipfile.ZipFile(filename) as z:
        print("BUNDLE_CONTENTS", z.namelist()[:30], flush=True)
    with zipfile.ZipFile(BUILD / "LifeSimPsychologyAlpha.ts4script") as z:
        print("SCRIPT_CONTENTS", z.namelist(), flush=True)
    print("COUNTS", len([s for s in catalog["slider_definitions"] if s["kind"]=="slider"]),
          len([s for s in catalog["slider_definitions"] if s["kind"]=="bool"]),
          len(catalog["emotions"]),len(catalog["memory_kinds"]), flush=True)


if __name__ == "__main__":
    run()