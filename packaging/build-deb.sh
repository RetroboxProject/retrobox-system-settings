#!/usr/bin/env bash
# Builds the Debian packages of this tree, all in /opt/retrobox:
#
#   retrobox-console-settings   what every console needs: retrobox-console-settings
#                              (time zone, keyboard), retrobox-polkit-rule,
#                              retrobox-volume and the shared helpers
#   retrobox-system-settings   its old name: only brings the new one
#   retrobox-session-labwc     the labwc (Wayland) session for LightDM
#                              (/usr/share/wayland-sessions/retrobox-labwc.desktop)
#   retrobox-session-openbox   the Openbox (X11) session for a display manager
#                              (/usr/share/xsessions/retrobox-openbox.desktop)
#
# The tree lives in /opt/retrobox (the retrobox layout); only what must be in
# /usr does so: the /usr/bin symlinks and the .desktop file and the polkit
# action, which the session and the desktop manager look up in /usr. The
# machine's configuration (session.d, the Openbox rc.xml) goes in
# /etc/retrobox, and is not shipped here, but for retrostation's defaults in
# the sessions (retrostation.cfg, a conffile).
#
#   packaging/build-deb.sh [VERSION] [OUTPUT_DIR]
#
# VERSION defaults to the latest tag (v1.2 -> 1.2), else 0.0.0; OUTPUT_DIR to
# dist/. Both sessions depend on lightdm and retrobox-greeter: LightDM logs
# in by itself at the boot (retrobox-labwc, else retrobox-openbox), and shows the
# greeter as the lock screen (a suspend, Win+L) and after a session ends. Their
# postinst sets LightDM up (libexec/retrobox-lightdm-config; install.sh --machine
# for labwc, which also writes the polkit rule for the user who plays) and their
# postrm takes that away with the last session.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
VERSION="${1:-$(git -C "${ROOT}" describe --tags --abbrev=0 2>/dev/null || echo 0.0.0)}"
VERSION="${VERSION#v}"
OUT="${2:-${ROOT}/dist}"
[[ "${VERSION}" =~ ^[0-9][0-9A-Za-z.+~-]*$ ]] || { echo "build-deb: bad version '${VERSION}'" >&2; exit 1; }
readonly RETROBOX_PATH="opt/retrobox"
readonly HOMEPAGE="https://github.com/RetroboxProject/retrobox-console-settings"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# new_package NAME: an empty package tree, printed
new_package() {
  local stage="${WORK}/$1"
  mkdir -p "${stage}/DEBIAN" "${stage}/${RETROBOX_PATH}" "${stage}/usr/bin" "${stage}/usr/share/doc/$1"
  chmod 0755 "${stage}"
  cp "${ROOT}/LICENSE" "${stage}/usr/share/doc/$1/copyright"
  printf '%s\n' "${stage}"
}

# add STAGE PATH...: files or folders of this tree, at the same place under RETROBOX_PATH
add() {
  local stage="$1" item
  shift
  for item in "$@"; do
    mkdir -p "${stage}/${RETROBOX_PATH}/$(dirname -- "${item}")"
    cp -a "${ROOT}/${item}" "${stage}/${RETROBOX_PATH}/${item}"
  done
}

# command STAGE NAME TARGET: /usr/bin/NAME -> /opt/retrobox/TARGET (the tree lives in RETROBOX_PATH, thus absolute)
command_link() {
  ln -s "/opt/retrobox/$3" "$1/usr/bin/$2"
}

# maintainer_script STAGE NAME: DEBIAN/NAME, its text on stdin
maintainer_script() {
  cat >"$1/DEBIAN/$2"
  chmod 0755 "$1/DEBIAN/$2"
}

# control STAGE NAME DEPENDS RECOMMENDS DESCRIPTION...
# RELATIONS has any other field ("Breaks: ...", a line each)
control() {
  local stage="$1" name="$2" depends="$3" recommends="$4"
  shift 4
  {
    printf 'Package: %s\nVersion: %s\nArchitecture: all\n' "${name}" "${VERSION}"
    printf 'Maintainer: RetroboxProject <%s>\nSection: games\nPriority: optional\n' "${HOMEPAGE}"
    printf 'Depends: %s\n' "${depends}"
    [[ -z "${recommends}" ]] || printf 'Recommends: %s\n' "${recommends}"
    [[ -z "${RELATIONS:-}" ]] || printf '%s\n' "${RELATIONS}"
    printf 'Homepage: %s\nDescription: %s\n' "${HOMEPAGE}" "$1"
    shift
    printf ' %s\n' "$@"
  } >"${stage}/DEBIAN/control"
}

build() {
  mkdir -p "${OUT}"
  dpkg-deb --root-owner-group --build "$1" "${OUT}/$2_${VERSION}_all.deb" >/dev/null
  echo "${OUT}/$2_${VERSION}_all.deb"
}

