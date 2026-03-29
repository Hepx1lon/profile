#!/usr/bin/env bash
# Generates stats.json from local repos using cloc.
# Run from the profile repo root: ./update-stats.sh

set -euo pipefail

REPOS=(
  "$HOME/projects/SEmillIA"
  "$HOME/projects/ArsenicTelemetry"
  "$HOME/projects/SGRLOgistics"
  "$HOME/projects/claudia"
  "$HOME/projects/design-os"
  "$HOME/projects/lk32-viewer"
  "$HOME/projects/dotfiles"
  "$HOME/projects/Hepx1lon"
  "$HOME/projects/profile"
)

EXCLUDE="node_modules,.angular,dist,coverage,.nx,.git,__pycache__,.venv,.cache,.next,build,vendor"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TMPDIR_STATS=$(mktemp -d)
trap 'rm -rf "$TMPDIR_STATS"' EXIT

echo "Scanning repos..."

for repo in "${REPOS[@]}"; do
  if [[ -d "$repo" ]]; then
    name=$(basename "$repo")
    echo "  → $name"
    cloc "$repo" --json --quiet --exclude-dir="$EXCLUDE" > "$TMPDIR_STATS/$name.json" 2>/dev/null || true
  fi
done

echo "Aggregating..."

python3 - "$TMPDIR_STATS" "$SCRIPT_DIR/stats.json" <<'PYEOF'
import sys, json, glob, os
from datetime import datetime, timezone

tmpdir = sys.argv[1]
outpath = sys.argv[2]

# Language grouping: map cloc names → display names
LANG_MAP = {
    "TypeScript": "TypeScript",
    "JavaScript": "TypeScript",  # group with TS
    "C++": "C / C++",
    "C": "C / C++",
    "C/C++ Header": "C / C++",
    "Arduino Sketch": "Arduino Sketch",
    "Python": "Python",
    "HTML": "HTML / CSS",
    "CSS": "HTML / CSS",
    "SCSS": "HTML / CSS",
    "Bourne Shell": "Bash / Shell",
    "Bourne Again Shell": "Bash / Shell",
    "Zsh": "Bash / Shell",
    "SQL": "SQL / Prisma",
    "Prisma Schema": "SQL / Prisma",
    "HCL": "Terraform / HCL",
    "JSX": "TypeScript",
    "TSX": "TypeScript",
    "Rust": "Rust",
}

# Colors for each display language
LANG_COLORS = {
    "TypeScript": "var(--teal)",
    "C / C++": "var(--coral)",
    "Python": "var(--blue)",
    "HTML / CSS": "var(--amber)",
    "Arduino Sketch": "var(--coral)",
    "Terraform / HCL": "var(--amber)",
    "SQL / Prisma": "var(--teal)",
    "Bash / Shell": "var(--purple)",
    "Rust": "var(--coral)",
}

# Non-authored: generated, config, data, or misidentified — excluded from "authored" count
NON_AUTHORED = {"YAML", "JSON", "Markdown", "Text", "XML", "INI", "Properties", "Dockerfile",
                "make", "CMake", "Meson", "TOML", "SVG", "D", "CSV", "XSLT",
                "Protocol Buffers", "Nix", "Starlark", "m4", "Assembly",
                "Objective-C", "Objective-C++", "Perl", "Ruby", "Groovy",
                "Jupyter Notebook", "reStructuredText"}

aggregated = {}  # display_name → {files, code}
total_code = 0
total_files = 0
authored_code = 0
authored_files = 0

for fpath in sorted(glob.glob(os.path.join(tmpdir, "*.json"))):
    try:
        with open(fpath) as f:
            data = json.load(f)
    except (json.JSONDecodeError, FileNotFoundError):
        continue

    for lang, stats in data.items():
        if lang in ("header", "SUM"):
            continue
        if not isinstance(stats, dict):
            continue

        code = stats.get("code", 0)
        files = stats.get("nFiles", 0)
        total_code += code
        total_files += files

        is_non_authored = lang in NON_AUTHORED

        display = LANG_MAP.get(lang)
        if display is None:
            if is_non_authored:
                continue
            display = lang

        if not is_non_authored:
            authored_code += code
            authored_files += files

        if display not in aggregated:
            aggregated[display] = {"files": 0, "code": 0}
        aggregated[display]["files"] += files
        aggregated[display]["code"] += code

# Sort by code descending
sorted_langs = sorted(aggregated.items(), key=lambda x: x[1]["code"], reverse=True)

# Build language table (top entries that matter)
lang_table = []
for name, stats in sorted_langs:
    if stats["code"] < 100:
        continue
    share = round(stats["code"] / authored_code * 100) if authored_code > 0 else 0
    if share < 1:
        continue
    lang_table.append({
        "name": name,
        "files": stats["files"],
        "code": stats["code"],
        "share": share,
        "color": LANG_COLORS.get(name, "var(--text-sec)"),
    })

result = {
    "generated": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
    "total_lines": total_code,
    "total_files": total_files,
    "authored_code": authored_code,
    "authored_files": authored_files,
    "languages": lang_table,
}

with open(outpath, "w") as f:
    json.dump(result, f, indent=2)

print(f"  Total: {total_code:,} lines across {total_files:,} files")
print(f"  Authored: {authored_code:,} lines across {authored_files:,} files")
print(f"  Languages: {len(lang_table)}")
print(f"  Written to {outpath}")
PYEOF

echo "Done."
