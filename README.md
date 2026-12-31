# GaleAether

Custom Android GKI 6.6 kernel project for **Redmi 13C / POCO C65**
(`gale`, MediaTek MT6768/MT6769, ARM64, 4 GB RAM, crDroid 13.2 / Android 17,
targets Android 15–17).

Kernel identity: `GaleAether` (`CONFIG_LOCALVERSION="-GaleAether"`).
Base kernel: Linux **6.6.143** from `kernel/common` branch
`android15-6.6-2026-10` (tag `android15-6.6-2026-10_r1`).

Included by default:

- KernelSU Next (`v3.4.2`) — `CONFIG_KSU=y`, official kernel integration layout
- SSG I/O scheduler (`CONFIG_MQ_IOSCHED_SSG=y`, `CONFIG_MQ_IOSCHED_SSG_CGROUP=y`)
- ZRAM/memory profile for 4 GB RAM (default: balanced, 3 GB recommended disksize, LZ4, writeback off)
- DroidSpace primitives (cgroups, namespaces, seccomp, overlayfs, SysV IPC, POSIX mqueue,
  IPv4/IPv6 NAT, bridge, TUN/VETH)

Optional (off by default): Encore FAS + KallRecon (`ENABLE_ENCORE_FAS=1`), and the three
GKI bypass switches (all default `0`).

> Status: compilation/CI and static config validation are automated. No hardware/boot
> validation is claimed by compilation alone. Keep a known-good boot/dtbo backup.

## Quick start (GitHub Actions)

1. Push this repository to GitHub (default branch `main`).
2. Actions → **Build GaleAether Kernel** → **Run workflow** with the safe defaults.
3. After success, Actions → **Release GaleAether Kernel** → **Run workflow**, supplying the
   successful build `run_id` and a `tag`.

Workflow inputs for `build.yml`:

| Input | Default | Notes |
|---|---|---|
| `kernel_version` | `6.6.143` | Must match `kernel-6.6/Makefile` synced from manifest |
| `kernelsu_revision` | `v3.4.2` | KernelSU Next tag or commit |
| `enable_ssg` | `true` | Apply SSG patch + Kconfig |
| `enable_encore_fas` | `false` | Experimental; also pulls KallRecon submodule |
| `enable_abi_bypass` | `false` | Unsafe GKI ABI bypass |
| `enable_version_bypass` | `false` | Unsafe GKI version bypass |
| `enable_protected_modules_bypass` | `false` | Unsafe GKI protected modules bypass |
| `zram_profile` | `balanced` | `balanced` (3 GB/LZ4), `performance` (4 GB/LZ4), `battery` (2 GB/ZSTD) |
| `build_mode` | `release` | `release` = user build; `debug` = user build + `CONFIG_KSU_DEBUG=y` |

Builds also run on pushes to `main` with safe defaults (docs-only changes are ignored).
Each build has a 240-minute timeout, frees runner disk space, and uploads:

- `GaleAether-build-<run_id>` — `out/GaleAether/` (kernel artifacts only)
- `GaleAether-logs-<run_id>` — `logs/` and `out/state/`

## Local build

Requirements: Linux x86_64 host with repo, git, python3, JDK 11 or 21 (prebuilt JDK 11 is
synced), build tools (`rsync bc cpio flex bison lz4 zip unzip libssl-dev`), ~60 GB disk,
16 GB RAM recommended.

```bash
./Kernel.sh
```

Useful overrides:

```bash
ENABLE_SSG=0 ./Kernel.sh
ENABLE_ENCORE_FAS=1 ./Kernel.sh
ZRAM_PROFILE=battery ./Kernel.sh
BUILD_MODE=debug ./Kernel.sh
SKIP_SYNC=1 ./Kernel.sh          # reuse existing ./kernel workspace
KERNEL_WORKDIR=/path ./Kernel.sh # place synced workspace elsewhere
```

The pipeline syncs the full halcyonlv 17.0 manifest into `./kernel`, applies patches,
integrates KernelSU Next/Encore, writes the device defconfig fragment, builds with the
MediaTek GKI (MGK) Kleaf target, validates `.config` and packages artifacts.

## Artifacts

`out/GaleAether/` layout:

```
GaleAether/
  Image.gz
  dtb/
    gale.dtb
    gale-overlay.dtbo
  dtbo.img
  modules/
    system_dlkm/      # 77 modules expected by ROM map
    vendor_dlkm/      # 197 modules
    vendor_ramdisk/   # 160 modules (may duplicate dlkm entries, like stock map)
    misc/             # remaining built .ko files
  kernel-uapi-headers.tar.gz
  build-info.txt
  SHA256SUMS
  GaleAether-6.6.143-gale-AnyKernel3.zip
  GaleAether-6.6.143-gale-AnyKernel3.zip.sha256
```

Only generated build artifacts are packaged (no source, no misc build directories).
`dtbo.img` is raw MGK output: not AVB-repacked, not verified for a specific ROM.

The AnyKernel3 ZIP is **kernel-only**: it contains `Image.gz` plus the AnyKernel3
installer and replaces only the kernel in the active `boot` slot (device check
`gale`/`gust`, A/B slot auto-detect). It does **not** contain or flash modules,
`vendor_boot`, `vendor_dlkm`, `system_dlkm` or `dtbo`. The MGK build target still
compiles device modules as a build side effect, but they are not required inside the
AnyKernel3 ZIP and are not included in it. See [Install guide](docs/install.md).

## Repository layout

```
.github/workflows/build.yml     CI build (workflow_dispatch + push main)
.github/workflows/release.yml   manual release publishing after successful build
Kernel.sh                       local/CI pipeline entry point
config/build.env                defaults and switches
config/gale_defconfig           base defconfig fragment
config/modules.json             gale ROM partition -> module map
scripts/                        setup, patch, config, build, validate, package scripts
patches/ssg/                    SSG I/O scheduler patch
patches/gale/                   identity/defconfig patches
docs/                           design, memory, DroidSpace, bypass, components, CI notes
logs/, out/                     generated outputs (gitignored)
```

## Documentation

- [Build design and source pins](docs/design.md)
- [ZRAM and memory tuning](docs/memory.md)
- [DroidSpace checklist](docs/droidspace.md)
- [GKI bypass switches](docs/bypass.md)
- [Components: SSG, KernelSU Next, Encore FAS/KallRecon, BBRv3](docs/components.md)
- [CI and release workflow](docs/ci.md)
- [Install guide (AnyKernel3)](docs/install.md)

## License

GPL-2.0 (see `LICENSE`). Upstream components retain their own licenses
(Linux kernel GPL-2.0, KernelSU Next GPL-2.0, Encore FAS GPL-2.0, KallRecon GPL-2.0).
