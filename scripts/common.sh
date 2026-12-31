#!/usr/bin/env bash
# Shared helpers for GaleAether scripts. Source after config/build.env.

die() {
    echo "ERROR: $*" >&2
    exit 1
}

warn() {
    echo "WARNING: $*" >&2
}

log() {
    echo "==> $*"
}

# Normalize CI booleans / CLI switches to 1 or 0.
normalize_bool() {
    case "${1:-}" in
        1|true|TRUE|True|yes|on) echo 1 ;;
        0|false|FALSE|False|no|off|"") echo 0 ;;
        *) die "Invalid boolean value: '$1' (use 1/0/true/false)" ;;
    esac
}

is_on() {
    [ "$(normalize_bool "${1:-}")" = "1" ]
}

ensure_state() {
    mkdir -p "$GALE_STATE_DIR/fragments" "$GALE_LOG_DIR"
}

# getv FILE KEY -> first value for KEY= in FILE, empty if absent.
getv() {
    local file="$1" key="$2"
    [ -f "$file" ] || return 0
    sed -n "s/^${key}=//p" "$file" | head -n 1
}

write_kv() {
    # write_kv FILE KEY VALUE
    local file="$1" key="$2" value="${3:-}"
    if [ -f "$file" ] && grep -q "^${key}=" "$file"; then
        python3 - "$file" "$key" "$value" <<'PY'
import sys
path, key, value = sys.argv[1], sys.argv[2], sys.argv[3]
lines = open(path, encoding='utf-8').read().splitlines()
out = []
replaced = False
for line in lines:
    if line.startswith(key + '='):
        out.append(key + '=' + value)
        replaced = True
    else:
        out.append(line)
if not replaced:
    out.append(key + '=' + value)
open(path, 'w', encoding='utf-8').write('\n'.join(out) + '\n')
PY
    else
        printf '%s=%s\n' "$key" "$value" >> "$file"
    fi
}

require_dir() {
    [ -d "$1" ] || die "Required directory missing: $1"
}

require_file() {
    [ -f "$1" ] || die "Required file missing: $1"
}
