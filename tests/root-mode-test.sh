#!/usr/bin/env bash
# Test of the package's setup: install.sh --machine / --user as root, and the
# postinst/prerm of the retrobox-session-labwc package. It runs as root (it
# re-runs itself with sudo) and makes a throwaway user; stand-in commands and a
# fake systemd directory, so nothing outside throwaway paths changes.
#
# As root, install.sh writes /etc and nothing else: the service runs the tree
# where it is (the copy in ${REPO} here, /opt/retrobox in the package) and
# renders labwc's config at every start (libexec/retrobox-session-config), so
# the home of the user must come out of every run exactly as it went in.
#
#   sudo tests/root-mode-test.sh
# shellcheck disable=SC2015,SC2016  # "A && B || fail" is how the checks read
set -euo pipefail

[[ ${EUID} -eq 0 ]] || exec sudo -E "$0" "$@"

SRC="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORK="$(mktemp -d)"
chmod 0755 "${WORK}"
TEST_USER="rbtest$$"
cleanup() {
  userdel -r "${TEST_USER}" >/dev/null 2>&1 || true
  groupdel "${RETROBOX_CONSOLE_GROUP:-none}" >/dev/null 2>&1 || true
  rm -rf "${WORK}"
}
trap cleanup EXIT

fail() { echo "ROOT-MODE TEST FAILED: $*" >&2; exit 1; }
pass() { echo "ok - $*"; }
expect_fail() { if "$@" >"${WORK}/out" 2>&1; then fail "should have failed: $*"; fi; }

# a world-readable copy of the tree: the user part runs as another user
REPO="${WORK}/repo"
mkdir -p "${REPO}"
cp -a "${SRC}/." "${REPO}/"
rm -rf "${REPO}/.git" "${REPO}/dist"
chmod -R a+rX "${REPO}"

useradd -m -s /bin/bash "${TEST_USER}"
HOME_DIR="$(getent passwd "${TEST_USER}" | cut -d: -f6)"
TEST_UID="$(id -u "${TEST_USER}")"

# --- stand-in commands and a fake systemd -------------------------------------------
STUBS="${WORK}/stubs"
mkdir -p "${WORK}/etc-retrobox/retrobox.ini.d" "${STUBS}" "${WORK}/core/bin" "${WORK}/units" "${WORK}/state" "${WORK}/systemd"
for cmd in labwc pipewire-pulse foot dbus-run-session wlr-randr wpctl Xwayland chvt pkcheck iptables; do
  printf '#!/bin/sh\nexit 0\n' >"${STUBS}/${cmd}"
done
printf '#!/bin/sh\nexit 0\n' >"${WORK}/core/bin/retrobox"
printf '#!/bin/sh\nexit 0\n' >"${WORK}/core/bin/retrobox-screenshot"
cat >"${STUBS}/systemctl" <<'SH'
#!/bin/sh
case "$1" in
  is-enabled) [ -e "${STUB_STATE}/enabled-$3" ] ;;
  enable) touch "${STUB_STATE}/enabled-$2" ;;
  disable) rm -f "${STUB_STATE}/enabled-$2" ;;
  daemon-reload) exit 0 ;;
  *) exit 1 ;;
esac
SH
chmod -R a+rx "${STUBS}" "${WORK}/core"
touch "${WORK}/units/pipewire-pulse.service"
printf 'XKBMODEL="pc105"\nXKBLAYOUT="es"\nXKBVARIANT=""\nXKBOPTIONS=""\n' >"${WORK}/keyboard"
printf 'ID=debian\n' >"${WORK}/os-release"
chmod a+r "${WORK}/keyboard" "${WORK}/os-release"

