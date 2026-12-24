#!/usr/bin/env bash
# libexec/retrobox-lightdm-config in throwaway folders: what it writes (the greeter,
# and the autologin of who plays), that it is idempotent, that the administrator's own file is
# never touched, and that remove waits for the last Retrobox session. No root, no LightDM.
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

export RETROBOX_SYSCONFDIR="${WORK}/etc"
# an account that is there: the one running the test
USER_NAME="$(id -un)"
mkdir -p "${RETROBOX_SYSCONFDIR}/greeter.ini.d"
GREETER_INI="${RETROBOX_SYSCONFDIR}/greeter.ini"

run() { "${TOOL}" "$@" >"${WORK}/out" 2>&1; }
# autologin USER SESSION: that is the autologin written (both empty: none is)
autologin() {
  [[ "$(sed -n 's/^autologin-user=//p' "${CONF}")" == "$1" ]] &&
    [[ "$(sed -n 's/^autologin-session=//p' "${CONF}")" == "$2" ]]
}

# --- 1. the greeter, and no autologin while there is nothing to log in to ------------------------
run install || fail "install failed: $(cat "${WORK}/out")"
grep -qx 'greeter-session=retrobox-greeter' "${CONF}" || fail "no greeter-session"
grep -qx 'pam-service=retrobox-greeter' "${CONF}" || fail "no pam-service"
grep -q autologin <(grep -v '^#' "${CONF}") && fail "an autologin with no session installed"
pass "install writes the greeter and its PAM service, and no autologin with no session"

# --- 1b. the autologin: who plays, and the greeter's order of sessions ----------------------------
touch "${WORK}/xsessions/retrobox-openbox.desktop"
echo "user = ${USER_NAME}" >"${GREETER_INI}"
run install || fail "install failed: $(cat "${WORK}/out")"
autologin "${USER_NAME}" retrobox-openbox || fail "not to openbox: $(cat "${CONF}")"
grep -qx 'pam-autologin-service=retrobox-greeter' "${CONF}" || fail "no PAM service for the autologin"
touch "${WORK}/wayland-sessions/retrobox-labwc.desktop"
run install || fail "install failed"
autologin "${USER_NAME}" retrobox-labwc || fail "labwc does not come first: $(cat "${CONF}")"
rm "${WORK}/wayland-sessions/retrobox-labwc.desktop"
run remove || fail "remove failed"
autologin "${USER_NAME}" retrobox-openbox || fail "still to the session that went: $(cat "${CONF}")"
touch "${WORK}/wayland-sessions/retrobox-labwc.desktop"
printf '[greeter]\n# session = no\n  session = "retrobox-openbox"\n' >"${RETROBOX_SYSCONFDIR}/greeter.ini.d/70-machine.ini"
run install || fail "install failed"
autologin "${USER_NAME}" retrobox-openbox || fail "greeter.ini.d is not followed: $(cat "${CONF}")"
echo 'user = nobody-of-that-name' >"${RETROBOX_SYSCONFDIR}/greeter.ini.d/80-user.ini"
run install || fail "install failed"
autologin "" "" || fail "an autologin for an account that is not there: $(cat "${CONF}")"
grep -q 'no autologin: there is no account' "${WORK}/out" || fail "it does not say why: $(cat "${WORK}/out")"
rm -r "${RETROBOX_SYSCONFDIR}/greeter.ini.d" "${GREETER_INI}"
RETROBOX_DEFAULT_UID=59999 run install || fail "install failed with no account"
autologin "" "" || fail "an autologin with no account: $(cat "${CONF}")"
if (($(id -u) >= 1000 && $(id -u) < 60000)); then
  RETROBOX_DEFAULT_UID="$(id -u)" run install || fail "install failed"
  autologin "${USER_NAME}" retrobox-labwc || fail "not for the first account: $(cat "${CONF}")"
fi
rm "${WORK}/wayland-sessions/retrobox-labwc.desktop" "${WORK}/xsessions/retrobox-openbox.desktop"
run install || fail "install failed"
pass "the autologin is greeter.ini's, else the first account's, to labwc, else openbox, if they are there"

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
