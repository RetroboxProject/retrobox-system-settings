#!/usr/bin/env bash
# Test of retrobox-update with a stand-in apt-get and flatpak, of Retrobox's apt
# repositories, and of retrobox-console-settings update and prereleases with a
# stand-in pkexec.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
UPDATE="${ROOT}/bin/retrobox-update"
SETTINGS="${ROOT}/bin/retrobox-console-settings"

command -v apt-get >/dev/null 2>&1 || { echo "skipped: no apt-get"; exit 0; }

# retrobox-update runs itself through pkexec when it is not root, and that drops
# the environment that points it at the stand-ins: it would update the real
# system. So the whole test runs as root, with the caller's PATH and no
# trace of the sudo it came through.
if [[ "${EUID}" -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    exec sudo -n env -u SUDO_USER -u SUDO_UID -u SUDO_GID -u SUDO_COMMAND \
      "PATH=${PATH}" "${BASH_SOURCE[0]}" "$@"
  fi
  echo "skipped: needs root, or sudo without a password"
  exit 0
fi

fail() {
  echo "UPDATE TEST FAILED: $*" >&2
  exit 1
}
pass() { echo "ok - $*"; }

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# --- 1. what the system has pending ------------------------------------------------------
mkdir -p "${WORK}/apt"
cat >"${WORK}/apt/apt-get" <<SH
#!/bin/sh
echo "apt-get \$*" >>"${WORK}/apt.log"
case "\$*" in
*indextargets*) printf '%s\n' "Debian trixie-security" "RetroX stable" "Debian trixie" "Debian trixie-updates" ;;
*dist-upgrade*) printf '%s\n' "Reading package lists..." "Inst a [1] (2 Debian:13 [arm64])" "Inst b (1 Debian:13 [all])" "Inst retrobox-core [0.10] (0.11 Retrobox:trixie [all])" "Conf a (2)" ;;
esac
SH
chmod +x "${WORK}/apt/apt-get"
pending() { PATH="${WORK}/apt:${PATH}" RETROBOX_UPDATE_STATE_DIR="${WORK}/pending" "${UPDATE}" --pending "$@"; }
[[ "$(pending)" == $'retrobox-core 0.10 > 0.11\nDebian trixie 2' && "$(pending)" == *"Debian trixie 2" ]] || fail "pending: $(pending)"
[[ "$(grep -c 'apt-get -qq update' "${WORK}/apt.log")" == 1 ]] || fail "the lists are read more than once a day: $(cat "${WORK}/apt.log")"
pending --refresh >/dev/null
[[ "$(grep -c 'apt-get -qq update' "${WORK}/apt.log")" == 2 ]] || fail "--refresh does not read the lists: $(cat "${WORK}/apt.log")"
pass "--pending says Retrobox's packages with a newer version, the system's channel and how many of the others have one"
# (and Flatpak's, of the system and of who asks)
chmod 755 "${WORK}"
cat >"${WORK}/apt/flatpak" <<'SH'
#!/bin/sh
echo "$(id -nu) ${HOME} $*" >&2
case "$*" in *--system*) echo flathub; echo flathub ;; *) echo flathub; echo beta ;; esac
SH
chmod +x "${WORK}/apt/flatpak"
[[ "$(HOME=/root PKEXEC_UID=65534 pending 2>"${WORK}/flatpak.log")" == $'retrobox-core 0.10 > 0.11\nDebian trixie 2\nFlatpak beta 1\nFlatpak flathub 3' ]] || fail "pending with Flatpak: $(PKEXEC_UID=65534 pending 2>&1)"
[[ "$(cat "${WORK}/flatpak.log")" == "root /root remote-ls --system --updates --columns=origin"$'\n'"nobody $(getent passwd 65534 | cut -d: -f6) remote-ls --user --updates --columns=origin" ]] ||
  fail "flatpak: $(cat "${WORK}/flatpak.log")"
[[ "$(pending 2>/dev/null)" == $'retrobox-core 0.10 > 0.11\nDebian trixie 2\nFlatpak flathub 2' ]] || fail "root has no apps of its own: $(pending 2>&1)"
pass "...and those of Flatpak, with the ones of the user who asks"
rm "${WORK}/apt/flatpak"

# --- 2. Retrobox's apt repositories -------------------------------------------------------
export RETROBOX_APT_SOURCES="${WORK}/sources.list.d" RETROBOX_UPDATE_STATE_DIR="${WORK}/state"
HELPER="${ROOT}/libexec/retrobox-settings-helper"
RELEASES="${RETROBOX_APT_SOURCES}/retrobox.sources"
PRERELEASES="${RETROBOX_APT_SOURCES}/retrobox-prereleases.sources"
out="$("${HELPER}" apt-repository releases on)" && fail "a repository added where there is no apt"
[[ "${out}" == "Error: this system has no apt" ]] || fail "no apt: ${out}"
mkdir -p "${RETROBOX_APT_SOURCES}" "${RETROBOX_UPDATE_STATE_DIR}"
"${HELPER}" apt-repository releases on || fail "releases on"
"${HELPER}" apt-repository releases on || fail "releases on, again"
suite="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-${VERSION_CODENAME}}")"
uris="$(apt-get update --print-uris -o Dir::Etc::sourcelist=/dev/null -o Dir::Etc::sourceparts="${RETROBOX_APT_SOURCES}")" ||
  fail "apt cannot read $(cat "${RELEASES}")"
