# CI and release workflow

## `build.yml` — Build GaleAether Kernel

Triggers:

- `workflow_dispatch` with the inputs documented in `README.md`
- `push` to `main` (docs/logs/out changes ignored) using safe defaults

Runner: `ubuntu-latest`, timeout 240 minutes (MGK compile takes ~25–35 min on hosted
runners plus sync). Free disk via `rokibhasansagar/slimhub_actions@main`. Dependencies:
`rsync bc cpio flex bison aptitude aria2 git python-is-python3 tar perl wget curl lz4 ccache
llvm gh zip unzip libssl-dev`. The `repo` launcher is installed under `$HOME/.bin`.
Only public HTTPS sources and `GITHUB_TOKEN` are used; no custom secrets are required.

Steps: checkout → free disk → install deps → repo tool/git identity → `./Kernel.sh` (tee to
`logs/pipeline.log`) → package validation (file presence, AnyKernel3 ZIP verification,
`sha256sum -c`, gzip/tar integrity, build-info fields) → job summary → upload artifacts.

Uploaded artifacts:

| Artifact | Contents | When |
|---|---|---|
| `GaleAether-build-<run_id>` | `out/GaleAether/` (including kernel-only AnyKernel3 ZIP + `.sha256`) | only on success |
| `GaleAether-logs-<run_id>` | `logs/`, `out/state/` | always |

No build outputs are cached between revisions.

## `release.yml` — Release GaleAether Kernel

Manual `workflow_dispatch` after a successful build. Inputs:

- `run_id` — run ID of a successful **Build GaleAether Kernel** workflow run
- `tag` — release tag (`[A-Za-z0-9._-]+`, must not already exist)
- `prerelease` — boolean

Safety gates before publishing:

1. `gh run view` confirms the run conclusion is `success` and workflow is the build workflow.
2. Downloads `GaleAether-build-<run_id>` artifact.
3. Verifies layout, AnyKernel3 ZIP contents/Image.gz match, and `sha256sum -c SHA256SUMS`,
   gzip/tar validity, module presence and build-info identity fields.
4. Builds `GaleAether-<tag>-artifacts.zip` and `.sha256`.
5. Generates release notes (kernel version, source/manifest commits, KernelSU Next revision,
   date, ZRAM profile/compressor/size, feature/bypass flags, DroidSpace, memory tuning,
   AnyKernel3 ZIP SHA256, flashing warnings).
6. Refuses to overwrite an existing release. Uploads bundle, kernel-only AnyKernel3 ZIP
   (+ `.sha256`), and top-level artifacts.

### Flashable ZIP policy

`package_artifacts.sh` builds a **kernel-only AnyKernel3 ZIP** from the verified
`Image.gz` (`GaleAether-<kernel_version>-gale-AnyKernel3.zip`) plus its `.sha256`.
`anykernel.sh` checks device `gale`/`gust`, targets the active `boot` slot with
`is_slot_device=auto`, preserves the existing ramdisk/dtb (`no_magisk_check=1`), and has
`do.modules=0` / `do.systemless=0`. The ZIP does not include modules or partition images
(`vendor_boot`, `vendor_dlkm`, `system_dlkm`, `dtbo`).

The MGK build target still compiles device modules as part of the build, but they are not
packed into the AnyKernel3 ZIP. `dtbo.img` remains raw MGK output and is not AVB-repacked.
Hardware boot/install validation is not claimed by CI; keep a known-good backup.

## Reproducibility notes

- Exact source commits are recorded in `out/state/source-info.env` and `build-info.txt`.
- KernelSU Next is pinned to `v3.4.2`; Encore FAS pinned to a commit in `config/build.env`.
- `kernel_version` input must match the synced kernel tree; manifest branch drift fails the
  version check unless `KERNEL_COMMIT`/`KERNEL_TAG` is set.
- Build timestamps and toolchain version are recorded in `build-info.txt`.
