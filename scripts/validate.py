#!/usr/bin/env python3
"""Cross-platform validator for the skills repository (zero external dependencies)."""

from __future__ import annotations

import argparse
import os
import re
import sys
from pathlib import Path

VALID_TIERS = {"global", "project"}
REF_PATTERN = re.compile(
    r"(?<![A-Za-z0-9/])((?:references|scripts|templates|agents)/[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*)"
)
HARNESS_DEP_PATTERN = re.compile(
    r"(?<![A-Za-z0-9-])[a-z][a-z0-9]*(?:-[a-z0-9]+)+(?![A-Za-z0-9-])"
)
# Non-skill terms appearing inside prose cells of harness-doctor/references/skill-dependencies.md
HARNESS_NON_SKILL_TERMS = {"acceptance-gates", "code-navigation", "skills-index"}


def parse_frontmatter(lines: list[str], rel: str, errors: list[str]) -> dict[str, str] | None:
    if len(lines) < 3 or lines[0].strip() != "---":
        errors.append(f"{rel}: missing opening frontmatter delimiter")
        return None
    close = next((i for i in range(1, len(lines)) if lines[i].strip() == "---"), -1)
    if close < 0:
        errors.append(f"{rel}: missing closing frontmatter delimiter")
        return None
    fm_text = "\n".join(lines[1:close])
    fields: dict[str, str] = {}
    for key in ("name", "description"):
        m = re.search(rf"(?m)^{key}:\s*(.+)$", fm_text)
        fields[key] = m.group(1).strip().strip('"').strip("'") if m else ""
    return fields


def parse_catalog(catalog_path: Path, errors: list[str]) -> tuple[set[str], dict[str, dict[str, object]]]:
    categories: set[str] = set()
    entries: dict[str, dict[str, object]] = {}
    if not catalog_path.is_file():
        errors.append("catalog.yaml is missing")
        return categories, entries

    in_categories = False
    in_skills = False
    current_name: str | None = None
    in_refs = False
    in_profiles = False

    for raw in catalog_path.read_text(encoding="utf-8").splitlines():
        stripped = raw.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if raw.startswith("categories:"):
            in_categories, in_skills = True, False
            continue
        if raw.startswith("skills:"):
            in_categories, in_skills = False, True
            continue
        if in_categories:
            mc = re.match(r"^\s{2}([a-z0-9-]+):\s+", raw)
            if mc:
                categories.add(mc.group(1))
            continue
        if not in_skills:
            continue

        m_name = re.match(r"^\s{2}- name:\s*([^\s#]+)\s*$", raw)
        if m_name:
            name = m_name.group(1)
            if name in entries:
                errors.append(f"catalog.yaml: duplicate skill '{name}'")
            entries[name] = {"references": [], "profiles": []}
            current_name = name
            in_refs = False
            in_profiles = False
            continue

        if current_name is None:
            continue

        entry = entries[current_name]
        if re.match(r"^\s{4}references:\s*\[\s*\]\s*$", raw):
            in_refs = False
            in_profiles = False
            continue
        if re.match(r"^\s{4}references:\s*$", raw):
            in_refs = True
            in_profiles = False
            continue
        if re.match(r"^\s{4}profiles:\s*\[\s*(.*?)\s*\]\s*$", raw):
            m_inline = re.match(r"^\s{4}profiles:\s*\[\s*(.*?)\s*\]\s*$", raw)
            raw_list = m_inline.group(1).strip() if m_inline else ""
            entry["profiles"] = [p.strip() for p in raw_list.split(",") if p.strip()]
            in_refs = False
            in_profiles = False
            continue
        if re.match(r"^\s{4}profiles:\s*$", raw):
            in_profiles = True
            in_refs = False
            continue

        if in_refs and re.match(r"^\s{6}-\s+", raw):
            entry["references"].append(re.sub(r"^\s{6}-\s+", "", raw).strip())  # type: ignore[union-attr]
            continue
        if in_profiles and re.match(r"^\s{6}-\s+", raw):
            entry["profiles"].append(re.sub(r"^\s{6}-\s+", "", raw).strip())  # type: ignore[union-attr]
            continue

        in_refs = False
        in_profiles = False
        for key in ("category", "status", "tier", "third_party", "description"):
            mk = re.match(rf"^\s{{4}}{key}:\s*(.+)$", raw)
            if mk:
                val = mk.group(1).strip()
                if key == "description":
                    val = val.strip('"').strip("'")
                entry[key] = val
                break

    return categories, entries


def check_harness_dependencies(root: Path, harness_root: Path, errors: list[str]) -> int:
    manifest = harness_root / "skills/harness-doctor/references/skill-dependencies.md"
    if not manifest.is_file():
        return -1
    deps: set[str] = set()
    for line in manifest.read_text(encoding="utf-8").splitlines():
        if not line.startswith("|"):
            continue
        cells = line.split("|")
        if len(cells) < 4:
            continue
        values = " ".join(cells[2:-1])
        for m in HARNESS_DEP_PATTERN.finditer(values):
            deps.add(m.group(0))
    for dep in sorted(deps):
        if dep in HARNESS_NON_SKILL_TERMS:
            continue
        if not (root / dep / "SKILL.md").is_file():
            errors.append(f"harness dependency missing source skill: {dep}")
    return len(deps - HARNESS_NON_SKILL_TERMS)