export PATH="${STUBS}:${PATH}"
export STUB_STATE="${WORK}/state"
export RETROBOX_SYSTEMD_DIR="${WORK}/systemd"
export RETROBOX_POLKIT_DIR="${WORK}/polkit"
export RETROBOX_POLKIT_ACTIONS_DIR="${WORK}/polkit-actions"
export RETROBOX_SETTINGS_HELPER="${WORK}/usr-local/libexec/retrobox-settings-helper"
export RETROBOX_APT_SOURCES="${WORK}/sources.list.d"
mkdir -p "${RETROBOX_APT_SOURCES}"
export RETROBOX_USER_UNIT_DIRS="${WORK}/units"
export RETROBOX_KEYBOARD_FILE="${WORK}/keyboard"
export RETROBOX_OS_RELEASE="${WORK}/os-release"
export RETROBOX_ROOT="${WORK}/core"
export RETROBOX_SYSCONFDIR="${WORK}/etc-retrobox"
export RETROBOX_DEFAULT_UID=59999 # nobody is a normal account here
# the group that needs no password, made here (the common package's postinst makes the real one)
export RETROBOX_CONSOLE_GROUP="rbgroup$$"
groupadd --system "${RETROBOX_CONSOLE_GROUP}"
# LightDM's side of the display manager's mode (libexec/retrobox-lightdm-config), in throwaway folders
export RETROBOX_LIGHTDM_DIR="${WORK}/lightdm.conf.d"
export RETROBOX_XGREETERS_DIR="${WORK}/xgreeters"
export RETROBOX_DEFAULT_DM_FILE="${WORK}/default-display-manager"
mkdir -p "${RETROBOX_XGREETERS_DIR}"
touch "${RETROBOX_XGREETERS_DIR}/retrobox-greeter.desktop"
# and the labwc session, for LightDM's autologin
export RETROBOX_SESSIONS_DIRS="${WORK}/sessions"
mkdir -p "${RETROBOX_SESSIONS_DIRS}"
touch "${RETROBOX_SESSIONS_DIRS}/retrobox-labwc.desktop"
echo /usr/sbin/lightdm >"${RETROBOX_DEFAULT_DM_FILE}"
LIGHTDM_CONF="${RETROBOX_LIGHTDM_DIR}/60-retrobox-session.conf"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME RETROBOX_CONFIGDIR

# what the user's login shell sees (the service runs a login shell as well)
cat >"${HOME_DIR}/.profile" <<PROFILE
export PATH="${STUBS}:\${PATH}"
export STUB_STATE="${STUB_STATE}"
export RETROBOX_SYSTEMD_DIR="${RETROBOX_SYSTEMD_DIR}"
export RETROBOX_USER_UNIT_DIRS="${RETROBOX_USER_UNIT_DIRS}"
export RETROBOX_KEYBOARD_FILE="${RETROBOX_KEYBOARD_FILE}"
export RETROBOX_OS_RELEASE="${RETROBOX_OS_RELEASE}"
export RETROBOX_ROOT="${RETROBOX_ROOT}"
PROFILE
chown "${TEST_USER}:" "${HOME_DIR}/.profile"

INSTALL="${REPO}/install.sh"
UNIT="${RETROBOX_SYSTEMD_DIR}/retrobox-session-labwc.service"
RULE="${RETROBOX_POLKIT_DIR}/50-retrobox-console.rules"
ENABLED="${STUB_STATE}/enabled-retrobox-session-labwc.service"
# what an install in the home (the user's own install.sh) would create: as root, none of it
DATA="${HOME_DIR}/.local/share/retrobox-session-labwc"
CONFIG="${HOME_DIR}/.config/retrobox/session-labwc"
TTY_INI="${HOME_DIR}/.config/retrobox/retrobox.ini.d/50-labwc.ini"
MACHINE_INI="${RETROBOX_SYSCONFDIR}/retrobox.ini.d/60-session.ini"