## retrobox-console-settings
stage="$(new_package retrobox-console-settings)"
add "${stage}" bin/retrobox-console-settings bin/retrobox-xdp-dns bin/retrobox-files bin/retrobox-update libexec/retrobox-polkit-rule \
  libexec/retrobox-volume libexec/retrobox-common.sh libexec/retrobox-settings-helper libexec/retrobox-display \
  libexec/retrobox-session-steps libexec/retrobox-lightdm-config libexec/retrobox-console-user \
  libexec/retrobox-mobile-firewall
# the polkit action of retrobox-settings-helper (Debian's keyboard and language, with pkexec)
mkdir -p "${stage}/usr/share/polkit-1/actions"
sed -e "s|@HELPER@|/${RETROBOX_PATH}/libexec/retrobox-settings-helper|" \
  -e "s|@UPDATER@|/${RETROBOX_PATH}/bin/retrobox-update|" \
  -e "s|@MARK@|Installed by the retrobox-console-settings package|" \
  "${ROOT}/share/polkit/org.retroboxproject.console-settings.policy.in" \
  >"${stage}/usr/share/polkit-1/actions/org.retroboxproject.console-settings.policy"
# what polkit lets the retrobox group do with no password, in any session
mkdir -p "${stage}/usr/share/polkit-1/rules.d"
"${ROOT}/libexec/retrobox-polkit-rule" --mark "by the retrobox-console-settings package" --group retrobox \
  >"${stage}/usr/share/polkit-1/rules.d/50-retrobox-console.rules"
# the brightness of a built-in screen, for the video group
install -D -m 0644 "${ROOT}/share/udev/64-retrobox-backlight.rules" "${stage}/usr/lib/udev/rules.d/64-retrobox-backlight.rules"
cp "${ROOT}/README.md" "${stage}/usr/share/doc/retrobox-console-settings/"
# the component's manifest, for retrobox-core (bin/retrobox --components)
mkdir -p "${stage}/usr/share/retrobox/components/console-settings"
sed "s/@VERSION@/${VERSION}/" "${ROOT}/component.ini" \
  >"${stage}/usr/share/retrobox/components/console-settings/component.ini"
command_link "${stage}" retrobox-console-settings bin/retrobox-console-settings
command_link "${stage}" retrobox-xdp-dns bin/retrobox-xdp-dns
command_link "${stage}" retrobox-files bin/retrobox-files
command_link "${stage}" retrobox-polkit-rule libexec/retrobox-polkit-rule
command_link "${stage}" retrobox-update bin/retrobox-update
command_link "${stage}" retrobox-mobile-firewall libexec/retrobox-mobile-firewall
# puts the iptables rules of the phone page's port back at boot (only when open used plain iptables)
mkdir -p "${stage}/usr/lib/systemd/system"
sed "s|@LIBEXEC@|/${RETROBOX_PATH}/libexec|g" "${ROOT}/share/systemd/system/retrobox-mobile-firewall.service.in" \
  >"${stage}/usr/lib/systemd/system/retrobox-mobile-firewall.service"
# /etc/sudoers.d, both conffiles (the administrator may remove them; sudo
# ignores a file that is not 0440): sudo's password prompt showing what is
# typed (an asterisk per character), and no password for the retrobox group's
# updates (retrobox-update)
mkdir -p "${stage}/etc/sudoers.d"
: >"${stage}/DEBIAN/conffiles"
for rule in retrobox-pwfeedback retrobox-nopasswd; do
  install -m 0440 "${ROOT}/share/sudoers.d/${rule}" "${stage}/etc/sudoers.d/${rule}"
  if command -v visudo >/dev/null 2>&1; then
    visudo -cqf "${stage}/etc/sudoers.d/${rule}" || { echo "build-deb: bad sudoers file ${rule}" >&2; exit 1; }
  fi
  printf '/etc/sudoers.d/%s\n' "${rule}" >>"${stage}/DEBIAN/conffiles"
done
# what retrostation is like by default in the sessions (the Home view), a conffile too
install -D -m 0644 "${ROOT}/share/retrostation.cfg" "${stage}/etc/retrobox/retrostation.cfg"
printf '/etc/retrobox/retrostation.cfg\n' >>"${stage}/DEBIAN/conffiles"
# the group that sudoers.d/retrobox-nopasswd and polkit's rule name; its members
# are the people who play on this machine (the session packages put them in:
# libexec/retrobox-console-user)
maintainer_script "${stage}" postinst <<'SCRIPT'
#!/bin/sh
set -e
if [ "$1" = configure ] && ! getent group retrobox >/dev/null 2>&1; then
    addgroup --system retrobox >/dev/null 2>&1 || groupadd --system retrobox
