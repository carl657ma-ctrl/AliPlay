#!/usr/bin/env python3
"""Exports XCTest PNG screenshot attachments from an .xcresult bundle with clean filenames."""
import json
import pathlib
import re
import shutil
import subprocess
import sys


def main() -> int:
    if len(sys.argv) != 3:
        print(f"Usage: {sys.argv[0]} <path.xcresult> <output-dir>", file=sys.stderr)
        return 2

    xcresult = pathlib.Path(sys.argv[1])
    out_dir = pathlib.Path(sys.argv[2])
    raw_dir = out_dir / "_raw"

    if out_dir.exists():
        shutil.rmtree(out_dir)
    raw_dir.mkdir(parents=True, exist_ok=True)

    subprocess.run(
        [
            "xcrun",
            "xcresulttool",
            "export",
            "attachments",
            "--path",
            str(xcresult),
            "--output-path",
            str(raw_dir),
        ],
        check=True,
    )

    manifest_path = raw_dir / "manifest.json"
    exported_count = 0

    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        entries = manifest if isinstance(manifest, list) else manifest.get("testResults", [])
        for test_entry in entries:
            for att in test_entry.get("attachments", []):
                exported_file = att.get("exportedFileName")
                suggested = att.get("suggestedHumanReadableName") or exported_file or ""
                if not exported_file or not exported_file.lower().endswith(".png"):
                    continue
                src = raw_dir / exported_file
                if not src.exists():
                    continue
                # Extract clean base name (e.g. "01_home_empty_light_0_UUID.png" -> "01_home_empty_light.png")
                clean = re.sub(r"_\d+_[0-9A-Fa-f-]{36}(?=\.png$)", "", suggested)
                clean = re.sub(r"[^A-Za-z0-9_.-]+", "_", clean)
                if not clean.lower().endswith(".png"):
                    clean += ".png"
                dst = out_dir / clean
                shutil.copy2(src, dst)
                print(f"Exported screenshot: {dst.name}")
                exported_count += 1
    else:
        for png in sorted(raw_dir.rglob("*.png")):
            shutil.copy2(png, out_dir / png.name)
            print(f"Exported screenshot: {png.name}")
            exported_count += 1

    shutil.rmtree(raw_dir, ignore_errors=True)
    print(f"Total screenshots exported: {exported_count}")
    if exported_count == 0:
        print("ERROR: Zero screenshots were exported from xcresult!", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
