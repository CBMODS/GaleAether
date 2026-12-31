#!/usr/bin/env bash
# Verify a GaleAether kernel-only AnyKernel3 ZIP.
# Usage: verify_anykernel.sh <zip> [expected-Image.gz]
set -euo pipefail

ZIP="${1:?usage: verify_anykernel.sh <zip> [expected-Image.gz]}"
EXPECTED_IMAGE="${2:-}"

[ -f "$ZIP" ] || { echo "ERROR: AnyKernel3 ZIP missing: $ZIP" >&2; exit 1; }
[ -s "$ZIP" ] || { echo "ERROR: AnyKernel3 ZIP empty: $ZIP" >&2; exit 1; }

python3 - "$ZIP" "$EXPECTED_IMAGE" <<'PY'
import hashlib
import re
import sys
import zipfile
from pathlib import Path

zip_path = Path(sys.argv[1])
expected_image = Path(sys.argv[2]) if sys.argv[2] else None

required = {
    "anykernel.sh",
    "META-INF/com/google/android/update-binary",
    "META-INF/com/google/android/updater-script",
    "tools/ak3-core.sh",
    "tools/magiskboot",
    "tools/busybox",
    "LICENSE",
    "Image.gz",
}

with zipfile.ZipFile(zip_path) as zf:
    bad = zf.testzip()
    if bad is not None:
        raise SystemExit(f"ERROR: corrupt ZIP entry: {bad}")
    names = set(zf.namelist())
    missing = sorted(required - names)
    if missing:
        raise SystemExit("ERROR: missing AnyKernel3 entries: " + ", ".join(missing))

    # Kernel-only package: no modules or extra partition images.
    forbidden = []
    for name in names:
        if name.endswith(".ko"):
            forbidden.append(name)
        if name in {"dtb", "dtbo.img", "vendor_boot.img", "vendor_dlkm.img", "system_dlkm.img"}:
            forbidden.append(name)
    if forbidden:
        raise SystemExit("ERROR: kernel-only AnyKernel3 ZIP contains forbidden entries: " + ", ".join(sorted(forbidden)[:10]))

    props = zf.read("anykernel.sh").decode("utf-8", errors="strict")
    checks = {
        r"^do\.devicecheck=1$": "device check enabled",
        r"^do\.modules=0$": "modules disabled",
        r"^do\.systemless=0$": "systemless disabled",
        r"^device\.name1=gale$": "gale device entry",
        r"^device\.name2=gust$": "gust device entry",
        r"^block=boot$": "boot target",
        r"^is_slot_device=auto$": "A/B slot auto-detect",
        r"^no_magisk_check=1$": "ramdisk-preserving mode",
    }
    for pattern, label in checks.items():
        if not re.search(pattern, props, re.M):
            raise SystemExit(f"ERROR: anykernel.sh failed check: {label} ({pattern})")
    m = re.search(r"^kernel\.string=(.+)$", props, re.M)
    if not m or "GaleAether" not in m.group(1):
        raise SystemExit("ERROR: anykernel.sh kernel.string missing GaleAether identity")

    for name in (
        "META-INF/com/google/android/update-binary",
        "tools/magiskboot",
        "tools/busybox",
    ):
        mode = (zf.getinfo(name).external_attr >> 16) & 0o777
        if not (mode & 0o111):
            raise SystemExit(f"ERROR: {name} is not executable in ZIP (mode {oct(mode)})")

    image_data = zf.read("Image.gz")
    if not image_data.startswith(b"\x1f\x8b"):
        raise SystemExit("ERROR: Image.gz in ZIP is not gzip data")
    if expected_image is not None:
        if not expected_image.is_file():
            raise SystemExit(f"ERROR: expected Image.gz missing: {expected_image}")
        if image_data != expected_image.read_bytes():
            raise SystemExit("ERROR: Image.gz in AnyKernel3 ZIP differs from artifact Image.gz")

    digest = hashlib.sha256(zip_path.read_bytes()).hexdigest()
    print(f"AnyKernel3 ZIP verified: {zip_path.name} ({zip_path.stat().st_size} bytes, sha256 {digest})")
PY