fi
if [ "$1" = configure ] && command -v udevadm >/dev/null 2>&1; then
    udevadm control --reload-rules >/dev/null 2>&1 || true
    udevadm trigger --subsystem-match=backlight --action=add >/dev/null 2>&1 || true
fi
# Retrobox's apt repository: the updates of all its packages come from it
if [ "$1" = configure ]; then
    /opt/retrobox/libexec/retrobox-settings-helper apt-repository releases on || echo "retrobox-console-settings: Retrobox's apt repository was not added" >&2
fi
# the port of EmulationStation's "configure from your phone" page, in the firewall that runs (if one does);
# a failure here never stops the install
if [ "$1" = configure ]; then
    systemctl enable retrobox-mobile-firewall.service >/dev/null 2>&1 || true
    /opt/retrobox/libexec/retrobox-mobile-firewall open || echo "retrobox-console-settings: the firewall was not changed" >&2
fi
SCRIPT
# takes the apt repositories, and that port out of the firewall, when the package goes (the programs are still there in prerm)
maintainer_script "${stage}" prerm <<'SCRIPT'
#!/bin/sh
set -e
if [ "$1" = remove ]; then
    /opt/retrobox/libexec/retrobox-settings-helper apt-repository releases off
    /opt/retrobox/libexec/retrobox-settings-helper apt-repository prereleases off
fi
if [ "$1" = remove ] || [ "$1" = deconfigure ]; then
    systemctl disable retrobox-mobile-firewall.service >/dev/null 2>&1 || true
    /opt/retrobox/libexec/retrobox-mobile-firewall close || echo "retrobox-console-settings: the firewall was not changed" >&2
fi
SCRIPT
# a firewall: the one the machine has, else iptables (apt installs the first alternative when none is there)
# sudo, polkit and what retrobox-update runs are not optional: with a controller in hand there is no way around them
RELATIONS="Breaks: retrobox-system-settings (<< ${VERSION})
Replaces: retrobox-system-settings (<< ${VERSION})" control "${stage}" retrobox-console-settings \
  "bash, systemd, sudo, polkitd, pkexec, ca-certificates, thunar, iptables | ufw | firewalld" \
  "retrobox-core, locales, xkb-data, tzdata, wireplumber | pulseaudio-utils" \
  "Retrobox as the machine's only interface: common part" \
  "What every Retrobox console needs, whichever its session:" \
  "retrobox-console-settings, which sets the system's time zone and keyboard" \
  "layout and the main screen's resolution from EmulationStation's console" \
  "mode, retrobox-xdp-dns, XDP's DNS" \
  "over TLS on and off (its network settings' toggle), retrobox-files, the" \
  "file manager (Thunar) that EmulationStation opens, retrobox-update, the" \
  "system's update with Flatpak's and Retrobox's packages," \
  "retrobox-polkit-rule, the polkit rule that lets the console's user do that," \
  "power off and reboot, and sudo's password prompt showing an asterisk per" \
  "character typed (/etc/sudoers.d/retrobox-pwfeedback). The retrobox group" \
  "updates the system and installs the packages of the emulators without a" \
  "password (polkit, /etc/sudoers.d/retrobox-nopasswd); the session packages put the" \
  "console's user in it."
build "${stage}" retrobox-console-settings

## retrobox-system-settings: the old name, for the machines that have it
stage="$(new_package retrobox-system-settings)"
rmdir "${stage}/${RETROBOX_PATH}" "${stage}/opt"
# (a retrobox-core from before the new name looks for the old command)
ln -s retrobox-console-settings "${stage}/usr/bin/retrobox-system-settings"
control "${stage}" retrobox-system-settings "retrobox-console-settings (= ${VERSION})" "" \
  "transitional package" \
  "Its new name is retrobox-console-settings. It can be removed."
build "${stage}" retrobox-system-settings

## retrobox-session-labwc
stage="$(new_package retrobox-session-labwc)"
add "${stage}" install.sh bin/retrobox-session-labwc libexec/mouse-hide libexec/mouse-show \
  libexec/retrobox-audio-jack libexec/retrobox-session-config share/labwc
mkdir -p "${stage}/usr/share/doc/retrobox-session-labwc/examples"
cp "${ROOT}/share/examples/session-labwc.ini" "${stage}/usr/share/doc/retrobox-session-labwc/examples/"
mkdir -p "${stage}/usr/share/wayland-sessions"
cp "${ROOT}/share/wayland-sessions/retrobox-labwc.desktop" "${stage}/usr/share/wayland-sessions/"
command_link "${stage}" retrobox-session-install install.sh
command_link "${stage}" retrobox-session-labwc bin/retrobox-session-labwc
maintainer_script "${stage}" postinst <<'SCRIPT'
#!/bin/sh
# Sets the session up for the machine: the polkit rule and the settings helper for the user
# from retrobox.ini under /etc/retrobox (else the first normal account), and LightDM with
# retrobox-greeter and autologin. Idempotent. What cannot be set up fails here, so a
# machine never looks configured when it is not.
set -e
if [ "$1" = configure ]; then
    /opt/retrobox/install.sh --machine
    /opt/retrobox/libexec/retrobox-console-user