# shellcheck disable=SC2119,SC2120  # no call passes arguments any more
machine() { "${INSTALL}" --machine "$@"; }
system_is_empty() { [[ -z "$(find "${RETROBOX_SYSTEMD_DIR}" "${STUB_STATE}" -mindepth 1 -print)" && ! -e "${RULE}" ]]; }
# the machine's own word: [advanced] with the lines given
write_ini() { { echo "[advanced]"; printf '%s\n' "$@"; } >"${MACHINE_INI}"; }

# the files and links of the home, by content and target
home_files() {
  (cd "${HOME_DIR}" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum)
  (cd "${HOME_DIR}" && find . -type l -printf '%p -> %l\n' | sort)
}
home_files >"${WORK}/home0"
# the home is as it was at the start, and nothing of an install in a home is there
home_untouched() {
  local what="$1"
  home_files | diff -u "${WORK}/home0" - >&2 || fail "${what}: the home of the user changed"
  [[ ! -e "${DATA}" && ! -e "${CONFIG}" && ! -e "${TTY_INI}" && ! -e "${HOME_DIR}/.local/share/retrobox-labwc" ]] ||
    fail "${what}: root wrote the user's part of an install in the home"
  [[ -z "$(find "${HOME_DIR}" ! -user "${TEST_USER}" -print)" ]] || fail "${what}: root left files in the home of the user"
}

# the state of the machine: the system part by content and age, the home by content
snapshot() {
  {
    sha256sum "${RULE}" "${RETROBOX_SETTINGS_HELPER}" "${LIGHTDM_CONF}"
    stat -c '%Y %n' "${RULE}" "${RETROBOX_SETTINGS_HELPER}" "${LIGHTDM_CONF}"
    home_files
  }
}

# --- 1. nobody to set up for: it says so and does nothing -------------------------------
rm -f "${MACHINE_INI}"
machine >"${WORK}/out" 2>&1 || fail "--machine with nobody to set up for failed: $(cat "${WORK}/out")"
grep -q 'no user to set the labwc session up for' "${WORK}/out" || fail "no hint: $(cat "${WORK}/out")"
system_is_empty && [[ ! -e "${LIGHTDM_CONF}" ]] && home_untouched "nobody to set up for" || fail "it wrote something with nobody to set up for"
"${INSTALL}" --uninstall >"${WORK}/out" 2>&1 || fail "uninstall with nothing installed failed"
pass "with nobody to set up for the package changes nothing (and says so)"

# --- 2. a user that is wrong fails and changes nothing -----------------------------------
bad_ini() {
  local why="$1" pattern="$2"
  shift 2
  write_ini "$@"
  expect_fail machine
  grep -q "${pattern}" "${WORK}/out" || fail "${why}: wrong message: $(cat "${WORK}/out")"
  system_is_empty && [[ ! -e "${LIGHTDM_CONF}" ]] || fail "${why}: wrote to the system"
  home_untouched "${why}"
}
bad_ini "no such user" "no such user" "labwc_user = nobody-here-$$"
bad_ini "root" "not root" "labwc_user = root"
bad_ini "command in a value" "must be a user name" "labwc_user = \$(touch ${WORK}/pwned)"
[[ ! -e "${WORK}/pwned" ]] || fail "the ini was executed"
pass "a wrong user fails loudly, before anything is written, and is never executed"

# --- 3. defaults: the user with uid 1000; LightDM starts the session, no service -------------
rm -f "${MACHINE_INI}"
RETROBOX_DEFAULT_UID="${TEST_UID}" XDG_DATA_HOME=/nonexistent-data XDG_CONFIG_HOME=/nonexistent-config \
  machine >"${WORK}/out" 2>&1 || fail "--machine with the defaults failed: $(cat "${WORK}/out")"
