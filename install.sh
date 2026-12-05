#!/usr/bin/env bash
# retrobox-system-settings (formerly retrobox-labwc): installer of the labwc gaming session for minimal systems
# (Debian netinstall, Arch, ...). It installs no packages: it CHECKS that
# what the session needs is there and sets up the rest.
#
# The session runs as a systemd service (retrobox-session-labwc.service) that owns
# the gaming TTY and logs your user in on it, so there is no autologin and
# no login hook. You manage it like any service:
#   systemctl stop retrobox-session-labwc     bare system: the TTY gets its login prompt
#   systemctl start retrobox-session-labwc    the gaming session again
#   systemctl restart retrobox-session-labwc  start it over (e.g. after a keyboard change)
#
# It checks:
#   * labwc, pipewire-pulse and a terminal (foot or alacritty) are installed
#     (also dbus-run-session, which the session needs; the rest is advice)
#
# The service and a polkit rule are the only things that need root (it asks
# for your password through sudo): /etc/systemd/system/retrobox-session-labwc.service,
# enabled at boot, and /etc/polkit-1/rules.d/50-retrobox-console.rules, which
# lets your user start and stop that service, power off and reboot from any
# session (so ssh and the systemctl reboot/poweroff sent by EmulationStation
# need no password), and set the system's time zone and keyboard layout
# (retrobox-system-settings). Pass --no-system to leave /etc alone, or --no-polkit to
# skip just the rule.
#
# It sets up, in your home only:
#   * ~/.local/share/retrobox-session-labwc    this tree (so the checkout can go)
#   * ~/.config/retrobox-session-labwc         labwc's config for the session
#   * ~/.config/retrobox/retrobox.ini.d/50-labwc.ini   the gaming TTY, and
#     Retrobox's console mode with retrobox-system-settings, which sets the
#     time zone, keyboard and language from EmulationStation
#
# The keyboard is always the system's (/etc/default/keyboard on Debian,
# localectl elsewhere), read every time the session starts. After changing
# it (Debian: sudo dpkg-reconfigure keyboard-configuration) press
# Win+Shift+R in the session, or restart the service.
#
# Once installed, the TTY cannot be changed: uninstall first, then install.
#
# As root (what the retrobox-session-labwc package does when it is configured):
# --machine sets up the session of the machine, with no password to ask, and
# --user NAME the one of NAME. The machine is read from retrobox.ini under
# /etc/retrobox (and its retrobox.ini.d, never from a home):
#   [advanced]
#   labwc_user = neon   the user who plays (else the user with uid 1000)
#   labwc_tty = 8       the gaming TTY (else 8; --tty wins, as the package's debconf answer does)
#   labwc_on_quit = poweroff   when Retrobox quits normally: poweroff (else) or shell
#   labwc_start = service      who starts the session: service (else), the systemd
#                       service on the TTY; or display-manager, a display manager
#                       (LightDM) through /usr/share/wayland-sessions/retrobox-labwc.desktop,
#                       and then no service is set up (one already there is taken away)
# The service, the polkit rule and the settings helper are written as root,
# and that is all: nothing is generated in the home of NAME. The service runs
# this tree where it is (/opt/retrobox for the package) and renders labwc's
# config into its runtime directory each time it starts, so the same input
# gives the same machine. A re-run changes nothing, and a new --tty (the
# package passes the one of its debconf dialog: dpkg-reconfigure
# retrobox-session-labwc) moves the session to it. --uninstall as root
# removes the system part only (the service and the rule).
#
# Usage: ./install.sh [--tty N] [--on-quit poweroff|shell] [--no-system] [--no-polkit] [--force]
#        ./install.sh --check [--tty N]
#        ./install.sh --uninstall
#        ./install.sh --machine [--tty N] [--no-polkit] [--force]   (as root)
#        ./install.sh --user NAME [--tty N] [--no-polkit] [--force]   (as root)
#   --tty N       gaming TTY (1-12); required the first time
#   --on-quit X   what happens when Retrobox quits normally (exit status 0):
#                 poweroff (the default the first time) or shell (the service
#                 ends and the TTY gets its login prompt); a re-run keeps the
#                 current choice unless given
#   --check       only run the checks, change nothing
#   --no-system   never touch /etc (no sudo): a missing service is an error
#   --no-polkit   do not write the polkit rule
#   --force       install even if a check fails
#   --uninstall   remove everything this script set up, /etc files included
#   --machine     as root: set up the session of the machine (see above)
#   --user NAME   as root: set up the session of NAME (see above)
#   -h, --help
set -euo pipefail

SELF="$(readlink -f -- "${BASH_SOURCE[0]}")"
readonly SELF
SELF_DIR="$(dirname -- "${SELF}")"
readonly SELF_DIR

# machine_setting SECTION KEY: a value of the machine's own retrobox.ini
# (/etc/retrobox and its retrobox.ini.d, never a home: what this installer
# writes in a home must not outrank the word of the machine).
machine_setting() {
  (
    # shellcheck source=libexec/retrobox-common.sh
    source "${SELF_DIR}/libexec/retrobox-common.sh"
    get_machine_setting "$1" "$2"
  )
}

# Root mode (--machine, or --user NAME): every path below is the user's, from
# the passwd entry, never root's nor an XDG variable's.
ROOT_USER=""
MACHINE=0
for ((i = 1; i <= $#; i++)); do
  case "${!i}" in
  --machine) MACHINE=1 ;;
  --user)
    j=$((i + 1))
    ROOT_USER="${!j:-}"
    ;;
  *) ;;
  esac
done
if ((MACHINE == 1)); then
  ((EUID == 0)) || {
    echo "[ERR ] --machine is for root (the package's setup): the user who plays runs it with --tty N" >&2
    exit 1
  }
  [[ -z "${ROOT_USER}" ]] || {
    echo "[ERR ] --machine picks the user (labwc_user in /etc/retrobox/retrobox.ini): do not give --user" >&2
    exit 1
  }
  ROOT_USER="$(machine_setting advanced labwc_user || true)"
  if [[ -z "${ROOT_USER}" ]]; then
    ROOT_USER="$(getent passwd "${RETROBOX_DEFAULT_UID:-1000}" | cut -d: -f1 || true)"
    if [[ -z "${ROOT_USER}" ]]; then
      echo "[INFO] no user to set the labwc session up for (no [advanced] labwc_user in /etc/retrobox/retrobox.ini," \
        "and no user with uid ${RETROBOX_DEFAULT_UID:-1000}): nothing done."
      echo "[INFO] Set labwc_user and run: dpkg-reconfigure retrobox-session-labwc"
      exit 0
    fi
  fi