grep -qx "Architectures: $(dpkg --print-architecture)" "${RELEASES}" || fail "architectures: $(cat "${RELEASES}")"
[[ "${uris}" == "'https://retroboxproject.github.io/apt/releases/dists/${suite}/InRelease' "* ]] || fail "apt reads: ${uris}"
touch "${RETROBOX_UPDATE_STATE_DIR}/lists"
"${HELPER}" apt-repository prereleases on || fail "prereleases on"
[[ -f "${PRERELEASES}" && ! -e "${RETROBOX_UPDATE_STATE_DIR}/lists" ]] || fail "prereleases on: no .sources, or apt's lists are not read again"
"${HELPER}" apt-repository prereleases off || fail "prereleases off"
[[ ! -e "${PRERELEASES}" && -f "${RELEASES}" ]] || fail "prereleases off: $(ls "${RETROBOX_APT_SOURCES}")"
"${HELPER}" apt-repository others on >/dev/null && fail "an unknown repository was added"
pass "the .sources of the releases and of the pre-releases, each on its own"

# --- 3. the update ------------------------------------------------------------------------
: >"${WORK}/apt.log"
printf '#!/bin/sh\n' >"${WORK}/apt/flatpak"
chmod +x "${WORK}/apt/flatpak"
PATH="${WORK}/apt:${PATH}" RETROBOX_UPDATE_INHIBITED=1 "${UPDATE}" >/dev/null 2>&1 || fail "update"
[[ "$(sed 's/ -y -o [^ ]* -o [^ ]*//' "${WORK}/apt.log")" == $'apt-get update\napt-get dist-upgrade\napt-get autoremove --purge\napt-get clean' ]] \
  || fail "the update runs: $(cat "${WORK}/apt.log")"
[[ ! -e "${PRERELEASES}" ]] || fail "the pre-releases came in without asking"
PATH="${WORK}/apt:${PATH}" RETROBOX_UPDATE_INHIBITED=1 "${UPDATE}" --allow-prereleases >/dev/null 2>&1 || fail "update --allow-prereleases"
[[ -f "${PRERELEASES}" ]] || fail "--allow-prereleases does not add their repository"
pass "retrobox-update brings everything through apt, and --allow-prereleases adds their repository"

# --- 4. retrobox-console-settings update and prereleases -------------------------------------------------------
STUBS="${WORK}/stubs"
mkdir -p "${STUBS}"
cat >"${STUBS}/pkexec" <<SH
#!/bin/sh
echo "pkexec \$*" >>"${WORK}/pkexec.log"
[ -z "\${DENY:-}" ] || exit 127
shift
echo "updating..."
exec "\$@"
SH
cat >"${WORK}/fake-update" <<'SH'
#!/bin/sh
echo "fake update $*"
SH
chmod +x "${STUBS}/pkexec" "${WORK}/fake-update"
settings() { PATH="${STUBS}:${PATH}" RETROBOX_UPDATERS="${UPDATERS}" RETROBOX_MACHINE_UPDATER="${MACHINE_UPDATER:-}" "${SETTINGS}" "$@"; }
UPDATERS="${WORK}/none ${WORK}/fake-update"
settings update available || fail "update not available"
out="$(settings update run --allow-prereleases)" || fail "update run: ${out}"
[[ "${out}" == $'updating...\nfake update --allow-prereleases' ]] || fail "output: ${out}"
grep -qx "pkexec --disable-internal-agent ${WORK}/fake-update --allow-prereleases" "${WORK}/pkexec.log" || fail "pkexec: $(cat "${WORK}/pkexec.log")"
[[ "$(settings update pending)" == $'updating...\nfake update --pending' ]] || fail "update pending: $(settings update pending)"
printf '#!/bin/sh\necho "machine update $*"\n' >"${WORK}/machine-update"
chmod +x "${WORK}/machine-update"
[[ "$(MACHINE_UPDATER="${WORK}/machine-update" settings update run)" == $'updating...\nmachine update ' ]] || fail "the machine's own updater does not go first"
pass "the machine's own updater goes first, and what is pending is retrobox-update's word"
out="$(DENY=1 settings update run)" && fail "a refusal must fail"
[[ "${out}" == "Error: cannot update: not authorized"* ]] || fail "refusal: ${out}"
UPDATERS="${WORK}/none"
settings update available && fail "available without retrobox-update"
out="$(settings update run)" && fail "no updater must fail"
[[ "${out}" == "Error: cannot update: retrobox-update is not installed"* ]] || fail "missing: ${out}"
pass "retrobox-console-settings update runs retrobox-update through pkexec, and says why it can't"


prereleases() { PATH="${STUBS}:${PATH}" RETROBOX_SETTINGS_HELPERS="${HELPER}" "${SETTINGS}" prereleases "$@"; }
[[ "$(prereleases get)" == on ]] || fail "prereleases get: $(prereleases get)"
prereleases off || fail "prereleases off"
[[ "$(prereleases get)" == off && ! -e "${PRERELEASES}" ]] || fail "prereleases off changes nothing"
prereleases on || fail "prereleases on"
[[ "$(prereleases get)" == on ]] || fail "prereleases on changes nothing"
grep -qx "pkexec --disable-internal-agent ${HELPER} apt-repository prereleases on" "${WORK}/pkexec.log" || fail "pkexec: $(cat "${WORK}/pkexec.log")"
pass "retrobox-console-settings prereleases puts and takes away their .sources, through pkexec"

echo "All update tests passed."