[[ ! -e /nonexistent-data && ! -e /nonexistent-config ]] || fail "the XDG variables of root were used"
[[ ! -e "${UNIT}" && ! -e "${ENABLED}" ]] || fail "the session has a service: LightDM starts it"
grep -q "${TEST_USER}" "${RULE}" || fail "polkit rule does not name the user"
[[ -x "${RETROBOX_SETTINGS_HELPER}" ]] || fail "settings helper not installed"
grep -qx 'greeter-session=retrobox-greeter' "${LIGHTDM_CONF}" || fail "LightDM does not use the greeter"
grep -qx "autologin-user=${TEST_USER}" "${LIGHTDM_CONF}" || fail "no autologin for the user"
grep -qx 'autologin-session=retrobox-labwc' "${LIGHTDM_CONF}" || fail "no autologin to the labwc session"
home_untouched "defaults"
pass "no configuration: the user with uid 1000; no service, the polkit rule, and LightDM with the greeter and his autologin (the home is as it was)"

# the machine names the user now: from here on it is not the uid that picks him
write_ini "labwc_user = ${TEST_USER}"

# --- 4. idempotent: the same input gives the same machine, and nothing is rewritten ------
snapshot >"${WORK}/before"
sleep 1.1
machine >"${WORK}/out" 2>&1 || fail "second run failed: $(cat "${WORK}/out")"
grep -q 'polkit rule already in place' "${WORK}/out" || fail "polkit rule rewritten"
snapshot >"${WORK}/after"
diff -u "${WORK}/before" "${WORK}/after" >&2 || fail "a second run changed the machine"
home_untouched "second run"
pass "running again changes nothing (the system files are not even rewritten)"

# --- 5. drift is repaired ------------------------------------------------------------------
want="$(sha256sum <"${RULE}")"
printf '// somebody edited this\n' >>"${RULE}"
machine >"${WORK}/out" 2>&1 || fail "run after drift failed: $(cat "${WORK}/out")"
[[ "$(sha256sum <"${RULE}")" == "${want}" ]] || fail "the rule was not restored"
pass "an edited polkit rule is put back"

# --- 6. an earlier version's service goes (one that is not ours stays) ----------------------
printf '# Generated by retrobox-session-labwc\n[Service]\nExecStart=/bin/true\n' >"${UNIT}"
touch "${ENABLED}"
machine >"${WORK}/out" 2>&1 || fail "run over an old service failed: $(cat "${WORK}/out")"
[[ ! -e "${UNIT}" && ! -e "${ENABLED}" ]] || fail "the old service is still there"
printf '[Service]\nExecStart=/bin/true\n' >"${UNIT}"
machine >/dev/null 2>&1 || fail "run over a unit that is not ours failed"
[[ -f "${UNIT}" ]] || fail "a unit that is not ours was removed"
rm -f "${UNIT}"
pass "a service of an earlier version is taken away; a unit that is not ours stays"

# --- 7. on quit: the machine's word, read when the session starts -------------------------
write_ini "labwc_user = ${TEST_USER}" "labwc_on_quit = shell"
machine >"${WORK}/out" 2>&1 || fail "labwc_on_quit = shell failed: $(cat "${WORK}/out")"
write_ini "labwc_user = ${TEST_USER}" "labwc_on_quit = reboot"
RETROBOX_LABWC_CONFIG_DIR="${WORK}/labwc-config" "${REPO}/libexec/retrobox-session-config" >"${WORK}/out" 2>&1 && fail "a wrong labwc_on_quit was accepted"
write_ini "labwc_user = ${TEST_USER}"
RETROBOX_LABWC_CONFIG_DIR="${WORK}/labwc-config" "${REPO}/libexec/retrobox-session-config" >"${WORK}/out" 2>&1 || fail "session config failed: $(cat "${WORK}/out")"
[[ "$(cat "${WORK}/labwc-config/on_quit")" == poweroff ]] || fail "on quit is not poweroff by default"
pass "labwc_on_quit follows the machine's ini (poweroff by default); a wrong one is refused"