fi
if [[ -n "${ROOT_USER}" ]]; then
  ((EUID == 0)) || {
    echo "[ERR ] --user is for root (the package's setup): run it as ${ROOT_USER} instead" >&2
    exit 1
  }
  [[ "${ROOT_USER}" =~ ^[a-z_][a-z0-9_-]*[$]?$ ]] || {
    echo "[ERR ] the user must be a user name, got '${ROOT_USER}'" >&2
    exit 1
  }
  PASSWD_ENTRY="$(getent passwd "${ROOT_USER}")" || {
    echo "[ERR ] no such user: ${ROOT_USER}" >&2
    exit 1
  }
  IFS=: read -r _ _ PASSWD_UID _ _ PASSWD_HOME _ <<<"${PASSWD_ENTRY}"
  [[ "${PASSWD_UID}" != 0 ]] || {
    echo "[ERR ] the session is for the user who plays, not root" >&2
    exit 1
  }
  [[ "${PASSWD_HOME}" == /* && -d "${PASSWD_HOME}" ]] || {
    echo "[ERR ] ${ROOT_USER} has no home directory (${PASSWD_HOME})" >&2
    exit 1
  }
  HOME="${PASSWD_HOME}"
  export HOME
  unset XDG_DATA_HOME XDG_CONFIG_HOME XDG_STATE_HOME RETROBOX_LABWC_CONFIG_DIR
fi
# shellcheck source=libexec/retrobox-common.sh
source "${SELF_DIR}/libexec/retrobox-common.sh"

readonly GENERATED_MARK="by retrobox-session-labwc"
# what this installer wrote, now or when it was retrobox-labwc's
readonly OURS_RE="by retrobox-(session-)?labwc"
readonly BLOCK_BEGIN="# >>> retrobox-labwc (managed by its install.sh; removed by --uninstall) >>>"
readonly BLOCK_END="# <<< retrobox-labwc <<<"
readonly DATA_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/retrobox-session-labwc"
# where it all was when the session was retrobox-labwc (migrated by migrate_old_names)
readonly OLD_DATA_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/retrobox-labwc"
readonly OLD_CONFIG_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/retrobox-labwc"
# where labwc's config was before it went into ~/.config/retrobox
readonly PREV_CONFIG_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/retrobox-session-labwc"
readonly OLD_UNIT_NAME="retrobox-labwc.service"
readonly OLD_POLKIT_RULE_NAME="50-retrobox-labwc.rules"
readonly CONFIG_DIR="${RETROBOX_LABWC_CONFIG_DIR}"
RETROBOX_CONFIG_DIR="$(retrobox_user_config_dir)"
readonly RETROBOX_CONFIG_DIR
readonly TTY_DROPIN="${RETROBOX_CONFIG_DIR}/retrobox.ini.d/50-labwc.ini"
readonly MANIFEST="${DATA_DIR}/.install-manifest"
readonly BIN_DIR="${HOME}/.local/bin"
readonly SESSION_LINK="${BIN_DIR}/retrobox-session-labwc"
readonly SETTINGS_LINK="${BIN_DIR}/retrobox-system-settings"
readonly XDP_DNS_LINK="${BIN_DIR}/retrobox-xdp-dns"
readonly POLKIT_DIR="${RETROBOX_POLKIT_DIR:-/etc/polkit-1/rules.d}"
# Debian's keyboard and language (/etc/default/keyboard, /etc/default/locale)
# are set by retrobox-settings-helper with pkexec: a copy of it root's, and the
# polkit action that names that copy
readonly POLKIT_ACTIONS_DIR="${RETROBOX_POLKIT_ACTIONS_DIR:-/usr/share/polkit-1/actions}"
readonly POLICY_NAME="org.retroboxproject.system-settings.policy"
readonly SETTINGS_HELPER="${RETROBOX_SETTINGS_HELPER:-/usr/local/libexec/retrobox-system-settings/retrobox-settings-helper}"
# retrobox-update (the system's update, from the overlay), next to it, with
# its list of Retrobox's repositories (releases.d)
UPDATER="$(dirname -- "${SETTINGS_HELPER}")/retrobox-update"
readonly UPDATER
readonly KEYBOARD_FILE="${RETROBOX_KEYBOARD_FILE:-/etc/default/keyboard}"
readonly LOCALE_DEFAULT="${RETROBOX_LOCALE_DEFAULT:-/etc/default/locale}"
readonly SYSTEMD_DIR="${RETROBOX_SYSTEMD_DIR:-/etc/systemd/system}"
readonly OS_RELEASE="${RETROBOX_OS_RELEASE:-/etc/os-release}"
# the files bash reads for a login shell, in the order it tries them
readonly PROFILES=(".bash_profile" ".bash_login" ".profile")
# what is copied into DATA_DIR
readonly TREE=(install.sh bin libexec share)

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then B=$'\033[1m'; R=$'\033[0m'; else B=""; R=""; fi
info() { echo "${B}[INFO]${R} $*"; }
ok() { echo "${B}[ OK ]${R} $*"; }
warn() { echo "${B}[WARN]${R} $*" >&2; }
bad() { echo "${B}[MISS]${R} $*" >&2; }
die() {
  echo "${B}[ERR ]${R} $*" >&2
  exit 1
}

usage() { sed -n '2,/^set -euo/p' "${SELF}" | sed '$d; s/^# \{0,1\}//'; }

have() { command -v "$1" >/dev/null 2>&1; }

# As root (the package's setup) there is nothing to elevate to.
if ((EUID == 0)); then
  sudo() { "$@"; }
fi

# systemd re-reads its units; in a chroot (an image being built) there is
# nobody to tell, and the unit is read at the first boot.
daemon_reload() {
  [[ -d /run/systemd/system ]] || return 0
  sudo systemctl daemon-reload
}

# is_ours FILE: whether this installer wrote FILE (under either name)
is_ours() { grep -qsE "${OURS_RE}" "$1"; }

# --------------------------------------------------------------- checks
# Which package manager's names to suggest: apt, pacman, dnf or "".
detect_pm() {
  local ids=""
  # shellcheck source=/dev/null
  [[ -r "${OS_RELEASE}" ]] && ids="$(. "${OS_RELEASE}" && echo " ${ID:-} ${ID_LIKE:-} ")"
  case "${ids}" in
  *" debian "* | *" ubuntu "*) echo apt ;;
  *" arch "*) echo pacman ;;
  *" fedora "* | *" rhel "*) echo dnf ;;
  *) echo "" ;;
  esac
}

# pkg_name PM KEY: the package that provides KEY on that distribution.
pkg_name() {
  case "$1:$2" in
  *:labwc) echo labwc ;;
  *:terminal) echo foot ;;
  *:wlr-randr) echo wlr-randr ;;
  *:wireplumber) echo wireplumber ;;
  apt:pactl | dnf:pactl) echo pulseaudio-utils ;;
  pacman:pactl) echo libpulse ;;
  apt:polkit) echo polkitd ;;
  pacman:polkit) echo polkit ;;
  apt:pipewire-pulse | pacman:pipewire-pulse) echo pipewire-pulse ;;
  dnf:pipewire-pulse) echo pipewire-pulseaudio ;;
  apt:dbus-user-session) echo dbus-user-session ;;
  pacman:dbus-user-session) echo dbus ;;
  dnf:dbus-user-session) echo dbus-broker ;;
  apt:dbus) echo dbus-bin ;;
  pacman:dbus) echo dbus ;;
  dnf:dbus) echo dbus-daemon ;;
  apt:xwayland) echo xwayland ;;
  pacman:xwayland) echo xorg-xwayland ;;
  dnf:xwayland) echo xorg-x11-server-Xwayland ;;
  *) echo "$2" ;;
  esac
}

# user_unit_exists FILE...: true if systemd's user units include any of them.
user_unit_exists() {
  local dir file
  local -a dirs
  IFS=: read -r -a dirs <<<"${RETROBOX_USER_UNIT_DIRS:-/usr/lib/systemd/user:/lib/systemd/user:/etc/systemd/user}"
  for dir in "${dirs[@]}"; do
    for file in "$@"; do
      [[ -e "${dir}/${file}" ]] && return 0
    done
  done
  return 1
}

# pipewire-pulse's unit: Arch ships the pipewire-pulse command inside the
# pipewire package, so the command alone proves nothing there.
pipewire_pulse_unit() {
  user_unit_exists pipewire-pulse.service pipewire-pulse.socket
}

MISSING_REQUIRED=()
MISSING_OPTIONAL=()
FAILED=0

# check_required KEY LABEL CMD...: ok if any of the commands exists.
check_required() {
  local key="$1" label="$2" cmd
  shift 2
  for cmd in "$@"; do
    if have "${cmd}"; then
      ok "${label}: $(command -v "${cmd}")"
      return 0
    fi
  done
  bad "${label} is not installed"
  MISSING_REQUIRED+=("${key}")
  FAILED=1
}

# check_optional KEY LABEL WHAT CMD: warns, never fails.
check_optional() {
  if have "$4"; then
    ok "$2: $(command -v "$4")"
  else
    warn "$2 not found (needed for $3)"
    MISSING_OPTIONAL+=("$1")
  fi
}

check_dependencies() {
  local tty="$1"
  check_required labwc labwc labwc
  if have pipewire-pulse && { ! have systemctl || pipewire_pulse_unit; }; then
    ok "pipewire-pulse: $(command -v pipewire-pulse)"
  else
    bad "pipewire-pulse is not installed"
    MISSING_REQUIRED+=(pipewire-pulse)
    FAILED=1
  fi
  check_required terminal "terminal (foot or alacritty)" foot alacritty
  check_required dbus "dbus-run-session" dbus-run-session
  if have systemctl && ! user_unit_exists dbus.socket; then
    warn "no systemd user bus (dbus-user-session): the session falls back to a private bus, with a second set of portals"
    MISSING_OPTIONAL+=(dbus-user-session)
  fi
  ((tty == 1)) || check_required kbd "chvt (to boot on tty${tty})" chvt
  check_optional wlr-randr wlr-randr "the screen and resolution settings" wlr-randr
  check_optional wireplumber wpctl "the volume keys (else pactl or retrobox-overlay)" wpctl
  check_optional xwayland Xwayland "emulators that need X11" Xwayland
  check_optional polkit pkcheck "power off and reboot from the session" pkcheck
  check_optional pactl pactl "the headphones/HDMI audio switch" pactl
  check_optional wlrctl wlrctl "mouse-hide and mouse-show, which move the pointer" wlrctl
  if find_retrobox_root >/dev/null; then
    ok "retrobox-core: $(find_retrobox_root)"
  else
    warn "retrobox-core not found (no retrobox command): the session cannot start without it"
  fi

  print_install_hint
}

print_install_hint() {
  local pm key cmd
  local -a pkgs=() rec=()
  ((${#MISSING_REQUIRED[@]} + ${#MISSING_OPTIONAL[@]} > 0)) || return 0
  pm="$(detect_pm)"
  for key in "${MISSING_REQUIRED[@]}"; do pkgs+=("$(pkg_name "${pm}" "${key}")"); done
  for key in "${MISSING_OPTIONAL[@]}"; do rec+=("$(pkg_name "${pm}" "${key}")"); done
  case "${pm}" in
  apt) cmd="sudo apt install" ;;
  pacman) cmd="sudo pacman -S --needed" ;;
  dnf) cmd="sudo dnf install" ;;
  *) cmd="install with your package manager:" ;;
  esac
  ((${#pkgs[@]} == 0)) || info "Required: ${cmd} ${pkgs[*]}"
  ((${#rec[@]} == 0)) || info "Recommended: ${cmd} ${rec[*]}"
}

UNIT_NAME="retrobox-session-labwc.service"
readonly UNIT_NAME

unit_path() {
  printf '%s/%s\n' "${SYSTEMD_DIR}" "${UNIT_NAME}"
}

# unit_content TTY: the service. It takes TTY over from its getty (Conflicts=),
# logs USER_NAME in through PAM (a real logind session on the seat, which is
# what labwc needs) and runs the session from a login shell, so your PATH is
# the one of your profile. When it ends, however it ends, the getty comes back,
# unless a start or restart of this service is already queued: the getty's
# own start would cancel it, and "systemctl restart" would stop the session
# and never start it again.
# As root (the package's setup) the session runs this tree where it is, and
# labwc's config is rendered by the service itself at every start.
unit_content() {
  local tty="$1" chvt systemctl_bin session_dir="${DATA_DIR}" runtime_name="${UNIT_NAME%.service}"
  # as root nothing of the session lives in a home
  [[ -z "${ROOT_USER}" ]] || session_dir="${SELF_DIR}"
  chvt="$(PATH="${PATH}:/usr/sbin:/sbin" command -v chvt || true)"
  chvt="${chvt:-/usr/bin/chvt}"
  systemctl_bin="$(command -v systemctl || true)"
  systemctl_bin="${systemctl_bin:-/usr/bin/systemctl}"
  cat <<UNIT
# Written ${GENERATED_MARK}: the labwc gaming session of ${USER_NAME} on tty${tty}.
# systemctl stop ${UNIT_NAME} gives tty${tty} its login prompt back.
[Unit]
Description=Retrobox labwc gaming session (tty${tty})
After=systemd-user-sessions.service plymouth-quit-wait.service systemd-logind.service getty@tty${tty}.service
Conflicts=getty@tty${tty}.service

[Service]
Type=simple
User=${USER_NAME}
PAMName=login
TTYPath=/dev/tty${tty}
TTYReset=yes
TTYVHangup=yes
TTYVTDisallocate=yes
StandardInput=tty-fail
StandardOutput=journal
StandardError=journal
UtmpIdentifier=tty${tty}
UtmpMode=user
Environment=RETROBOX_LABWC_TTY=${tty}
ExecStartPre=+-${chvt} ${tty}
UNIT
  if [[ -n "${ROOT_USER}" ]]; then
    # labwc's config is rendered at every start, in the service's runtime directory
    cat <<UNIT
RuntimeDirectory=${runtime_name}
RuntimeDirectoryMode=0755
Environment=RETROBOX_LABWC_CONFIG_DIR=/run/${runtime_name}/labwc
ExecStartPre=/bin/bash -lc 'exec ${SELF_DIR}/libexec/retrobox-session-config'
UNIT
  fi
  cat <<UNIT
ExecStart=/bin/bash -lc 'exec ${session_dir}/bin/retrobox-session-labwc'
ExecStopPost=+-/bin/sh -c '${systemctl_bin} list-jobs --no-legend | grep -qE "${UNIT_NAME} +(start|restart)" || exec ${systemctl_bin} --no-block start getty@tty${tty}.service'
Restart=no
TimeoutStopSec=12

[Install]
WantedBy=multi-user.target
UNIT
}

# What the system part needs; set by check_service.
NEED_SERVICE=0

check_service() {
  local tty="$1" file
  NEED_SERVICE=0
  file="$(unit_path)"
  if [[ ! -f "${file}" ]]; then
    bad "the service ${UNIT_NAME} is not installed"
    NEED_SERVICE=1
  elif [[ -n "${RETROBOX_SESSION_SERVICE_READY:-}" ]]; then
    ok "the service ${UNIT_NAME} was set up as root just before (tty${tty})"
  elif [[ "$(cat -- "${file}")" != "$(unit_content "${tty}")" ]]; then
    bad "the service ${UNIT_NAME} is not up to date"
    NEED_SERVICE=1
  else
    ok "the service ${UNIT_NAME} is in place (tty${tty})"
  fi
}

print_service_hint() {
  local tty="$1" file
  file="$(unit_path)"
  info "install.sh sets this up for you (with sudo); by hand it is:"
  echo "  sudo tee ${file} >/dev/null <<'UNIT'"
  unit_content "${tty}"
  echo "UNIT"
  echo "  sudo systemctl daemon-reload"
  echo "  sudo systemctl enable ${UNIT_NAME}"
}

# Writes the service and enables it at boot. Records what it did in
# SYSTEM_NOTES for the manifest (so --uninstall can undo exactly it).
SYSTEM_NOTES=""
PREV_NOTES=""
install_service() {
  local tty="$1" file tmp
  file="$(unit_path)"
  have sudo || die "sudo is needed for the service (or do it yourself and use --no-system)"
  if ((NEED_SERVICE == 1)); then
    info "Writing the service (sudo): ${file}"
    tmp="$(mktemp)"
    unit_content "${tty}" >"${tmp}"
    sudo install -d -m 0755 -- "${SYSTEMD_DIR}" || die "sudo failed"
    sudo install -m 0644 -- "${tmp}" "${file}" || die "sudo failed"
    rm -f -- "${tmp}"
    daemon_reload
  fi
  if ! systemctl is-enabled --quiet "${UNIT_NAME}" 2>/dev/null; then
    sudo systemctl enable "${UNIT_NAME}" >/dev/null 2>&1 || die "could not enable ${UNIT_NAME}"
  fi
  SYSTEM_NOTES+="system_unit=${file}"$'\n'
}

# manifest_get KEY: the value recorded in the manifest, if any.
manifest_get() {
  [[ -f "${MANIFEST}" ]] || return 0
  sed -n "s/^$1=//p" "${MANIFEST}" | head -n1
}

# What an earlier version of this installer left: an autologin drop-in on the
# getty (the session started from a login hook). The service replaces it.
remove_old_dropin() {
  local dropin enabled tty
  dropin="$(manifest_get system_dropin)"
  enabled="$(manifest_get getty_enabled)"
  tty="$(installed_tty || true)"
  [[ -n "${dropin}" ]] || return 0
  if ((SYSTEM == 0)) || ! have sudo; then
    warn "Left in the system (remove as root): ${dropin}"
    [[ -z "${enabled}" ]] || warn "  and: systemctl disable getty@tty${tty}.service"
    return 0
  fi
  info "Removing the autologin drop-in of the previous install (sudo): ${dropin}"
  is_ours "${dropin}" && sudo rm -f -- "${dropin}"
  sudo rmdir --ignore-fail-on-non-empty -- "$(dirname -- "${dropin}")" 2>/dev/null || true
  [[ -z "${enabled}" ]] || sudo systemctl disable "getty@tty${tty}.service" >/dev/null 2>&1 || true
  daemon_reload
}

# merge_notes: SYSTEM_NOTES plus, for each key it lacks, the line an earlier
# run recorded (a re-run that finds everything in place adds nothing).
merge_notes() {
  local key line
  local -a keys=(system_unit polkit_rule settings_helper polkit_policy)
  # an old autologin drop-in that could not be removed (--no-system) stays on record
  ((SYSTEM == 1)) || keys+=(system_dropin getty_enabled)
  for key in "${keys[@]}"; do
    grep -q "^${key}=" <<<"${SYSTEM_NOTES}" && continue
    line="$(grep "^${key}=" <<<"${PREV_NOTES}" || true)"
    [[ -z "${line}" ]] || SYSTEM_NOTES+="${line}"$'\n'
  done
}

polkit_rule_path() {
  printf '%s/50-retrobox-console.rules\n' "${POLKIT_DIR}"
}

polkit_rule_content() {
  "${SELF_DIR}/libexec/retrobox-polkit-rule" --mark "${GENERATED_MARK}" --unit "${UNIT_NAME}" "${USER_NAME}"
}

# Lets the user power off, reboot and manage the service without a password.
install_polkit_rule() {
  local file tmp
  file="$(polkit_rule_path)"
  if ! have pkcheck; then
    warn "polkit is not installed: no rule written, power off and reboot may ask for a password."
    return 0
  fi
  if [[ -f "${file}" && "$(cat -- "${file}")" == "$(polkit_rule_content)" ]]; then
    ok "polkit rule already in place (${file})"
    return 0
  fi
  have sudo || die "sudo is needed for the polkit rule (or use --no-polkit)"
  info "Writing the polkit rule (sudo): ${file}"
  tmp="$(mktemp)"
  polkit_rule_content >"${tmp}"
  sudo install -d -m 0755 -- "${POLKIT_DIR}" || die "sudo failed"
  sudo install -m 0644 -- "${tmp}" "${file}" || die "sudo failed"
  rm -f -- "${tmp}"
  SYSTEM_NOTES+="polkit_rule=${file}"$'\n'
}

helper_policy_content() {
  sed -e "s|@HELPER@|${SETTINGS_HELPER}|" -e "s|@UPDATER@|${UPDATER}|" \
    -e "s|@MARK@|Written ${GENERATED_MARK} - do not edit|" \
    "${SELF_DIR}/share/polkit/${POLICY_NAME}.in"
}

# Where the keyboard and the language are /etc/default/keyboard and
# /etc/default/locale (Debian), localed can't set them: retrobox-settings-helper
# does, as root, through pkexec and the polkit action of its root-owned copy
# (the polkit rule grants that action to the user). On Debian (apt) the
# system's update goes the same way: retrobox-update, next to it.
install_settings_helper() {
  local policy="${POLKIT_ACTIONS_DIR}/${POLICY_NAME}" tmp lists
  lists="$(dirname -- "${UPDATER}")/releases.d"
  [[ -f "${KEYBOARD_FILE}" || -e "${LOCALE_DEFAULT}" ]] || have apt-get || return 0
  if [[ -f "${policy}" ]] && ! is_ours "${policy}"; then
    ok "settings helper in place (the retrobox-system-settings package's)"
    return 0
  fi
  if ! have pkexec; then
    warn "pkexec is not installed: the keyboard layout and the language can't be set from EmulationStation (apt install pkexec)."
  fi
  tmp="$(mktemp)"
  helper_policy_content >"${tmp}"
  if cmp -s -- "${tmp}" "${policy}" && cmp -s -- "${SELF_DIR}/libexec/retrobox-settings-helper" "${SETTINGS_HELPER}" &&
    cmp -s -- "${SELF_DIR}/bin/retrobox-update" "${UPDATER}" &&
    cmp -s -- "${SELF_DIR}/share/releases.d/retrobox.list" "${lists}/retrobox.list"; then
    rm -f -- "${tmp}"
    ok "settings helper already in place (${SETTINGS_HELPER})"
    return 0
  fi
  have sudo || die "sudo is needed for the settings helper (or use --no-polkit)"
  info "Installing the settings helper, retrobox-update and their polkit actions (sudo): ${SETTINGS_HELPER} ${UPDATER} ${policy}"
  sudo install -D -m 0755 -- "${SELF_DIR}/libexec/retrobox-settings-helper" "${SETTINGS_HELPER}" || die "sudo failed"
  sudo install -D -m 0755 -- "${SELF_DIR}/bin/retrobox-update" "${UPDATER}" || die "sudo failed"
  sudo install -D -m 0644 -- "${SELF_DIR}/share/releases.d/retrobox.list" "${lists}/retrobox.list" || die "sudo failed"
  sudo install -D -m 0644 -- "${tmp}" "${policy}" || die "sudo failed"
  rm -f -- "${tmp}"
  SYSTEM_NOTES+="settings_helper=${SETTINGS_HELPER}"$'\n'"polkit_policy=${policy}"$'\n'
}

report_keyboard() {
  detect_keyboard
  info "Keyboard: ${XKB_LAYOUT}${XKB_VARIANT:+ ${XKB_VARIANT}} (from ${KB_SOURCE})"
  if [[ "${KB_SOURCE}" == default* ]]; then
    warn "no system keyboard found: Debian: sudo dpkg-reconfigure keyboard-configuration; others: localectl set-x11-keymap LAYOUT"
  fi
}

# --------------------------------------------------------------- install
# The gaming TTY that was installed, if the script ran before.
installed_tty() {
  [[ -f "${MANIFEST}" ]] || return 1
  sed -n 's/^tty=//p' "${MANIFEST}" | head -n1
}

# Escapes a string for the replacement side of a sed s||| expression.
sed_escape() {
  local value="$1"
  value="${value//\\/\\\\}"
  value="${value//|/\\|}"
  printf '%s' "${value//&/\\&}"
}

# render TEMPLATE DESTINATION: fills in the @...@ placeholders of this
# install (and nothing else: rc.xml has wpctl's own @DEFAULT_AUDIO_SOURCE@).
render() {
  sed -e "s|@LABWC_DIR@|$(sed_escape "${DATA_DIR}")|g" \
    -e "s|@TERMINAL@|$(sed_escape "${TERMINAL}")|g" \
    -e "s|@SCREENSHOT_CMD@|$(sed_escape "${SCREENSHOT_CMD}")|g" \
    -e "s|@SYSCONF_DIR@|$(sed_escape "$(retrobox_system_config_dir)")|g" \
    "$1" >"$2"
}

# Moves aside a file we are about to replace unless we generated it.
backup_foreign() {
  local file="$1" backup
  if [[ -f "${file}" && ! -L "${file}" ]] && ! is_ours "${file}"; then
    backup="${file}.bak-$(date +%Y%m%d%H%M%S)"
    mv -- "${file}" "${backup}"
    warn "Kept your own $(basename -- "${file}") as ${backup}"
  fi
}

copy_tree() {
  local item staging="${DATA_DIR}.new.$$"
  if [[ "${SELF_DIR}" == "$(realpath -m -- "${DATA_DIR}")" ]]; then
    return 0 # already running from the installed copy
  fi
  info "Copying the session files to ${DATA_DIR}..."
  rm -rf -- "${staging}"
  mkdir -p -- "${staging}"
  for item in "${TREE[@]}"; do cp -a -- "${SELF_DIR}/${item}" "${staging}/"; done
  # keep the manifest of a previous install (it is rewritten at the end)
  [[ -f "${MANIFEST}" ]] && cp -a -- "${MANIFEST}" "${staging}/"
  rm -rf -- "${DATA_DIR}.old.$$"
  [[ -e "${DATA_DIR}" ]] && mv -- "${DATA_DIR}" "${DATA_DIR}.old.$$"
  mv -- "${staging}" "${DATA_DIR}"
  rm -rf -- "${DATA_DIR}.old.$$"
}

write_labwc_config() {
  local root name
  info "Writing the labwc config to ${CONFIG_DIR}..."
  mkdir -p -- "${CONFIG_DIR}"

  TERMINAL="foot"
  have foot || TERMINAL="alacritty"
  if root="$(find_retrobox_root)" && [[ -x "${root}/bin/retrobox-screenshot" ]]; then
    SCREENSHOT_CMD="${root}/bin/retrobox-screenshot"
  else
    SCREENSHOT_CMD="retrobox-screenshot"
  fi

  for name in rc.xml autostart; do
    backup_foreign "${CONFIG_DIR}/${name}"
    rm -f -- "${CONFIG_DIR}/${name}"
    render "${DATA_DIR}/share/labwc/${name}.in" "${CONFIG_DIR}/${name}"
  done
  # no paths in it: linked, so updates apply right away
  backup_foreign "${CONFIG_DIR}/themerc-override"
  ln -sfn -- "${DATA_DIR}/share/labwc/themerc-override" "${CONFIG_DIR}/themerc-override"
}

# What a normal quit of retrobox does: the choice given, else the one already
# installed, else power off. The session reads it from this file.
write_on_quit() {
  local file="${CONFIG_DIR}/on_quit"
  [[ -n "${ON_QUIT}" ]] || ON_QUIT="$(cat -- "${file}" 2>/dev/null || true)"
  [[ -n "${ON_QUIT}" ]] || ON_QUIT="poweroff"
  info "When retrobox quits normally: ${ON_QUIT} (${file})"
  printf '%s\n' "${ON_QUIT}" >"${file}"
}

write_tty_setting() {
  info "Gaming TTY: ${TTY} (${TTY_DROPIN})"
  mkdir -p -- "$(dirname -- "${TTY_DROPIN}")"
  cat >"${TTY_DROPIN}" <<INI
# Written ${GENERATED_MARK}.
[advanced]
labwc_tty = ${TTY}

[core]
# Retrobox is the machine's only screen: the session scripts pass --console
# to retrobox (EmulationStation can't be quit; QUIT offers restart, suspend
# or shut down). Its system settings set the machine's time zone, keyboard
# and language with retrobox-system-settings.
system_settings = ${DATA_DIR}/bin/retrobox-system-settings
INI
}

# Deletes our block from a profile (if it is there). Written back with cat so
# a symlinked profile (dotfile managers) stays a symlink.
remove_block() {
  local file="$1" tmp
  [[ -f "${file}" ]] && grep -qF "${BLOCK_BEGIN}" "${file}" || return 0
  tmp="$(mktemp)"
  awk -v begin="${BLOCK_BEGIN}" -v end="${BLOCK_END}" '
    $0 == begin { skip = 1; next }
    skip && $0 == end { skip = 0; next }
    !skip { print }
  ' "${file}" >"${tmp}"
  cat -- "${tmp}" >"${file}"
  rm -f -- "${tmp}"
}

# What the old packages' retrobox-labwc-setup left in the home directory:
# its hook would start a second session from the old install.
remove_legacy() {
  local hook="${HOME}/.bashrc.d/64_retrobox" name
  # the login hook of the previous version: the service replaces it
  for name in "${PROFILES[@]}"; do
    if grep -qsF "${BLOCK_BEGIN}" "${HOME}/${name}"; then
      info "Removing the old session hook from ~/${name} (the service replaces it)..."
      remove_block "${HOME}/${name}"
    fi
  done
  if grep -qsF "retrobox-labwc-setup" "${hook}"; then
    info "Removing the old session hook ${hook}..."
    rm -f -- "${hook}"
  fi
  if grep -qsF "retrobox-labwc-setup" "${HOME}/.config/labwc/rc.xml" 2>/dev/null; then
    warn "${HOME}/.config/labwc was written by the old retrobox-labwc-setup; it is not used any more (remove it by hand)."
  fi
  if [[ -e /usr/local/bin/go2tty || -e /etc/sudoers.d/retrobox-go2tty ]] ||
    compgen -G '/etc/sudoers.d/retrobox-labwc-*' >/dev/null; then
    warn "go2tty and its sudoers rules from the old install are still in the system and no longer needed (remove them as root)."
  fi
}

# The session used to be retrobox-labwc: its copy, config, service, rule and
# link move to the new names. The copy (with its manifest: the TTY, an old
# autologin drop-in to remove) and the config (the on-quit choice) are moved;
# the old service is disabled and its unit and polkit rule removed, as the new
# ones replace them. A session still running goes on until the next boot.
migrate_old_names() {
  local old_manifest="${OLD_DATA_DIR}/.install-manifest" unit rule
  [[ -f "${old_manifest}" && ! -f "${MANIFEST}" ]] || return 0
  info "Moving the retrobox-labwc install to its new names (retrobox-session-labwc)..."
  unit="$(sed -n 's/^system_unit=//p' "${old_manifest}" | head -n1)"
  rule="$(sed -n 's/^polkit_rule=//p' "${old_manifest}" | head -n1)"
  if [[ -n "${unit}${rule}" ]]; then
    if ((SYSTEM == 1)) && have sudo; then
      info "Removing the old service and polkit rule (sudo): ${unit} ${rule}"
      if [[ -n "${unit}" ]]; then
        sudo systemctl disable "${OLD_UNIT_NAME}" >/dev/null 2>&1 || true
        is_ours "${unit}" && sudo rm -f -- "${unit}"
        daemon_reload
      fi
      [[ -z "${rule}" ]] || ! is_ours "${rule}" || sudo rm -f -- "${rule}"
    elif [[ -z "${RETROBOX_SESSION_SERVICE_READY:-}" ]]; then
      warn "Left in the system (remove as root, and disable ${OLD_UNIT_NAME}): ${unit} ${rule}"
    fi # (else root took them away just before, in do_install_root)
  fi
  mkdir -p -- "$(dirname -- "${DATA_DIR}")"
  mv -- "${OLD_DATA_DIR}" "${DATA_DIR}"
  sed -i '/^system_unit=/d; /^polkit_rule=/d' "${MANIFEST}"
  if [[ -d "${OLD_CONFIG_DIR}" && ! -e "${CONFIG_DIR}" ]]; then
    mkdir -p -- "$(dirname -- "${CONFIG_DIR}")"
    mv -- "${OLD_CONFIG_DIR}" "${CONFIG_DIR}"
  fi
  if [[ -L "${BIN_DIR}/retrobox-labwc-session" ]]; then
    rm -f -- "${BIN_DIR}/retrobox-labwc-session"
  fi
  if systemctl is-active --quiet "${OLD_UNIT_NAME}" 2>/dev/null; then
    warn "The old session (${OLD_UNIT_NAME}) is still running: reboot to start the new one."
  fi
}

# labwc's config (and the on-quit choice in it) moves into ~/.config/retrobox,
# where all of Retrobox's configuration is.
migrate_config_dir() {
  [[ -d "${PREV_CONFIG_DIR}" && ! -L "${PREV_CONFIG_DIR}" ]] || return 0
  if [[ -e "${CONFIG_DIR}" ]]; then
    warn "${PREV_CONFIG_DIR} is not used any more (${CONFIG_DIR} is): remove it by hand."
    return 0
  fi
  info "Moving labwc's config into Retrobox's: ${PREV_CONFIG_DIR} -> ${CONFIG_DIR}"
  mkdir -p -- "$(dirname -- "${CONFIG_DIR}")"
  mv -- "${PREV_CONFIG_DIR}" "${CONFIG_DIR}"
}

do_install() {
  local prev

  migrate_old_names
  migrate_config_dir

  # what an earlier run did to the system, kept when this one has nothing to add
  PREV_NOTES="$(grep -E '^(system_unit|polkit_rule|settings_helper|polkit_policy|system_dropin|getty_enabled)=' "${MANIFEST}" 2>/dev/null || true)"
  if prev="$(installed_tty)"; then
    if [[ -n "${TTY_ARG}" ]] && ((10#${TTY_ARG} != 10#${prev})); then
      # the root part (the package's setup) has put the service on the new TTY already
      [[ -n "${RETROBOX_SESSION_SERVICE_READY:-}" ]] ||
        die "already installed on tty${prev}: run ./install.sh --uninstall before using tty${TTY_ARG}"
      TTY="$((10#${TTY_ARG}))"
      info "Moving from tty${prev} to tty${TTY}."
    else
      TTY="$((10#${prev}))"
      info "Already installed on tty${TTY}: updating."
    fi
  else
    [[ -n "${TTY_ARG}" ]] || die "which TTY? run it again with --tty N (e.g. --tty 1)"
    TTY="$((10#${TTY_ARG}))"
  fi

  info "Checking the system for tty${TTY}..."
  check_dependencies "${TTY}"
  check_service "${TTY}"
  report_keyboard
  if ((FAILED == 1)); then
    ((FORCE == 1)) || die "fix what is marked [MISS] above and run it again (or use --force)"
    warn "Installing anyway (--force)."
  fi
  if ((SYSTEM == 1)); then
    remove_old_dropin
    install_service "${TTY}"
  elif ((NEED_SERVICE == 1)); then
    if ((FORCE == 1)); then
      warn "The service is not set up (--no-system): the session will not start by itself."
    else
      print_service_hint "${TTY}"
      die "the service is not set up and --no-system was given (or use --force)"
    fi
  fi

  if ((SYSTEM == 1 && POLKIT == 1)); then
    install_polkit_rule
    install_settings_helper
  fi

  case "${DATA_DIR}${CONFIG_DIR}" in
  *[[:space:]\&\<\>\'\"\\]*) die "paths with spaces or quotes are not supported (${DATA_DIR}, ${CONFIG_DIR})" ;;
  *) ;;
  esac

  copy_tree
  write_labwc_config
  write_on_quit
  write_tty_setting
  remove_legacy

  mkdir -p -- "${BIN_DIR}"
  ln -sfn -- "${DATA_DIR}/bin/retrobox-session-labwc" "${SESSION_LINK}"
  ln -sfn -- "${DATA_DIR}/bin/retrobox-system-settings" "${SETTINGS_LINK}"
  ln -sfn -- "${DATA_DIR}/bin/retrobox-xdp-dns" "${XDP_DNS_LINK}"
  [[ ":${PATH}:" == *":${BIN_DIR}:"* ]] || warn "${BIN_DIR} is not in your PATH (retrobox-session-labwc is linked there)."

  merge_notes
  printf 'tty=%s\nuser=%s\ndate=%s\n%s' "${TTY}" "${USER_NAME}" "$(date -Iseconds)" "${SYSTEM_NOTES}" >"${MANIFEST}"
  ok "Installed. The session starts at boot on tty${TTY}."
  info "Start it now: systemctl start ${UNIT_NAME}   (sudo if --no-polkit; stop gives the tty its login prompt)"
  if systemctl is-active --quiet "${UNIT_NAME}" 2>/dev/null; then
    info "The session is running with the files it started with: systemctl restart ${UNIT_NAME} to use the new ones."
  fi
  info "Remove it with: ${DATA_DIR}/install.sh --uninstall"
}

# ------------------------------------------------------------- uninstall
# Undoes what install_service and install_polkit_rule recorded in the manifest.
uninstall_system() {
  local unit rule dropin helper policy
  unit="$(manifest_get system_unit)"
  rule="$(manifest_get polkit_rule)"
  dropin="$(manifest_get system_dropin)"
  helper="$(manifest_get settings_helper)"
  policy="$(manifest_get polkit_policy)"
  [[ -n "${unit}${rule}${dropin}${helper}${policy}" ]] || return 1
  if ((SYSTEM == 0)) || ! have sudo; then
    [[ -z "${unit}" ]] || warn "Left in the system (remove as root): ${unit} (and: systemctl disable ${UNIT_NAME})"
    [[ -z "${rule}${helper}${policy}" ]] || warn "Left in the system (remove as root): ${rule} ${helper} ${policy}"
    remove_old_dropin
    return 0
  fi
  if [[ -n "${rule}" ]]; then
    info "Removing ${rule} (sudo)..."
    is_ours "${rule}" && sudo rm -f -- "${rule}"
  fi
  if [[ -n "${policy}" ]] && is_ours "${policy}"; then
    info "Removing ${policy} (sudo)..."
    sudo rm -f -- "${policy}"
  fi
  if [[ -n "${helper}" ]] && grep -qs '^# retrobox-settings-helper: ' "${helper}"; then
    info "Removing ${helper} and retrobox-update next to it (sudo)..."
    sudo rm -f -- "${helper}"
    if grep -qs '^# retrobox-update: ' "$(dirname -- "${helper}")/retrobox-update"; then
      sudo rm -f -- "$(dirname -- "${helper}")/retrobox-update" "$(dirname -- "${helper}")/releases.d/retrobox.list"
      sudo rmdir --ignore-fail-on-non-empty -- "$(dirname -- "${helper}")/releases.d" 2>/dev/null || true
    fi
    sudo rmdir --ignore-fail-on-non-empty -- "$(dirname -- "${helper}")" 2>/dev/null || true
  fi
  if [[ -n "${unit}" ]]; then
    info "Removing ${unit} (sudo)..."
    sudo systemctl disable "${UNIT_NAME}" >/dev/null 2>&1 || true
    is_ours "${unit}" && sudo rm -f -- "${unit}"
    daemon_reload
  fi
  remove_old_dropin
}

do_uninstall() {
  local name found=0
  cd /

  if uninstall_system; then found=1; fi

  for name in "${PROFILES[@]}"; do
    if grep -qsF "${BLOCK_BEGIN}" "${HOME}/${name}"; then
      info "Removing the session hook from ~/${name}..."
      remove_block "${HOME}/${name}"
      # a profile that only had our block is gone with it
      grep -qs '[^[:space:]]' "${HOME}/${name}" || rm -f -- "${HOME}/${name}"
      found=1
    fi
  done
  if [[ -d "${CONFIG_DIR}" ]]; then
    info "Removing ${CONFIG_DIR}..."
    rm -rf -- "${CONFIG_DIR}"
    found=1
  fi
  if is_ours "${TTY_DROPIN}"; then
    info "Removing ${TTY_DROPIN}..."
    rm -f -- "${TTY_DROPIN}"
    rmdir --ignore-fail-on-non-empty -- "$(dirname -- "${TTY_DROPIN}")" 2>/dev/null || true
    found=1
  fi
  if [[ -L "${SETTINGS_LINK}" && "$(readlink -- "${SETTINGS_LINK}")" == "${DATA_DIR}/"* ]]; then
    rm -f -- "${SETTINGS_LINK}"
  fi
  if [[ -L "${XDP_DNS_LINK}" && "$(readlink -- "${XDP_DNS_LINK}")" == "${DATA_DIR}/"* ]]; then
    rm -f -- "${XDP_DNS_LINK}"
  fi
  if [[ -L "${SESSION_LINK}" && "$(readlink -- "${SESSION_LINK}")" == "${DATA_DIR}/"* ]]; then
    rm -f -- "${SESSION_LINK}"
  fi
  if [[ -d "${DATA_DIR}" ]]; then
    info "Removing ${DATA_DIR}..."
    rm -rf -- "${DATA_DIR}"
    found=1
  fi

  if ((found == 0)); then
    info "Nothing to remove."
  else
    ok "Removed. If the session is still running: systemctl stop ${UNIT_NAME} (or reboot) gives the tty its login prompt back."
  fi
}

# ----------------------------------------------------------- root mode
# Nothing of the session is generated in the home of NAME: the service runs
# this tree where it is and renders labwc's config each time it starts. What
# an earlier version of this script left there (a copy of the tree, labwc's
# config, 50-labwc.ini) is not read any more; install.sh --uninstall, run as
# NAME, removes it.

# The service and the polkit rule of an install under the old names
# (retrobox-labwc), found by their fixed names and their mark: two services
# fighting over a TTY is what leaving them would give. The files in the home
# are moved to the new names by the user's part.
remove_old_system_files_root() {
  local unit rule
  unit="${SYSTEMD_DIR}/${OLD_UNIT_NAME}"
  rule="${POLKIT_DIR}/${OLD_POLKIT_RULE_NAME}"
  if [[ -f "${unit}" ]] && is_ours "${unit}"; then
    info "Removing the old service ${unit}..."
    systemctl disable "${OLD_UNIT_NAME}" >/dev/null 2>&1 || true
    rm -f -- "${unit}"
    daemon_reload
    if systemctl is-active --quiet "${OLD_UNIT_NAME}" 2>/dev/null; then
      warn "The old session (${OLD_UNIT_NAME}) is still running: reboot to start the new one."
    fi
  fi
  if [[ -f "${rule}" ]] && is_ours "${rule}"; then
    info "Removing the old polkit rule ${rule}..."
    rm -f -- "${rule}"
  fi
}

# The service, found by its fixed path and its mark: taken away when the
# session is a display manager's.
remove_service_root() {
  local unit
  unit="$(unit_path)"
  [[ -f "${unit}" ]] && is_ours "${unit}" || return 0
  info "Removing ${unit}: the display manager starts the session..."
  systemctl disable "${UNIT_NAME}" >/dev/null 2>&1 || true
  rm -f -- "${unit}"
  daemon_reload
  if systemctl is-active --quiet "${UNIT_NAME}" 2>/dev/null; then
    warn "The session started by the service is still running: reboot to leave it to the display manager."
  fi
}

# labwc_start = display-manager: the display manager starts the session
# (retrobox-labwc.desktop), so no service; the polkit rule and the settings
# helper are the same.
do_install_root_display_manager() {
  info "Checking the system..."
  check_dependencies "${TTY_ARG:-8}"
  report_keyboard
  if ((FAILED == 1)); then
    ((FORCE == 1)) || die "fix what is marked [MISS] above and run it again (or use --force)"
    warn "Installing anyway (--force)."
  fi
  remove_old_system_files_root
  remove_service_root
  if ((POLKIT == 1)); then
    install_polkit_rule
    install_settings_helper
  fi
  ok "Installed. A display manager starts the session of ${USER_NAME}: the Wayland session \"Retrobox (labwc)\" (retrobox-labwc)."
  info "With LightDM, log ${USER_NAME} into it automatically: autologin-user=${USER_NAME} and autologin-session=retrobox-labwc (example: /usr/share/doc/retrobox-session-labwc/examples/lightdm-retrobox-labwc.conf)."
}

do_install_root() {
  local start
  start="$(machine_setting advanced labwc_start || true)"
  case "${start:-service}" in
  service) ;;
  display-manager)
    do_install_root_display_manager
    return
    ;;
  *) die "[advanced] labwc_start in /etc/retrobox/retrobox.ini must be service or display-manager, got '${start}'" ;;
  esac
  if [[ -z "${TTY_ARG}" ]]; then
    TTY_ARG="$(machine_setting advanced labwc_tty || true)"
    TTY_ARG="${TTY_ARG:-8}"
  fi
  is_valid_tty "${TTY_ARG}" || die "the TTY (labwc_tty in /etc/retrobox/retrobox.ini, or --tty) must be a VT number between 1 and 12, got '${TTY_ARG}'"
  TTY="$((10#${TTY_ARG}))"
  case "${SELF_DIR}" in
  *[[:space:]\&\<\>\'\"\\]*) die "paths with spaces or quotes are not supported (${SELF_DIR})" ;;
  *) ;;
  esac

  info "Checking the system for tty${TTY}..."
  check_dependencies "${TTY}"
  check_service "${TTY}"
  report_keyboard
  if ((FAILED == 1)); then
    ((FORCE == 1)) || die "fix what is marked [MISS] above and run it again (or use --force)"
    warn "Installing anyway (--force)."
  fi
  remove_old_system_files_root
  install_service "${TTY}"
  if ((POLKIT == 1)); then
    install_polkit_rule
    install_settings_helper
  fi
  ok "Installed. The session of ${USER_NAME} starts at boot on tty${TTY}."
  info "Start it now: systemctl start ${UNIT_NAME}"
  if systemctl is-active --quiet "${UNIT_NAME}" 2>/dev/null; then
    info "The session is running with the unit it started with: systemctl restart ${UNIT_NAME} (or reboot) to apply the change."
  fi
}

# The system part only, found by its fixed paths and its mark (never from a
# manifest in a home): what a package removal takes away.
do_uninstall_system_root() {
  local unit rule found=0
  unit="$(unit_path)"
  rule="$(polkit_rule_path)"
  if [[ -f "${unit}" ]] && is_ours "${unit}"; then
    info "Removing ${unit}..."
    systemctl disable "${UNIT_NAME}" >/dev/null 2>&1 || true
    rm -f -- "${unit}"
    daemon_reload
    found=1
  fi
  if [[ -f "${rule}" ]] && is_ours "${rule}"; then
    info "Removing ${rule}..."
    rm -f -- "${rule}"
    found=1
  fi
  if ((found == 0)); then
    info "Nothing to remove in the system."
  else
    ok "Removed the system part. The files in the home of the user stay (as that user: install.sh --uninstall)."
  fi
}

# ------------------------------------------------------------------ main
TTY_ARG=""
FORCE=0
ON_QUIT=""
SYSTEM=1
POLKIT=1
CHECK_ONLY=0
UNINSTALL=0
while (($# > 0)); do
  case "$1" in
  --tty)
    TTY_ARG="${2:?--tty needs a VT number}"
    shift 2
    ;;
  --on-quit)
    ON_QUIT="${2:?--on-quit needs poweroff or shell}"
    shift 2
    ;;
  --force)
    FORCE=1
    shift
    ;;
  --no-system)
    SYSTEM=0
    shift
    ;;
  --no-polkit)
    POLKIT=0
    shift
    ;;
  --check)
    CHECK_ONLY=1
    shift
    ;;
  --uninstall)
    UNINSTALL=1
    shift
    ;;
  --user)
    : "${2:?--user needs a user name}"
    shift 2
    ;;
  --machine)
    shift
    ;;
  -h | --help)
    usage
    exit 0
    ;;
  *) die "unknown option: $1 (see --help)" ;;
  esac
done

USER_NAME="${ROOT_USER:-$(id -un)}"
readonly USER_NAME
if ((EUID == 0 && UNINSTALL == 0)) && [[ -z "${ROOT_USER}" ]]; then
  die "run it as the user who plays, not as root (as root: --machine or --user NAME, or --uninstall for the system part)"
fi
if ((EUID == 0 && SYSTEM == 0)); then
  die "--no-system makes no sense as root: the system part is what root is for"
fi
[[ -z "${ON_QUIT}" || "${ON_QUIT}" == "poweroff" || "${ON_QUIT}" == "shell" ]] || die "--on-quit needs poweroff or shell"
if ((EUID == 0)) && [[ -n "${ON_QUIT}" ]]; then
  die "--on-quit is for the user's own install: as root, the machine's [advanced] labwc_on_quit in retrobox.ini says it"
fi
[[ -z "${TTY_ARG}" ]] || is_valid_tty "${TTY_ARG}" || die "--tty needs a VT number between 1 and 12"

if ((UNINSTALL == 1)); then
  if ((EUID == 0)); then do_uninstall_system_root; else do_uninstall; fi
  exit 0
fi

if ((CHECK_ONLY == 1)); then
  TTY="$(installed_tty || true)"
  if [[ -n "${TTY_ARG}" ]]; then TTY="$((10#${TTY_ARG}))"; fi
  [[ -n "${TTY}" ]] || die "which TTY? use --check --tty N"
  check_dependencies "${TTY}"
  check_service "${TTY}"
  report_keyboard
  if ((NEED_SERVICE == 1)); then
    FAILED=1
    print_service_hint "${TTY}"
  fi
  exit "${FAILED}"
fi

if ((EUID == 0)); then do_install_root; else do_install; fi
