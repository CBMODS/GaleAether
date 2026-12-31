#!/usr/bin/env python3
"""Generate Markdown release notes for GaleAether releases."""

import argparse
import hashlib
import sys
from pathlib import Path

TOP_LEVEL_FILES = (
    "Image.gz",
    "dtbo.img",
    "kernel-uapi-headers.tar.gz",
    "build-info.txt",
    "SHA256SUMS",
    "dtb/gale.dtb",
    "dtb/gale-overlay.dtbo",
)


def parse_kv(path: Path) -> dict:
    out = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            out[k.strip()] = v.strip()
    return out


def parse_sums(path: Path) -> dict:
    sums = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        parts = line.split(None, 1)
        if len(parts) == 2:
            sums[parts[1].strip()] = parts[0].strip()
    return sums


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--build-info", required=True)
    ap.add_argument("--sums", required=True)
    ap.add_argument("--bundle", required=True)
    ap.add_argument("--anykernel", default="")
    ap.add_argument("--run-id", required=True)
    args = ap.parse_args()

    info = parse_kv(Path(args.build_info))
    sums = parse_sums(Path(args.sums))
    bundle = Path(args.bundle)
    bundle_sha = hashlib.sha256(bundle.read_bytes()).hexdigest()
    bundle_name = bundle.name
    anykernel = Path(args.anykernel) if args.anykernel else None
    anykernel_name = anykernel.name if anykernel else ""
    anykernel_sha = hashlib.sha256(anykernel.read_bytes()).hexdigest() if anykernel else ""
    anykernel_size = anykernel.stat().st_size if anykernel else 0

    def v(key: str, default: str = "n/a") -> str:
        return info.get(key, default) or default

    lines = [
        f"# GaleAether {v('KERNEL_VERSION')} for gale",
        "",
        "Automated build of the **GaleAether** custom GKI 6.6 kernel for "
        "**Redmi 13C / POCO C65 (gale, MT6768/MT6769, arm64, 4 GB RAM)**.",
        "",
        "## Build",
        "",
        f"- Kernel version: `{v('KERNEL_VERSION')}`",
        f"- Kernel release string: `{v('KERNEL_RELEASE')}`",
        f"- Build date (UTC): `{v('BUILD_TIMESTAMP_UTC')}`",
        f"- Build mode: `{v('BUILD_MODE')}` (variant `{v('BUILD_VARIANT')}`)",
        f"- Workflow run: `{v('GALE_REPO')}` run `{args.run_id}`",
        f"- Project commit: `{v('GALE_GIT_SHA')}`",
        f"- Manifest: `{v('MANIFEST_URL')}` branch `{v('MANIFEST_BRANCH')}` @ `{v('MANIFEST_COMMIT')}`",
        f"- Kernel tree `{v('KERNEL_TREE', 'kernel-6.6')}` commit: `{v('KERNEL_COMMIT')}`",
        f"- Device modules `kernel_device_modules-6.6` commit: `{v('DEVICE_MODULES_COMMIT')}`",
        f"- MediaTek vendor modules commit: `{v('MEDIATEK_MODULES_COMMIT')}`",
        f"- `build/kernel` commit: `{v('BUILD_KERNEL_COMMIT')}`",
        f"- `build/bazel_mgk_rules` commit: `{v('MGK_RULES_COMMIT')}`",
        "",
        "## Features",
        "",
        f"- KernelSU Next: enabled=`{v('KERNELSU_ENABLED')}`, requested=`{v('KERNELSU_REVISION_REQUESTED')}`, "
        f"tag=`{v('KERNELSU_TAG')}`, commit=`{v('KERNELSU_COMMIT')}`, version=`{v('KERNELSU_VERSION')}`",
        f"- SSG I/O scheduler: enabled=`{v('SSG_ENABLED')}`",
        f"- Encore FAS (optional): enabled=`{v('ENCORE_FAS_ENABLED')}`, tag=`{v('ENCORE_FAS_TAG')}`, "
        f"commit=`{v('ENCORE_FAS_COMMIT')}`",
        f"- KallRecon (Encore submodule): url=`{v('KALLRECON_URL')}`, commit=`{v('KALLRECON_COMMIT')}`",
        f"- GKI bypass switches (version/ABI/protected modules): "
        f"`{v('ENABLE_VERSION_BYPASS')}` / `{v('ENABLE_ABI_BYPASS')}` / `{v('ENABLE_PROTECTED_MODULES_BYPASS')}`",
        "",
        "## ZRAM and memory",
        "",
        f"- ZRAM profile: `{v('ZRAM_PROFILE')}`",
        f"- ZRAM compressor selected in kernel config: `{v('ZRAM_DEFAULT_COMPRESSOR')}`",
        f"- Recommended ZRAM disksize: `{v('ZRAM_RECOMMENDED_DISKSIZE_MIB')}` MiB "
        f"(set by ROM/userspace; disksize is not a kernel Kconfig symbol)",
        f"- ZRAM writeback: `{v('ZRAM_WRITEBACK')}`; ZRAM/ZSMALLOC built as modules (`=m`)",
        f"- Memory tuning: {v('MEMORY_TUNING')}",
        f"- CPU/thermal: {v('CPU_THERMAL')}",
        f"- DroidSpace primitives: {v('DROIDSPACE')}",
        "",
        "## SHA256",
        "",
        f"- `{bundle_name}`: `{bundle_sha}`",
    ]
    if anykernel:
        lines.append(f"- `{anykernel_name}` ({anykernel_size} bytes): `{anykernel_sha}`")
    for name in TOP_LEVEL_FILES:
        if name in sums:
            lines.append(f"- `{name}`: `{sums[name]}`")
    lines += [
        "",
        "Full per-file checksums (including all modules, dtb and dtbo entries) are in the "
        "`SHA256SUMS` asset; the archive contains the complete `GaleAether/` artifact directory.",
        "",
        "## AnyKernel3 ZIP (kernel-only)",
        "",
    ]
    if anykernel:
        lines += [
            f"- File: `{anykernel_name}`",
            f"- SHA256: `{anykernel_sha}`",
            "",
            "This ZIP is built from the verified `Image.gz` and the AnyKernel3 installer "
            "(`anykernel.sh`, `tools/`, `META-INF/`). It replaces only the kernel in the active "
            "`boot` slot and preserves the existing ramdisk/dtb. It does **not** include or "
            "flash modules, `vendor_boot`, `vendor_dlkm`, `system_dlkm` or `dtbo`.",
            "",
            "Install only on `gale`/`gust` with an unlocked bootloader and a 6.6 ROM. Make a "
            "known-good `boot`/`vendor_boot`/`dtbo` backup first. If the ROM modules were built "
            "for a different kernel release they may fail to load; restore the stock boot image "
            "if the device does not boot. Hardware/boot validation is still required.",
        ]
    else:
        lines.append("- No AnyKernel3 ZIP was attached to this release.")
    lines += [
        "",
        "## Verification and flashing notes",
        "",
        "- Artifact integrity was verified with `sha256sum -c SHA256SUMS` before publishing.",
        "- `dtbo.img` is the raw MGK build output. It is **not** AVB-repacked or validated "
        "against a specific ROM; do not flash blindly.",
        "- Modules are grouped by expected partition (`modules/system_dlkm`, "
        "`modules/vendor_dlkm`, `modules/vendor_ramdisk`, `modules/misc`). The AnyKernel3 ZIP "
        "does not include them.",
        "- Compilation and static config validation do not prove boot or hardware "
        "functionality. Flash at your own risk and keep a known-good backup.",
        "",
    ]
    sys.stdout.write("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