# --- 8. uninstall as root takes the rule away and leaves the home ----------------------------
"${INSTALL}" --uninstall >/dev/null 2>&1
[[ ! -e "${RULE}" ]] || fail "uninstall left the rule"
home_untouched "uninstall"
printf '[Service]\nExecStart=/bin/true\n' >"${UNIT}"
"${INSTALL}" --uninstall >/dev/null 2>&1
[[ -f "${UNIT}" ]] || fail "uninstall deleted a unit it did not write"
rm -f "${UNIT}"
machine >/dev/null 2>&1 || fail "run after uninstall failed"
[[ -f "${RULE}" ]] || fail "run after uninstall did not rebuild the rule"
pass "uninstall as root takes away the rule only (never a unit that is not ours, never the home); --machine rebuilds it"

# --- 9. who may run what ----------------------------------------------------------------------
expect_fail "${INSTALL}" --tty 8
grep -q 'run it as the user who plays, not as root' "${WORK}/out" || fail "root without --machine or --user not refused"
expect_fail "${INSTALL}" --user "${TEST_USER}" --tty 8 --no-system
grep -q 'no sense as root' "${WORK}/out" || fail "--no-system as root not refused"
expect_fail "${INSTALL}" --machine --user "${TEST_USER}"
grep -q 'do not give --user' "${WORK}/out" || fail "--machine with --user not refused"
expect_fail runuser -u "${TEST_USER}" -- "${INSTALL}" --machine
grep -q -- '--machine is for root' "${WORK}/out" || fail "--machine as a user not refused: $(cat "${WORK}/out")"
expect_fail runuser -u "${TEST_USER}" -- "${INSTALL}" --user "${TEST_USER}" --tty 8
grep -q -- '--user is for root' "${WORK}/out" || fail "--user as a user not refused: $(cat "${WORK}/out")"
pass "--machine and --user are root's, and root does not install without one of them"

# --- 9b. a machine that has the old install (retrobox-labwc): one service at the end, never two ----

expect_fail "${INSTALL}" --machine --tty 8
grep -q 'LightDM starts the session' "${WORK}/out" || fail "--tty as root not refused: $(cat "${WORK}/out")"
pass "--tty is the user's own install's; root's setup takes none"

# --- 10. the maintainer scripts of the .deb run the same thing ------------------------------
"${REPO}/packaging/build-deb.sh" 0.0.0-test "${WORK}/dist" >/dev/null
deb="${WORK}/dist/retrobox-session-labwc_0.0.0-test_all.deb"
dpkg-deb -e "${deb}" "${WORK}/ctl"
for script in postinst prerm postrm; do
  [[ -x "${WORK}/ctl/${script}" ]] && sh -n "${WORK}/ctl/${script}" || fail "${script} missing or not valid sh"
  # the packages put the tree in /opt/retrobox: point them at the copy
  sed -e "s|/opt/retrobox|${REPO}|g" "${WORK}/ctl/${script}" >"${WORK}/${script}"
