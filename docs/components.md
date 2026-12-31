# Components

## KernelSU Next

- Repo: `https://github.com/KernelSU-Next/KernelSU-Next.git`
- Pinned revision: tag `v3.4.2` = `4c706b5938665866ebe16944a481a7b91e3396af`
- Integration (`scripts/setup_kernelsu.sh`) matches the official kernel integration layout:
  full clone at `kernel-6.6/KernelSU-Next` (full history is required because `Kbuild`
  computes `KSU_GIT_VERSION` with `git rev-list --count HEAD` and checks git root),
  symlink `drivers/kernelsu -> ../KernelSU-Next/kernel`,
  `obj-$(CONFIG_KSU) += kernelsu/` in `drivers/Makefile`,
  `source "drivers/kernelsu/Kconfig"` before `endmenu` in `drivers/Kconfig`.
- Kleaf/Bazel materializes `drivers/kernelsu` as a plain directory in the sandbox
  (the symlink target's `.git` is not visible), so KernelSU's own Kbuild git
  detection falls back to `KSU_VERSION=1` / `v0.0.1`. `setup_kernelsu.sh` therefore
  injects the exact values from the pinned clone into `KernelSU-Next/kernel/Kbuild`
  (`KSU_GIT_VERSION := <rev-list count>`, `KSU_GIT_TAG := <tag>`,
  `KSU_GIT_VERSION_VALID := 1`) before the Kbuild version calculation. For `v3.4.2`
  this yields `KSU_VERSION=33355`, tag `v3.4.2`; CI validates the build log.
- Fragment: `CONFIG_KSU=y` (plus `CONFIG_KSU_DEBUG=y` only when `BUILD_MODE=debug`).
  v3.4.2 Kconfig has only `KSU`, `KSU_DEBUG`, `KSU_DISABLE_MANAGER`, `KSU_DISABLE_POLICY`,
  `KSU_X86_PATCH_SYSCALL_DISPATCHER`; stale symbols such as `KSU_MANUAL_HOOK`,
  `KSU_TRACEPOINT_HOOK`, `KSU_UML` are not set.
- Manager install inside Android/boot image is outside this kernel build; use the official
  KernelSU Next manager app matching the kernel.
- **Balanced profile**: this is a KernelSU Next manager-side setting/profile, not a kernel
  Kconfig symbol. Nothing in kernel source implements it; configure it in the manager after
  boot if the manager version exposes it. No unsupported kernel option is invented.
- No BakaSU, no SUSFS patches are applied.

## SSG I/O scheduler (enabled by default)

- Patch: `patches/ssg/0001-Import-ssg-from-a05m.patch` (from wulan17/a05m import via gale
  reference builds; header commit `9324a2b860678854f22b42e423ca52bd438a6885`).
- Adds `block/ssg-iosched.c`, `ssg-cgroup.c`, `ssg-stat.c`, `ssg.h`, `blk-sec.h`, hooks
  `block/elevator.c` and `block/Makefile`, and Kconfig options `MQ_IOSCHED_SSG` and
  `MQ_IOSCHED_SSG_CGROUP` in `block/Kconfig.iosched`.
- Dependencies verified: `MQ_IOSCHED_SSG_CGROUP` depends on `BLK_CGROUP` and
  `MQ_IOSCHED_SSG`; `CONFIG_BLK_CGROUP=y` is already in GKI, and `CONFIG_CGROUPS=y`.
- Fragment: `CONFIG_BLK_CGROUP=y`, `CONFIG_MQ_IOSCHED_SSG=y`,
  `CONFIG_MQ_IOSCHED_SSG_CGROUP=y`. Other schedulers (MQ-deadline, BFQ, Kyber) are kept.
- Applied only when `ENABLE_SSG=1`; script detects already-applied patch and fails clearly
  on conflicts.

## Encore FAS + KallRecon (optional, default OFF)

- Repo: `https://github.com/rem01project/encore_fas` (GPL-2.0).
- Default pin: `e8bf97f04fa7521a961f3f5069be65089f7eb619` (upstream HEAD at inspection; no
  tags exist yet). Override with `ENCORE_FAS_REVISION`.
- Integration: clone into `kernel-6.6/encore_fas`, `git submodule update --init --recursive`
  to pull `kernel/kallrecon`, symlink
  `drivers/encore_fas -> ../encore_fas/kernel`, Makefile/Kconfig entries.
- Kconfig: `ENCORE_FAS` tristate depends on `ARM64 && UPROBES`, default n.
  In GKI 6.6.143 `UPROBES` is a hidden `def_bool n` symbol selected by `UPROBE_EVENTS`
  (which depends on `PERF_EVENTS`/`MMU`; `PROFILING=y` -> `PERF_EVENTS=y`). The optional
  fragment sets `CONFIG_UPROBE_EVENTS=y` and `CONFIG_ENCORE_FAS=y`, then validation requires
  both `CONFIG_ENCORE_FAS=y` and `CONFIG_UPROBES=y`.
- Built-in (`=y`) behavior: Encore's Makefile only links KallRecon library objects when
  `CONFIG_ENCORE_FAS=m`; with `=y`, `encore_fas_kallsyms.c` compiles its fallback path
  (`#ifdef FAS_KALLRECON` off). KallRecon is still fully cloned/recorded and its commit goes
  into `build-info.txt`.
- **KallRecon** (`https://github.com/Dere3046/KallRecon.git`, GPL-2.0): ARM64/x86_64 GKI
  5.10–6.18 symbol finder embedded as an Encore submodule; it is not a standalone enabled
  kernel feature and is absent from builds where Encore is disabled.
- Disabled by default (`ENABLE_ENCORE_FAS=0`); enabling it is an experimental workflow input.

## BBRv3 (investigated, NOT enabled)

- GKI 6.6.143 already has `CONFIG_TCP_CONG_BBR=y` (BBRv1) and the GKI default congestion
  control is unchanged.
- Reference gale builds carry a BBRv3 backport patchset, but GaleAether does not apply it by
  default: it replaces core TCP congestion code and was not validated for this target.
- Investigated only; requirement satisfied by documenting compatibility status. To experiment,
  add patches under `patches/performance/` and a fragment opt-in; do not ship as default.

## Other investigated choices

- LRNG / NTSync patches from reference builds are not included (not requested).
- No CPU frequency governor forced to `performance`, no thermal protection disabled, no
  undervolt/overclock/voltage table edits.
