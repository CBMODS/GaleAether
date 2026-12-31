# ZRAM and memory tuning (4 GB gale)

## Device baseline

Live host device (`gale`, Android 17, kernel
`6.6.143-android15-8-g5e5160e62998-4k`) reported:

- `MemTotal: 3735004 kB` (~3.56 GiB usable)
- `SwapTotal: 3670012 kB` (~3.5 GiB ZRAM)
- Stock ROM creates ZRAM from userspace (`/system/etc/init/mmd.rc`, `mmd_setup`),
  not from the kernel command line; `/vendor/etc/fstab.mt6768` has no swap entry.

ZRAM disksize has **no kernel Kconfig symbol**. It is set at runtime via
`/sys/block/zram0/disksize`. Therefore the kernel build selects ZRAM support and the default
compressor; the profile's disksize is a recommended runtime policy, applied by the ROM's
existing ZRAM service or optionally by `scripts/zram_profile.sh`.

## Profiles

| Profile | Recommended disksize | Default compressor | Kernel fragment |
|---|---|---|---|
| `balanced` (default) | 3 GiB (3072 MiB) | `lz4` | `CONFIG_ZRAM_DEF_COMP_LZ4=y`, `CONFIG_ZRAM_DEF_COMP="lz4"` |
| `performance` | 4 GiB (4096 MiB) | `lz4` | same |
| `battery` | 2 GiB (2048 MiB) | `zstd` | `CONFIG_ZRAM_DEF_COMP_ZSTD=y`, `CONFIG_ZRAM_DEF_COMP="zstd"` |

Why balanced = 3 GB LZ4 for 4 GB RAM:

- ~3 GB matches the stock ~3.5 GiB swap target without over-allocating metadata; 2 GB is
  lighter on RAM/CPU for battery-focused use, 4 GB maximizes reclaim headroom for heavy apps.
- LZ4 is the fastest common ZRAM compressor on MT6768-class CPUs, reducing swap-in latency.
  ZSTD gives a better compression ratio at higher CPU cost, used in the battery profile.
- LZ4HC is available in kernel crypto/Kconfig (`CONFIG_ZRAM_DEF_COMP_LZ4HC`) but is not the
  default: slower compression for marginal ratio gain.

## Kernel settings (enforced by `config/gale_defconfig` + zram fragment)

- `CONFIG_SWAP=y`
- `CONFIG_ZRAM=m`, `CONFIG_ZSMALLOC=m` — kept as modules exactly like stock GKI/MGK so
  `zram.ko`/`zsmalloc.ko` stay in `system_dlkm` and the ROM `modules.load` layout is unchanged.
- `# CONFIG_ZRAM_WRITEBACK is not set` — no backing swapfile; avoids writes to flash and
  writeback-related memory pressure. (GKI base enabled writeback; our fragment disables it.)
- `# CONFIG_ZSWAP is not set` — avoids double compressed caching layer with ZRAM.
- `CONFIG_CRYPTO_LZ4=y`, `CONFIG_CRYPTO_ZSTD=y`
- `CONFIG_PSI=y`, `CONFIG_MEMCG=y`, `CONFIG_BLK_CGROUP=y`, `CONFIG_CPUSETS=y` (already GKI y;
  pressure stall information and memory cgroup accounting stay enabled for userspace/Android)
- `CONFIG_LRU_GEN=y`, `CONFIG_LRU_GEN_ENABLED=y` — MGLRU active
- `CONFIG_COMPACTION=y` — memory compaction remains at the GKI default (enabled), validated
- ZRAM multi-compression (`CONFIG_ZRAM_MULTI_COMP=y`) remains GKI default; ZSMALLOC stays
  the ZRAM allocator (`CONFIG_ZSMALLOC=m`), same as stock GKI/MGK.

Validation (`scripts/validate_memory.sh`) fails the build unless all required symbols match
the selected profile, writeback/zswap are off, and no kernel low-memory killer is enabled.

## What is intentionally NOT changed

- **No duplicate LMK**: no kernel `LOW_MEMORY_KILLER`/`ANDROID_LOW_MEMORY_KILLER`; Android
  `lmkd` in userspace remains the only low-memory killer.
- **No OOM score policy edits**: `oom_score_adj`/LMK thresholds are userspace policy and are
  untouched. No arbitrary daemon/process priority hacks.
- **No KSM enabling**: KSM stays off (not enabled in config).
- **No swapfile/zram writeback**, no overcommit/vfs_cache_pressure/sysctl blobs in kernel.

## Optional runtime helper

`scripts/zram_profile.sh {balanced|performance|battery}` (root only, not run by CI) can
reconfigure zram0 on a live device:

```sh
su -c 'sh scripts/zram_profile.sh balanced'
```

It runs `swapoff`, resets zram0, sets `comp_algorithm` + `disksize`, `mkswap`, `swapon`.
The ROM's power/init service may reset ZRAM on boot, so this helper is for testing only; the
kernel default compressor is what the ROM uses when it configures ZRAM itself.
