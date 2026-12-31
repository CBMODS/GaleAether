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
`logs/pipeline.log`) → package validation (file presence, `sha256sum -c`, gzip/tar integrity,
build-info fields) → job summary → upload artifacts.

Uploaded artifacts:

| Artifact | Contents | When |
|---|---|---|
| `GaleAether-build-<run_id>` | `out/GaleAether/` | only on success |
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
3. Verifies layout and `sha256sum -c SHA256SUMS`, gzip/tar validity, module presence and
   build-info identity fields.
4. Builds `GaleAether-<tag>-artifacts.zip` and `.sha256`.
5. Generates release notes (kernel version, source/manifest commits, KernelSU Next revision,
   date, ZRAM profile/compressor/size, feature/bypass flags, DroidSpace, memory tuning,
   SHA256 values, flashing warnings).
6. Refuses to overwrite an existing release. Uploads bundle + top-level artifacts.

### Flashable ZIP policy

`release.yml` does **not** generate a flashable ZIP. It publishes checksum-verified raw
artifacts and an artifact archive only. A flashable package needs a verified installer
(AnyKernel3 or correctly AVB-repacked boot/vendor_boot/vendor_dlkm/system_dlkm images)
that matches the ROM and has been validated on hardware; none is bundled or verified here.
`dtbo.img` is raw MGK output and not AVB-repacked.

## Reproducibility notes

- Exact source commits are recorded in `out/state/source-info.env` and `build-info.txt`.
- KernelSU Next is pinned to `v3.4.2`; Encore FAS pinned to a commit in `config/build.env`.
- `kernel_version` input must match the synced kernel tree; manifest branch drift fails the
  version check unless `KERNEL_COMMIT`/`KERNEL_TAG` is set.
- Build timestamps and toolchain version are recorded in `build-info.txt`.