done
[[ ! -e "${WORK}/ctl/config" && ! -e "${WORK}/ctl/templates" ]] || fail "the .deb still asks a TTY with debconf"
dpkg-deb -x "${deb}" "${WORK}/pkg"
[[ -x "${WORK}/pkg/opt/retrobox/install.sh" ]] || fail "the .deb lacks install.sh"
[[ -f "${WORK}/pkg/usr/share/doc/retrobox-session-labwc/examples/session-labwc.ini" ]] || fail "the .deb lacks the example ini"
deps="$(grep '^Depends:' "${WORK}/ctl/control")"
for dep in lightdm retrobox-greeter; do grep -q "[ ,]${dep}\(,\|\$\)" <<<"${deps}" || fail "the .deb does not depend on ${dep}: ${deps}"; done
"${INSTALL}" --uninstall >/dev/null 2>&1
rm -f "${LIGHTDM_CONF}"
sh "${WORK}/postinst" abort-upgrade
system_is_empty && [[ ! -e "${LIGHTDM_CONF}" ]] || fail "postinst did something on abort-upgrade"
write_ini "labwc_user = ${TEST_USER}"
sh "${WORK}/postinst" configure >"${WORK}/out" 2>&1 || fail "postinst configure failed: $(cat "${WORK}/out")"
[[ -f "${RULE}" && -f "${LIGHTDM_CONF}" && ! -e "${UNIT}" ]] || fail "postinst configure did not set the session up"
sh "${WORK}/prerm" upgrade
[[ -f "${RULE}" ]] || fail "prerm removed the rule on an upgrade"
sh "${WORK}/prerm" remove >/dev/null 2>&1
[[ ! -e "${RULE}" ]] || fail "prerm remove left the rule"
[[ -f "${LIGHTDM_CONF}" ]] || fail "prerm took LightDM's setup (the postrm does, with the last session)"
mkdir -p "${WORK}/another-session"
touch "${WORK}/another-session/retrobox-openbox.desktop"
RETROBOX_SESSIONS_DIRS="${WORK}/another-session" sh "${WORK}/postrm" remove >/dev/null 2>&1
[[ -f "${LIGHTDM_CONF}" ]] || fail "postrm took LightDM's setup with a session still installed"
rm "${WORK}/another-session/retrobox-openbox.desktop"
RETROBOX_SESSIONS_DIRS="${WORK}/another-session" sh "${WORK}/postrm" remove >/dev/null 2>&1
[[ ! -e "${LIGHTDM_CONF}" ]] || fail "postrm left LightDM's setup with no session left"
write_ini "labwc_user = nobody-here-$$"
if sh "${WORK}/postinst" configure >/dev/null 2>&1; then fail "postinst accepted a wrong user"; fi
pass "the .deb sets the session up on configure (rule and LightDM), prerm takes the rule away on remove, postrm takes LightDM's setup with the last session, and a wrong ini fails the configure"

# --- 11. the console's user goes in the group that needs no password, while it has nobody ---
join() { "${REPO}/libexec/retrobox-console-user" >"${WORK}/out" 2>&1; }
members() { getent group "${RETROBOX_CONSOLE_GROUP}" | cut -d: -f4; }
[[ "$(members)" == "${TEST_USER}" ]] || fail "postinst did not put the user in the group"
gpasswd -d "${TEST_USER}" "${RETROBOX_CONSOLE_GROUP}" >/dev/null
RETROBOX_CONSOLE_GROUP="none$$" expect_fail join
rm -f "${MACHINE_INI}"
join && [[ -z "$(members)" ]] || fail "somebody went in with nobody to play: $(cat "${WORK}/out")"
RETROBOX_DEFAULT_UID="${TEST_UID}" join && [[ "$(members)" == "${TEST_USER}" ]] || fail "the user is not in the group: $(cat "${WORK}/out")"
write_ini "labwc_user = daemon"
join && [[ "$(members)" == "${TEST_USER}" ]] || fail "a group that has somebody was changed"
gpasswd -d "${TEST_USER}" "${RETROBOX_CONSOLE_GROUP}" >/dev/null
write_ini "labwc_user = root"
expect_fail join
write_ini "labwc_user = ${TEST_USER}"
join && [[ "$(members)" == "${TEST_USER}" ]] || fail "labwc_user is not in the group"
dpkg-deb -x "${WORK}/dist/retrobox-console-settings_0.0.0-test_all.deb" "${WORK}/pkg-common"
grep -q 'isInGroup("retrobox")' "${WORK}/pkg-common/usr/share/polkit-1/rules.d/50-retrobox-console.rules" || fail "the .deb lacks the polkit rule of the group"
dpkg-deb -f "${WORK}/dist/retrobox-console-settings_0.0.0-test_all.deb" Depends >"${WORK}/out"
for dep in sudo polkitd pkexec ca-certificates; do grep -qw "${dep}" "${WORK}/out" || fail "the .deb does not depend on ${dep}"; done
pass "the console's user goes in the retrobox group while it is empty, never root; the polkit rule of the group is in the .deb"

echo "All root-mode tests passed."