def check_sync(root: Path, disk_skills: set[str], target_dir: Path, warnings: list[str], errors: list[str]) -> int:
    if not target_dir.is_dir():
        warnings.append(f"sync target does not exist: {target_dir}")
        return 0
    drift = 0
    for name in sorted(disk_skills):
        dest = target_dir / name
        src = root / name
        if not dest.exists() and not dest.is_symlink():
            warnings.append(f"sync: skill '{name}' not present in {target_dir}")
            drift += 1
            continue
        if dest.is_symlink():
            try:
                resolved = dest.resolve(strict=True)
            except FileNotFoundError:
                errors.append(f"sync: broken symlink {dest}")
                drift += 1
                continue
            if resolved != src.resolve():
                errors.append(f"sync: symlink {dest} points to {resolved}, expected {src.resolve()}")
                drift += 1
        else:
            errors.append(f"sync: '{name}' in {target_dir} is a copy directory (drift risk), expected symlink to {src}")
            drift += 1
    # Broken symlinks inside target_dir pointing back into root
    for entry in sorted(target_dir.iterdir()):
        if entry.is_symlink() and not entry.exists():
            raw_target = os.readlink(entry)
            if str(root) in raw_target:
                errors.append(f"sync: dangling symlink into repo: {entry} -> {raw_target}")
                drift += 1
    return drift


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate skills repository")
    parser.add_argument("--strict", action="store_true", help="Treat warnings as errors")
    parser.add_argument("--check-sync", action="store_true", help="Verify ~/.agents/skills symlinks match repo")
    parser.add_argument(
        "--sync-target",
        default=os.path.expanduser("~/.agents/skills"),
        help="Target directory for --check-sync (default: ~/.agents/skills)",
    )
    parser.add_argument(
        "--harness-root",
        default=None,
        help="Path to harness-engineering repo (defaults to ../harness-engineering)",
    )
    args = parser.parse_args()

    root = Path(__file__).resolve().parent.parent
    errors: list[str] = []
    warnings: list[str] = []

    categories, catalog = parse_catalog(root / "catalog.yaml", errors)
    disk_dirs = sorted(
        p for p in root.iterdir() if p.is_dir() and (p / "SKILL.md").is_file()
    )
    disk_skills = {p.name for p in disk_dirs}

    for skill_dir in disk_dirs:
        rel = skill_dir.name
        skill_md = skill_dir / "SKILL.md"
        text = skill_md.read_text(encoding="utf-8")
        lines = text.splitlines()
        fm = parse_frontmatter(lines, rel, errors)
        if fm is None:
            continue

        cat_entry = catalog.get(rel, {})
        is_third_party = str(cat_entry.get("third_party", "")).lower() == "true"

        name = fm["name"]
        desc = fm["description"]
        if not name:
            errors.append(f"{rel}: missing name")
        elif name != rel:
            errors.append(f"{rel}: name '{name}' does not match directory '{rel}'")

        if not desc:
            errors.append(f"{rel}: missing description")
        elif len(desc) > 150 and not is_third_party:
            errors.append(f"{rel}: description is {len(desc)} characters; limit is 150")

        if len(lines) > 400:
            errors.append(f"{rel}: {len(lines)} lines exceeds the 400-line repository limit")
        elif len(lines) > 250 and not (skill_dir / "references").is_dir():
            warnings.append(f"{rel}: {len(lines)} lines and no references/; split into references/")

        for ref in sorted(set(REF_PATTERN.findall(text))):
            ref_path = skill_dir / ref
            if not ref_path.is_file() or ref_path.stat().st_size == 0:
                errors.append(f"{rel}: referenced path '{ref}' is missing or empty")

        if rel not in catalog:
            errors.append(f"catalog.yaml: missing skill '{rel}'")
        else:
            if "description" not in cat_entry:
                errors.append(f"catalog.yaml: skill '{rel}' is missing description")
            elif cat_entry["description"] != desc:
                errors.append(f"catalog.yaml: description for '{rel}' does not match SKILL.md")
            cat_val = str(cat_entry.get("category", ""))
            if cat_val not in categories:
                errors.append(f"catalog.yaml: skill '{rel}' has invalid category '{cat_val}'")
            tier_val = str(cat_entry.get("tier", ""))
            if tier_val and tier_val not in VALID_TIERS:
                errors.append(f"catalog.yaml: skill '{rel}' has invalid tier '{tier_val}'")

    for name in sorted(set(catalog) - disk_skills):
        errors.append(f"catalog.yaml: unknown skill '{name}'")

    harness_root = Path(args.harness_root) if args.harness_root else root.parent / "harness-engineering"
    harness_count = check_harness_dependencies(root, harness_root, errors)

    drift_count = 0
    if args.check_sync:
        drift_count = check_sync(root, disk_skills, Path(args.sync_target), warnings, errors)

    for w in warnings:
        print(f"WARN  {w}")
    for e in errors:
        print(f"ERROR {e}")

    harness_msg = (
        f", harness_deps={harness_count}" if harness_count >= 0 else ", harness_deps=skipped"
    )
    sync_msg = f", sync_drift={drift_count}" if args.check_sync else ""
    print(
        f"Checked {len(disk_dirs)} skills: {len(errors)} errors, {len(warnings)} warnings"
        f"{harness_msg}{sync_msg}."
    )
    if errors or (args.strict and warnings):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