fi
exit 0
SCRIPT
maintainer_script "${stage}" prerm <<'SCRIPT'
#!/bin/sh
# Takes away the polkit rule. The files in the user's home are the user's: they stay.
set -e
case "$1" in
remove | deconfigure)
    /opt/retrobox/install.sh --uninstall || true
    ;;
esac
exit 0
SCRIPT
maintainer_script "${stage}" postrm <<'SCRIPT'
#!/bin/sh
# LightDM's setup goes with the last Retrobox session.
set -e
case "$1" in
remove | purge)
    /opt/retrobox/libexec/retrobox-lightdm-config remove || true
    ;;
esac
exit 0
SCRIPT
control "${stage}" retrobox-session-labwc \
  "retrobox-console-settings (= ${VERSION}), lightdm, retrobox-greeter, libpam-systemd, labwc, pipewire-pulse, foot | alacritty, dbus-bin" \
  "dbus-user-session, wlr-randr, wlrctl, xwayland, pulseaudio-utils" \
  "Retrobox as the machine's only interface: labwc session" \
  "A labwc (Wayland) session for LightDM (retrobox-labwc). LightDM is set up" \
  "to log in to it by itself at the boot (retrobox-labwc, else" \
  "retrobox-openbox), with retrobox-greeter as the lock screen (a suspend," \
  "Win+L) and as the login after a session ends. The package sets it up by itself, on install and" \
  "upgrade, for the first normal account or the [advanced] labwc_user of" \
  "/etc/retrobox/retrobox.ini."
build "${stage}" retrobox-session-labwc

## retrobox-session-openbox
stage="$(new_package retrobox-session-openbox)"
add "${stage}" bin/retrobox-openbox-session libexec/retrobox-openbox-autostart libexec/retrobox-picom \
  libexec/mouse-hide-x11 libexec/mouse-show-x11 libexec/mouse-cursor-x11 share/openbox
mkdir -p "${stage}/usr/share/xsessions"
cp "${ROOT}/share/xsessions/retrobox-openbox.desktop" "${stage}/usr/share/xsessions/"
command_link "${stage}" retrobox-openbox-session bin/retrobox-openbox-session
# the compositor as a user unit (the machine can stop it and start it again)
mkdir -p "${stage}/usr/lib/systemd/user"
sed "s|@LIBEXEC@|/${RETROBOX_PATH}/libexec|g" "${ROOT}/share/systemd/user/retrobox-picom.service.in" \
  >"${stage}/usr/lib/systemd/user/retrobox-picom.service"
# LightDM with autologin and retrobox-greeter as its greeter, the lock screen and the login
# (the same button three times) after a session ends. Written only if the administrator has no
# file of the same name, and taken away with the last Retrobox session.
maintainer_script "${stage}" postinst <<'SCRIPT'
#!/bin/sh
set -e
if [ "$1" = configure ]; then
    /opt/retrobox/libexec/retrobox-console-user || true
    /opt/retrobox/libexec/retrobox-lightdm-config install ||
        echo "retrobox-session-openbox: LightDM was not set up (see above): see /usr/share/doc/retrobox-greeter" >&2
fi
exit 0
SCRIPT
maintainer_script "${stage}" postrm <<'SCRIPT'
#!/bin/sh
# LightDM's setup goes with the last Retrobox session.
set -e
case "$1" in
remove | purge)
    /opt/retrobox/libexec/retrobox-lightdm-config remove || true
    ;;
esac
exit 0
SCRIPT
control "${stage}" retrobox-session-openbox \
  "retrobox-console-settings (= ${VERSION}), lightdm, retrobox-greeter, openbox, xterm | alacritty, python3, libxfixes3" \
  "picom, pulseaudio-utils, x11-xserver-utils" \
  "Retrobox as the machine's only interface: Openbox session" \
  "An Openbox (X11) session for LightDM (retrobox-openbox), with the picom" \
  "compositor and Retrobox. LightDM is set up to log in to it by itself at the" \
  "boot when retrobox-labwc is not installed, with retrobox-greeter as the lock" \
  "screen (a suspend, Win+L) and as the login after a session ends. A machine" \
  "adds its own steps in /etc/retrobox/session.d and its own rc.xml."
build "${stage}" retrobox-session-openbox
