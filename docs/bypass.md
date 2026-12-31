# GKI bypass switches

All bypass switches are **off by default** and only exist for advanced users who accept the
risk of breaking GKI/KMI compatibility. Workflow defaults:

```
ENABLE_VERSION_BYPASS=0
ENABLE_ABI_BYPASS=0
ENABLE_PROTECTED_MODULES_BYPASS=0
```

`scripts/kernel_setup.sh bypass` applies or restores each one idempotently in `kernel-6.6`
and records the effective state in `out/state/bypass.env` (also in `build-info.txt`).

## Version bypass (`ENABLE_VERSION_BYPASS=1`)

File: `kernel-6.6/kernel/module/version.c`

```c
bad_version:
    pr_warn("%s: disagrees about version of symbol %s\n", info->name, symname);
    return 0;   /* bypass: return 1; */
}
```

The script rewrites the return in `bad_version:` from `0` to `1` when enabled and restores
`0` when disabled. This makes the kernel accept modules with a different vermagic/version
(the symbol disagreement path returns success). Unsafe: can load incompatible modules and
crash or corrupt memory.

## ABI bypass (`ENABLE_ABI_BYPASS=1`)

Files in `kernel-6.6`:

- removes `android/abi_gki_protected_exports_*` (`abi_gki_protected_exports_aarch64`)
- removes the three `"protected_exports_list": "android/abi_gki_protected_exports_aarch64",`
  lines from `BUILD.bazel`

The script verifies the removal after editing and fails if any reference/file remains.
When disabled it restores `BUILD.bazel` and the tracked export files via `git checkout` if a
previous bypass modified them. Unsafe: violates GKI KMI protection guarantees.

## Protected modules bypass (`ENABLE_PROTECTED_MODULES_BYPASS=1`)

File: `kernel-6.6/modules.bzl`

Inside `get_gki_protected_modules_list(arch = None)`:

```python
protected_modules = [mod for mod in all_gki_modules if mod not in unprotected_modules]
```

is rewritten to:

```python
protected_modules = []
```

so the function returns an empty protected-modules list. When disabled, the file is restored
from git if the bypass marker is present. Unsafe: weakens module protection enforcement.

## Safety properties

- Defaults in `config/build.env`, `build.yml` inputs and `release.yml` never enable bypasses.
- Scripts print/save effective flags; `package_artifacts.sh` writes the actual values into
  `build-info.txt` and release notes show them explicitly.
- No bypass is required for the default build (KernelSU Next and SSG build against the
  matching 6.6.143 kernel tree).
