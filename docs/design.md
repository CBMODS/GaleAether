# Build design and source pins

## Source priority

Reference build notes: `https://github.com/xxblebleblexx/linux_playground` (branch `gki`) —
its GKI bypass patch logic (`scripts/kernel_setup.sh`) and AOSP build-reference command were
reviewed. Its AOSP `common/` layout does not match this device manifest.

Starting infrastructure: **Moonbeam/Mayuri gale MGK workspace** via
`https://github.com/halcyonlv/kernel_xiaomi_gale_manifest` branch `17.0`.

## Exact synced sources

| Project | Source | Revision | Notes |
|---|---|---|---|
| Manifest | `https://github.com/halcyonlv/kernel_xiaomi_gale_manifest` | branch `17.0`, head `483e58f04746e0fb9bffc9d4295237a2d415adb3` at inspection | HTTPS remotes only |
| Kernel | `kernel/common` | branch `android15-6.6-2026-10`, head `57ed9d99baceb6c1ee294e9eadc0ab2c4dd4bc61` (2026-12-24) | Makefile `6.6.143` |
| Kernel tag alternative | `kernel/common` | tag `android15-6.6-2026-10_r1` peels to `170954b20ad9307c64c3ce705b609f50852e65ad` | Also `6.6.143`; pin via `KERNEL_TAG=...` or `KERNEL_COMMIT=...` |
| Device modules | `halcyonlv/kernel_xiaomi_gale-modules` (path `kernel_device_modules-6.6`) | branch `17.0` as resolved by manifest | MediaTek/GKI device modules, DTB/DTBO, overlay configs |
| Vendor modules | `halcyonlv/kernel_xiaomi_gale-mediatek_modules` | as resolved by manifest | Preserved untouched |
| Kleaf rules | `halcyonproject/kernel_build_bazel_mgk_rules` | branch `17.0` | MGK build rules |
| KernelSU Next | `https://github.com/KernelSU-Next/KernelSU-Next` | tag `v3.4.2` = `4c706b5938665866ebe16944a481a7b91e3396af` | Full clone needed for `KSU_GIT_VERSION` |
| Encore FAS (optional) | `https://github.com/rem01project/encore_fas` | pinned `e8bf97f04fa7521a961f3f5069be65089f7eb619` (upstream HEAD, no tags at inspection) | Submodule KallRecon |
| KallRecon (optional, submodule) | `https://github.com/Dere3046/KallRecon.git` | resolved by Encore submodule commit | GPL-2.0, only pulled when Encore enabled |

The sync script records the actual resolved commits in `out/state/source-info.env` and writes
the repo manifest snapshot `out/state/manifest-resolved.xml`; `build-info.txt` carries them
into artifacts.

Kernel version is verified after sync: `kernel-6.6/Makefile` `VERSION.PATCHLEVEL.SUBLEVEL`
must equal `KERNEL_VERSION` (`6.6.143` default). On mismatch the build fails with a message
suggesting `KERNEL_COMMIT`/`KERNEL_TAG`.

## Build command deviation (MGK vs AOSP GKI)

Required reference command for AOSP GKI layouts:

```bash
tools/bazel run --config=fast //common:kernel_aarch64_dist -- --destdir=out/dist
```

The gale 17.0 manifest has **no `common/` target**; the kernel tree is `kernel-6.6` and the
device build is MGK. Actual entry point:

```bash
./build_mgk_64_k66.sh
```

That wrapper runs `kernel_device_modules-6.6/build.sh`, which sources
`kernel/kleaf/_setup_env.sh` and invokes `tools/bazel` with:

- `--experimental_writable_outputs --noenable_bzlmod --config=stamp --nogzip_is_pigz`
- `--//build/bazel_mgk_rules:kernel_version=6.6`
- target `//kernel_device_modules-6.6:mgk_64_k66_<scope>_modules_install.user`
- dist target `//kernel_device_modules-6.6:mgk_64_k66_<scope>_dist.user -- --dist_dir=out/dist`

`<scope>` is resolved by `build.sh` (`internal` when `vendor/mediatek/tests/kernel` exists,
otherwise `customer`). The wrapper flattens outputs to `out/mgk_64_k66/dist`, which is the
artifact source.

Kleaf target existence is guaranteed by the synced `kernel_device_modules-6.6/BUILD.bazel`.
No raw `KBUILD_CFLAGS` override (`-mllvm -enable-ml-inliner=release
-mllvm -enable-ml-regalloc=release`) is injected: MGK/Kleaf already selects its clang
toolchain and per-target flags; forcing global `KBUILD_CFLAGS` could conflict with MGK LTO
settings. The flags remain only an AOSP-reference option and were not applied.

## MGK defconfig fragment mechanism

The MediaTek stack merges `gki_defconfig` + `mgk_64_k66_defconfig` + overlays
(`mt6768_overlay.config`, `isee400_overlay.config`, `gale.config`) + our fragment.
`scripts/kernel_setup.sh configure`:

1. Concatenates, in order: `config/gale_defconfig`, `out/state/fragments/ssg.fragment`,
   `kernelsu.fragment`, `encore.fragment`, `zram.fragment` into
   `kernel_device_modules-6.6/galeaether.fragment`.
2. Appends `exports_files(["galeaether.fragment"], visibility = ["//visibility:public"])` to
   `kernel_device_modules-6.6/BUILD.bazel` (idempotent).
3. Adds `--defconfig_fragment=//kernel_device_modules-6.6:galeaether.fragment` after
   `--noenable_bzlmod` in `kernel_device_modules-6.6/build.sh` (idempotent).

Kernel identity is enforced twice: `patches/gale/rename.patch` updates
`arch/arm64/configs/gki_defconfig` to `CONFIG_LOCALVERSION="-GaleAether"` +
`CONFIG_LOCALVERSION_AUTO=n`, and `config/gale_defconfig` repeats the same values in the
last-merged fragment.

Dirty-version suffixes (-dirty / -maybe-dirty) are stripped from
`build/kernel/kleaf/workspace_status_stamp.py`, `build/kernel/kleaf/impl/stamp.bzl`,
`kernel-6.6/scripts/setlocalversion`, and KernelSU Next `kernel/Kbuild` (idempotent seds).

## Pipeline phases

`Kernel.sh` runs:

1. `scripts/kernel_setup.sh init` — repo init/sync, optional pin, version check, source info
2. `scripts/apply_patches.sh` — gale patches + SSG patch/fragment when enabled
3. `scripts/setup_kernelsu.sh` — KernelSU Next clone/checkout + Kbuild integration
4. `scripts/setup_encore.sh` — Encore FAS + KallRecon when enabled
5. `scripts/configure_zram.sh` — profile-specific fragment
6. `scripts/kernel_setup.sh bypass` — GKI bypass switches (all default off)
7. `scripts/kernel_setup.sh configure` — fragment assembly + Bazel wiring
8. `scripts/kernel_setup.sh clean_dirty` — remove dirty version suffixes
9. `scripts/build_kernel.sh` — run `./build_mgk_64_k66.sh`, capture log/state
10. `scripts/validate_config.sh` + `scripts/validate_memory.sh` — fail on missing requirements
11. `scripts/package_artifacts.sh` — build `GaleAether/`, module classification, `SHA256SUMS`

## Preserved MediaTek interfaces

Only kernel/common (GKI) files listed above and the generated device fragment are modified.
MediaTek vendor modules, device modules, DTB/DTBO, overlays and module load lists are
untouched. `CONFIG_ZRAM=m` / `CONFIG_ZSMALLOC=m` stay modules so the ROM's
`system_dlkm` module layout and `modules.load` expectations are preserved.
