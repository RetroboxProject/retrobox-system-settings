#!/usr/bin/env bash
# The files for sudoers.d are valid.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
failed=0
ok() { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; failed=1; }

if ! command -v visudo >/dev/null 2>&1; then
    printf 'skip - visudo is not installed\n'
elif visudo -cf "${HERE}/share/sudoers.d/retrobox-nopasswd" >/dev/null 2>&1 &&
    visudo -cf "${HERE}/share/sudoers.d/retrobox-pwfeedback" >/dev/null 2>&1; then
    ok "the sudoers files are valid"
else
    bad "the sudoers files are valid"
fi
exit "${failed}"
