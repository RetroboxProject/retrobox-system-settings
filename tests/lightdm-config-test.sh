#!/usr/bin/env bash
# libexec/retrobox-lightdm-config in throwaway folders: what it writes (the greeter as the
# login and the lock screen, no autologin), that it is idempotent, that the administrator's own
# file is never touched, and that remove waits for the last Retrobox session. No root, no LightDM.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
TOOL="${ROOT}/libexec/retrobox-lightdm-config"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

fail() { echo "LIGHTDM CONFIG TEST FAILED: $*" >&2; exit 1; }
pass() { echo "ok - $*"; }

export RETROBOX_LIGHTDM_DIR="${WORK}/lightdm.conf.d"
export RETROBOX_DEFAULT_DM_FILE="${WORK}/default-display-manager"
export RETROBOX_XGREETERS_DIR="${WORK}/xgreeters"
export RETROBOX_SESSIONS_DIRS="${WORK}/xsessions:${WORK}/wayland-sessions"
CONF="${RETROBOX_LIGHTDM_DIR}/60-retrobox-session.conf"
mkdir -p "${RETROBOX_XGREETERS_DIR}" "${WORK}/xsessions" "${WORK}/wayland-sessions"
touch "${RETROBOX_XGREETERS_DIR}/retrobox-greeter.desktop"
echo /usr/sbin/lightdm >"${RETROBOX_DEFAULT_DM_FILE}"

run() { "${TOOL}" "$@" >"${WORK}/out" 2>&1; }

# --- 1. the greeter is the login, and no autologin ----------------------------------------------
run install || fail "install failed: $(cat "${WORK}/out")"
grep -qx 'greeter-session=retrobox-greeter' "${CONF}" || fail "no greeter-session"
grep -qx 'pam-service=retrobox-greeter' "${CONF}" || fail "no pam-service"
grep -qx 'autologin-user=' "${CONF}" || fail "autologin is not switched off"
grep -q '^autologin-user=.' "${CONF}" && fail "an autologin user is set"
grep -q '^user' "${CONF}" && fail "a user or a session was written"
pass "install writes the greeter, its PAM service and an empty autologin-user (no user, no session)"

# --- 2. idempotent ------------------------------------------------------------------------------
touch -d '2020-01-01' "${CONF}"
run install || fail "second install failed"
[[ "$(stat -c %Y "${CONF}")" == "$(date -d 2020-01-01 +%s)" ]] || fail "second install rewrote the file"
pass "installing again changes nothing"

# --- 3. remove waits for the last session ---------------------------------------------------------
touch "${WORK}/wayland-sessions/retrobox-labwc.desktop" "${WORK}/xsessions/retrobox-openbox.desktop"
run remove || fail "remove failed"
[[ -e "${CONF}" ]] || fail "removed with sessions still installed"
rm "${WORK}/wayland-sessions/retrobox-labwc.desktop"
run remove || fail "remove failed"
[[ -e "${CONF}" ]] || fail "removed with a session still installed"
rm "${WORK}/xsessions/retrobox-openbox.desktop"
run remove || fail "remove failed"
[[ ! -e "${CONF}" ]] || fail "not removed with no session left"
run remove || fail "removing what is not there failed"
pass "remove takes the file only when the last Retrobox session is gone"

# --- 4. the administrator's file is never touched -------------------------------------------------
mkdir -p "${RETROBOX_LIGHTDM_DIR}"
printf '[Seat:*]\nautologin-user=neon\n' >"${CONF}"
run install || fail "install over the administrator's file failed"
grep -qx 'autologin-user=neon' "${CONF}" || fail "the administrator's file was overwritten"
grep -q 'not ours' "${WORK}/out" || fail "it does not say why: $(cat "${WORK}/out")"
run remove || fail "remove failed"
[[ -e "${CONF}" ]] || fail "remove took the administrator's file"
rm -f "${CONF}"
pass "a file that is not ours is left alone, by install and by remove"

# --- 5. no greeter, no change ----------------------------------------------------------------------
rm -f "${RETROBOX_XGREETERS_DIR}/retrobox-greeter.desktop"
run install && fail "it configured LightDM with no greeter installed"
grep -q 'retrobox-greeter is not installed' "${WORK}/out" || fail "it does not say why: $(cat "${WORK}/out")"
[[ ! -e "${CONF}" ]] || fail "it wrote the file with no greeter installed"
touch "${RETROBOX_XGREETERS_DIR}/retrobox-greeter.desktop"
pass "with no retrobox-greeter installed it writes nothing and says so"

# --- 6. it warns when LightDM is not the machine's display manager --------------------------------
echo /usr/sbin/gdm3 >"${RETROBOX_DEFAULT_DM_FILE}"
run install || fail "install failed"
grep -q 'not lightdm' "${WORK}/out" || fail "no warning about the display manager: $(cat "${WORK}/out")"
pass "it says when the machine's display manager is not LightDM"

# --- 7. status and bad commands -------------------------------------------------------------------
"${TOOL}" status | grep -q ': ours$' || fail "status does not say the file is ours"
run frobnicate && fail "accepted an unknown command"
run && fail "accepted no command"
pass "status says whose the file is; bad commands are refused"
echo "all lightdm-config tests passed"
