# retrobox-system-settings

What turns a machine into a [Retrobox](https://github.com/RetroboxProject/retrobox-core) console, with Retrobox as its only interface, in one of two sessions, plus [the machine's settings](#system-settings-console-mode) that EmulationStation changes in console mode:

- the **labwc** session (Wayland) and the **Openbox** session (X11), both for **LightDM**, which logs in by itself at the boot (`retrobox-labwc`, else `retrobox-openbox`); [retrobox-greeter](https://github.com/RetroboxProject/retrobox-greeter) is the machine's lock screen (a suspend, Win+L) and what comes after a session ends (the same button three times). Most of this README is about the labwc one. See [Login and lock screen](#login-and-lock-screen-with-lightdm) and [Openbox session](#openbox-session).
- the **labwc session on a TTY**, for **minimal systems with no display manager** (Debian netinstall, Arch, ...), is the user's own `./install.sh --tty N` ([below](#install)); no package starts labwc by itself any more.

- **Win+Shift+R** restarts the session (it re-reads the system keyboard and language), **Win+Shift+E** exits labwc and ends it, **Win+L** locks the screen (`loginctl lock-session`: LightDM's greeter, or with no LightDM the lock screen drawn in the session itself, `retrobox-greeter --session`).
- The mouse pointer is parked in the bottom-right corner when the session starts (see [Mouse pointer](#mouse-pointer)). The volume keys (5% a press, capped at 100%, no distorted boost; through `retrobox-overlay --volume` when the overlay is installed, which can show the volume, else `wpctl` or `pactl`), **Print** (Retrobox screenshot), **Alt+Tab**, **Alt+F4** and **Win+T** (terminal) work as usual.
- **F1** in EmulationStation opens the file manager, Thunar, in Retrobox's data folder, with the mouse pointer on the screen until it is closed (`bin/retrobox-files`; F1 is not taken from the games: RetroArch opens its menu with it). Its button help shows this shortcut and Win+T in the sessions. The Openbox session has Win+T too (`alacritty`, else `xterm`).

Retrobox ending closes labwc; unless the machine is set to power off, LightDM shows the greeter again.

## Requirements

Installed by you, with your package manager (`./install.sh --check --tty N` tells you which):

| | Debian | Arch |
|---|---|---|
| labwc | `labwc` | `labwc` |
| pipewire-pulse | `pipewire-pulse` | `pipewire-pulse` |
| a terminal | `foot` (or `alacritty`) | `foot` |
| dbus-run-session | `dbus-bin` | `dbus` |
| user bus (recommended) | `dbus-user-session` | `dbus` |
| recommended | `wlr-randr wireplumber xwayland wlrctl pulseaudio-utils thunar` | `wlr-randr wireplumber xorg-xwayland wlrctl libpulse thunar` |

plus `retrobox-core`, systemd and PAM (`libpam-systemd` on Debian). For any TTY but 1, `chvt` (package `kbd`) is needed too.

## Install

On Debian and Ubuntu, with the packages of a [release](../../releases) (or `packaging/build-deb.sh`), which pull what the session needs through apt (LightDM included) and put this tree in `/opt/retrobox` (the retrobox layout). `retrobox-greeter` is not Debian's: it comes from [its own releases](https://github.com/RetroboxProject/retrobox-greeter/releases) (the [installer](https://retroboxproject.github.io) fetches it for you):

```bash
sudo apt install ./retrobox-greeter_*.deb ./retrobox-system-settings_*_all.deb ./retrobox-session-labwc_*_all.deb
```

With a checkout of retrobox-core and no packages, the **component tarball** of a release
(`retrobox-system-settings-<version>-all.tar.gz`, or `packaging/build-tarball.sh`) goes in its
`components/` folder: `bin/retrobox --install-component retrobox-system-settings-*.tar.gz`.
Retrobox then finds `retrobox-system-settings` and `retrobox-update` in it. What needs root and a fixed
place (the polkit action, `sudoers.d`, `/etc/retrobox/retrostation.cfg`, the sessions) only comes with the packages.
[`component.ini`](component.ini) is how retrobox-core sees this tree (what it needs and provides); the
packages install it in `/usr/share/retrobox/components/system-settings/`.

Every push to `main` publishes a rolling **continuous** pre-release, versioned `X.Y.Z.<UTC timestamp>` (above the last release, below the next one), so each build installs over the previous one. To follow it on a device: `sudo retrobox-update --allow-prereleases`. Real releases are published by hand: run the *build* workflow with a tag (`vX.Y[.Z]`).

| Package | What it has |
|---|---|
| `retrobox-system-settings` | what every console needs: `retrobox-system-settings`, `retrobox-polkit-rule`, the volume keys' `retrobox-volume`, `retrobox-lightdm-config` |
| `retrobox-session-labwc` | the labwc session, `/usr/share/wayland-sessions/retrobox-labwc.desktop`; depends on `lightdm` and `retrobox-greeter`; it sets itself up on install (below) |
| `retrobox-session-openbox` | the Openbox session, `/usr/share/xsessions/retrobox-openbox.desktop`; depends on `lightdm` and `retrobox-greeter` |

### The package sets the session up by itself

Installing `retrobox-session-labwc` is enough: its `postinst` runs `install.sh --machine` (as root, with no password to ask), on every install, upgrade and `dpkg-reconfigure`. It writes the polkit rule and the settings helper and puts in the `retrobox` group (while it has nobody: [no passwords](#update)) **the normal account with the lowest uid**, which is the one retrobox-greeter logs in, or the one the machine's own word says (`/etc/retrobox/retrobox.ini` or a drop-in of `/etc/retrobox/retrobox.ini.d/`; an example is in `share/examples/session-labwc.ini` and, installed, in `/usr/share/doc/retrobox-session-labwc/examples/`), and sets LightDM up ([below](#login-and-lock-screen-with-lightdm)):

```ini
[advanced]
labwc_user = neon          # the user who plays: must exist, with a home, and not be root (else the normal account with the lowest uid)
labwc_on_quit = poweroff   # what a normal quit of Retrobox does: poweroff or shell (else poweroff)
```

- **Idempotent.** The same machine gives the same result: a rule or a file that is already right is not rewritten.
- **Root writes `/etc`, and only `/etc`.** Nothing is written in the home of the user. labwc's config is rendered into `$XDG_RUNTIME_DIR/retrobox-session-labwc` every time the session starts. What happens when Retrobox quits is `labwc_on_quit`, read at every start.
- **Nobody to set up for** (no `labwc_user` and no normal account yet): it says so and does nothing; set `labwc_user` and reconfigure. A user that is wrong (no such user, root) fails the `configure` before anything is written.
- **An earlier version's service** (`retrobox-session-labwc.service` on a TTY, `labwc_start`, `labwc_tty` and the debconf question) is gone: the service is taken away by its mark, and those keys mean nothing now.
- **Removal.** `apt remove` takes away the polkit rule, only if this installer wrote it, and LightDM's setup with the last Retrobox session; the home of the user stays.

`sudo tests/root-mode-test.sh` checks all of it with a throwaway user.

### The session on a TTY, with no display manager

For a minimal system with no LightDM, nothing but the user's own installer sets labwc up on a TTY. It checks what the system must already have (`./install.sh --check --tty N`) and sets up your home plus one systemd service and one polkit rule through `sudo`:

```bash
git clone https://github.com/RetroboxProject/retrobox-system-settings && cd retrobox-system-settings
./install.sh --tty 1        # --check --tty 1 only checks; --force installs even if a check fails
systemctl stop retrobox-session-labwc      # the TTY gets its login prompt back; start / restart likewise (ssh too)
```

### What the installer sets up

The installer needs root for two files only (it asks for your password through `sudo`; `--no-system` skips both): `/etc/systemd/system/retrobox-session-labwc.service`, enabled at boot, and the polkit rule below (`--no-polkit` skips just the rule). The service takes the gaming TTY over from its getty (`Conflicts=getty@ttyN`), logs your user in through PAM (a real logind session, which labwc needs), switches to that VT (`chvt N`) and runs the session from a login shell, so your `PATH` is the one of your profile. When it ends, however it ends, the getty comes back. `./install.sh --check` prints the unit it would write.

Everything lands in your home:

- `~/.local/share/retrobox-session-labwc`: a copy of this tree (the checkout can go) and `retrobox-session-labwc` linked in `~/.local/bin`
- `~/.config/retrobox/session-labwc`: labwc's config for the session (`labwc -C`: its keys, and every new window brought to the front with the focus, so that a game or Kodi opened right after the overlay's install screen never ends up under EmulationStation), with the rest of Retrobox's configuration (it was `~/.config/retrobox-session-labwc`: `install.sh` moves it); your `~/.config/labwc` is never touched
- `~/.config/retrobox/retrobox.ini.d/50-labwc.ini`: `[advanced] labwc_tty`, and `[core] system_settings` (see [System settings](#system-settings-console-mode)); Retrobox's console mode is enabled by the session scripts, which pass `--console` to retrobox — it is not a config key

**The TTY is fixed once installed.** To change it: `~/.local/share/retrobox-session-labwc/install.sh --uninstall`, then install again. Running the installer again with the same TTY just updates.

`--uninstall` removes all of the above and the system part (service and rule). A session that is still running keeps running until `systemctl stop retrobox-session-labwc` or a reboot. An install of the previous version (login hook plus autologin drop-in) is migrated by simply running the installer again.

## Keyboard

The session always uses the system's keyboard: `/etc/default/keyboard` (Debian's `keyboard-configuration`), else `localectl`'s X11 keymap, read every time the session starts. Nothing is copied into labwc's config. To change it on Debian:

```bash
sudo dpkg-reconfigure keyboard-configuration
```

then press **Win+Shift+R** (or `systemctl restart retrobox-session-labwc`).

## System settings (console mode)

In console mode (`--console`, which the session scripts always pass), EmulationStation is the machine's only screen — it cannot be quit, its *Quit* menu offers restart, suspend and shut down — so its *System settings* offer the machine's **time zone**, **keyboard layout and variant**, **language** and, in *Display settings*, the **main screen and its resolution** ([below](#resolution)), as batocera's do. Retrobox doesn't set those itself: it runs `bin/retrobox-system-settings`, which `install.sh` links in `~/.local/bin` and points `[core] system_settings` at (the package also puts it in `/usr/bin`, where Retrobox finds it too):

```
retrobox-system-settings timezone get | set ZONE
retrobox-system-settings clock get | auto on|off | set DATE TIME
retrobox-system-settings keyboard get | list-layouts | list-variants LAYOUT | set LAYOUT [VARIANT]
retrobox-system-settings locale get | list | set LANGUAGE
retrobox-system-settings display available | outputs | modes [OUTPUT] | get | set OUTPUT MODE | pending | confirm | revert | restart
retrobox-system-settings update available | pending | run [--allow-prereleases]
```

They are the system's own settings, set with systemd's `timedatectl` and `localectl`, so they end up where the distribution keeps them (`/etc/localtime`; `/etc/default/keyboard` on Debian, which the session reads, and which also sets the text console; `/etc/default/locale` or `/etc/locale.conf`) and are read back from there. The layouts and variants are XKB's (`/usr/share/X11/xkb/rules/evdev.lst`); a new layout keeps the model and options the system had. Debian doesn't let `localed` set the keyboard nor the language (its D-Bus policy, `systemd-localed-read-only.conf`, rejects `SetX11Keyboard` and `SetLocale`), so where there is a `/etc/default/keyboard` or a `/etc/default/locale` the program runs `libexec/retrobox-settings-helper` as root with `pkexec` instead: it only changes `XKBLAYOUT` and `XKBVARIANT` there, to a layout and variant XKB lists, or `LANG`, to a UTF-8 locale the system has. It has its own polkit action, `org.retroboxproject.system-settings.set`, which names a root-owned copy of it: the package's, or the one `install.sh` puts in `/usr/local/libexec/retrobox-system-settings/` (with the action in `/usr/share/polkit-1/actions/`; `--uninstall` removes both). It needs `pkexec` (`apt install pkexec`). A language is a locale's language and territory (`es_ES`), set as `LANG`; `locale list` prints the UTF-8 ones the system has, and `locale set` generates the others first, as `dpkg-reconfigure locales` does: the helper adds the line to `/etc/locale.gen` and runs `locale-gen --keep-existing` (Debian's package `locales`), which takes a while and says what it does. EmulationStation offers all the languages it has a translation for, and shows that in its task screen. A new time zone applies at once; a new keyboard layout or language when the session starts again, which EmulationStation offers. `clock` is the date and the time: `get` says whether they come from the internet (`auto`) or not (`manual`, or `fixed` when the system has no NTP service to take them from), and they can only be `set` in the last two cases. No password is asked: the polkit rule below lets your user do these things. When it can't (no systemd, no rule), EmulationStation shows why.

### Configure from your phone (firewall)

EmulationStation (retrostation) has *System settings > Configure from your phone*: a QR code that opens, in a phone on the same network, a small page (`https://<the machine's address>:28087/index.html`) to set what is hard to type with a controller (RetroAchievements' login, the scrapers' keys). Retrostation serves that page **only while the QR screen is open**, so with nothing listening the port is closed whatever the firewall says. This package's part is to keep the firewall out of the phone's way, `libexec/retrobox-mobile-firewall` (linked as `retrobox-mobile-firewall`, run as root):

```
retrobox-mobile-firewall open | close | status | restore
```

The package depends on a firewall: `iptables | ufw | firewalld` (the one the machine already has; if there is none, `iptables` is installed, the dependency every system ends up with, Fedora included: `install.sh` requires one of the three too). `ufw` and `firewalld` can both be installed on Debian, but **running them at the same time is disruptive** (each one rewrites the rules of the other, and the result is lost rules, errors or an open port that is not the one you asked for): run one only. This tool never mixes them: it uses **one** firewall, the one that is running (firewalld or ufw); if both are anyway, the one the system ships (firewalld on Fedora, ufw on Debian and Ubuntu), and it will not fix that situation for you. With neither, **plain iptables** if it filters the input (a `DROP`/`REJECT` policy or rule): its rules go in a chain of their own, `RETROBOX-MOBILE`, reached by one jump from `INPUT` for the port, and `close` removes the jump, the rules and the chain; as iptables keeps nothing over a reboot, the package's `retrobox-mobile-firewall.service` runs `retrobox-mobile-firewall restore` at boot (only if `open` used iptables; with the tarball, run `restore` from your own boot script, or save the rules with your system's own tool). With no firewall at all it does nothing and installs nothing. `open` allows TCP port 28087 from the private networks only (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`: three rules; firewalld also in its running configuration, with no reload) and records the firewall it used in `/var/lib/retrobox/mobile-config-firewall`; `close` removes exactly those rules from that firewall and the record, so it is fully undone, and neither does anything twice. The package runs `open` when it is installed and `close` when it is removed (`prerm`); the tarball does not, so there it is `sudo retrobox-mobile-firewall open` by hand. The component announces the `mobile-config` capability, which is what retrostation looks for before offering the entry. `tests/mobile-firewall-test.sh` runs it against fake `firewall-cmd`, `ufw` and `iptables`.

### XDP DNS (DNS over TLS)

The *Network settings* also offer **XDP DNS** as a toggle (retrostation), the frontend of `bin/retrobox-xdp-dns`, linked and packaged like the program above:

```
retrobox-xdp-dns on | off | status
```

`on` writes systemd-resolved's drop-in `/etc/systemd/resolved.conf.d/26-putotebas.conf` — XDP's servers `85.208.114.51` and `2a0e:97c0:c40::51` (`dns.xdp.es`), `DNSOverTLS=yes`, `DNSSEC=allow-downgrade` — and restarts `systemd-resolved`; `off` removes the file and restarts it; `status` prints `on` or `off` (the file is there or not), which is what EmulationStation shows (no `retrobox-xdp-dns` on the machine, no toggle). The root part goes through `pkexec` and `retrobox-settings-helper` (the same polkit action, so the console's user needs no password), and the file's content is fixed in the helper: nothing of the caller's gets into it. NetworkManager is left alone and the two coexist: it keeps managing the links and handing their DHCP DNS to resolved per link; the drop-in only adds the global servers, so `off` puts everything back exactly as it was. `status` warns when `systemd-resolved` isn't running or `/etc/resolv.conf` isn't its stub (`127.0.0.53`), where the drop-in would change nothing.

## System update

`retrobox-update` updates a Debian that runs Retrobox as its only interface, in one go: `apt-get update` and `dist-upgrade` (configuration files changed by hand are kept), then Retrobox's own packages, then `flatpak update` (the apps of the system and the ones of the user who runs it), then `apt-get autoremove --purge` and `apt-get clean`. Retrobox has no apt repository yet, so its packages come from the GitHub releases of the repositories in `share/releases.d/retrobox.list` (retrobox-core, this one, retrobox-mangohud, retrostation, retrobox-overlay) and in the lists each component's package installs in `/usr/share/retrobox/releases.d/` (`50-retrobox-overlay.list`, `60-retrobox-greeter.list`...), so a component brings its own repository: the newest release of each (a repository in several lists is read once, where it first appears: the shipped lists first, then the others, by name), and from it the `.deb` files of the packages that are installed and older, checked against the release's `SHA256SUMS`. A list of the same name in `/etc/retrobox/releases.d/` replaces the shipped one, and other lists there add repositories; after a repository, a list can name packages to install when they are not (`REPO PACKAGE...`); the shipped list does so with `retrostation`, so a console that still has `retrobox-emulationstation` is moved to it (the new package replaces the old one). `--allow-prereleases` takes pre-releases too, `--no-apt` only does Retrobox's packages (no apt upgrade, no Flatpak), and `--download-only DIR` only downloads and checks them. `--pending` changes nothing: it prints how many packages of the system would be updated and the channel they come from, as `sources.list` names it (`Debian trixie 12`), and the ones of Flatpak (`Flatpak flathub 3`), which is what EmulationStation tells about at its start. Sleep and shutdown are held off while it runs.

A machine without this package is an ordinary computer, updated the ordinary way: there, retrobox-core's `retrobox --update` only brings Retrobox's own packages, and does nothing in a session of this one.

EmulationStation offers it when `retrobox-system-settings update available` says it can (`retrobox-update` installed, `pkexec`, apt), and shows what `retrobox-system-settings update run` prints in its task screen: that runs the machine's own updater when it has one (nx-debian's `nxd-update`, which runs this one too), else `retrobox-update`, as root through `pkexec`, under its own polkit action (`org.retroboxproject.system-settings.update`, which names the package's `/opt/retrobox/bin/retrobox-update` or `install.sh`'s copy in `/usr/local/libexec/retrobox-system-settings/`), granted by the polkit rule of the package to the `retrobox` group (`/usr/share/polkit-1/rules.d/50-retrobox-console.rules`). In a terminal, `retrobox-update` does the same: it runs itself through `pkexec`. On a console, sudo asks no password for it either: the `retrobox` group's members are in `/etc/sudoers.d/retrobox-nopasswd`, which allows exactly `retrobox-update` (never with `--download-only`, which writes wherever it is told) and `retrobox-apt`. `retrobox-apt` is the one `apt-get` that retrobox-core's installers use for an emulator's build dependencies: only `update` and `install [-y] [-s]` with plain package names (no paths, no `NAME/RELEASE`, no other options), so it can install what the distribution's repositories offer but nothing else as root. The session packages put the console's user in the group when it is empty (`libexec/retrobox-console-user`; sudo sees it from the next login); for anybody else, `sudo usermod -aG retrobox USER`. Remove the file to get the password prompt back. GitHub is read without a token, as the installers do (60 anonymous requests an hour per address, one per repository).

### sudo's password prompt

The `retrobox-system-settings` package also makes sudo show an asterisk for each character typed at its password prompt (`Defaults pwfeedback`, in `/etc/sudoers.d/retrobox-pwfeedback`): what an emulator's installer asks in the overlay's task screen (its build dependencies) is typed with a controller or an on-screen keyboard, where nothing on the screen would otherwise say it was taken. It is a configuration file of the package: remove it, or change it, and an upgrade keeps it so.

## Login and lock screen with LightDM

Both sessions depend on `lightdm` and [retrobox-greeter](https://github.com/RetroboxProject/retrobox-greeter), and their packages set LightDM up with `libexec/retrobox-lightdm-config` (as root, from their `postinst`, idempotent): `/etc/lightdm/lightdm.conf.d/60-retrobox-session.conf` says `greeter-session=retrobox-greeter`, its PAM service (no password) and LightDM's own **autologin**, which it does only when it starts. So the machine boots straight into the session, a session that ends goes to the greeter (the same button three times logs in again), and:

- **suspend** (EmulationStation's menu, the power key, `systemctl suspend`): retrobox-power-manager holds a logind delay inhibitor, puts the lock screen up (LightDM's greeter on its own VT, labwc or Openbox left alone behind it) and lets the suspend go on; the resume shows it;
- **Win+L** (both sessions' `rc.xml`): `loginctl lock-session`, which the power manager answers the same way;
- **idle** (`idle_lock` in `/etc/retrobox/greeter.ini`, 5 minutes) too, never while a game runs.

Both the autologin and the greeter log in the first normal account (the lowest uid from 1000; the autologin, `labwc_user` of `/etc/retrobox/retrobox.ini` before it) and start the session `retrobox-labwc` if it is installed, else `retrobox-openbox`. With no account yet when the package is installed there is no autologin: the greeter is the login. To choose by hand (several accounts, say), put it in `/etc/retrobox/greeter.ini` or in a drop-in of `/etc/retrobox/greeter.ini.d/` (read after it, in name order), then run `sudo /opt/retrobox/libexec/retrobox-lightdm-config install`:

```ini
# /etc/retrobox/greeter.ini.d/70-machine.ini
[greeter]
user = neon
session = retrobox-labwc
```

What the setup will not do: overwrite a `60-retrobox-session.conf` that it did not write (yours stays, with a warning), restart LightDM (it reads its configuration when it starts: the next boot), or leave LightDM alone when it is not the machine's display manager (it says so: `sudo dpkg-reconfigure lightdm`). `retrobox-lightdm-config remove` (the packages' `postrm`) takes the file away only when no Retrobox session is left. To boot to the greeter instead, put your own `70-no-autologin.conf` in `/etc/lightdm/lightdm.conf.d/` (a later file wins), with `[Seat:*]` and an empty `autologin-user=`.

**Starting the session over** (what EmulationStation's settings that need it ask, such as a new language) is `systemctl restart lightdm`, which the polkit rule lets the console's user do with no password, and which logs in again by itself.

The labwc session runs `retrobox-session-labwc --display-manager`: no gaming TTY to check, and labwc's config is rendered into `$XDG_RUNTIME_DIR/retrobox-session-labwc` at every start. The keyboard, the restart (Win+Shift+R), the session steps and the log (`~/.local/state/retrobox/logs/labwc-session.log`) are as described elsewhere here. When the session ends LightDM shows the greeter: keep `labwc_on_quit = poweroff` so that quitting Retrobox powers off.

`sudo tests/lightdm-config-test.sh` checks the setup in throwaway folders.

## The machine's environment and first step

Some machines need something of the labwc session before anything is drawn. Both ways of starting the session (the service and a display manager) take it from `/etc/retrobox`:

- `labwc/environment`, for the DRM devices wlroots must scan out and render on and the GPU the games use: `KEY=VALUE` lines, as labwc's own `environment` file (no quotes, no expansion; `#` starts a comment line), exported by `retrobox-session-labwc` before it starts labwc and Retrobox, so both get them. A line that is not `KEY=VALUE` is skipped and logged.
- a step in `session.d`, for a panel mounted sideways (`wlr-randr --output DSI-1 --transform 90`) or an interface that needs a scale. They run at every start, once labwc is up. An output that goes off and on loses both, so `retrobox-display` writes down how each one is (`~/.config/retrobox/display.turns`) before it changes the screen, and gives it back with the output.

nx-debian's mainline images set both for the Switch.

## retrostation in the sessions

`/etc/retrobox/retrostation.cfg` says what [retrostation](https://github.com/RetroboxProject/retrostation) is like by default when it is the machine's only interface: it is read in the two sessions alone (`RETROBOX_SESSION`), before the user's `es_settings.cfg`, which has the same format and goes before it. The file of the package turns the Home view on (`HomeViewByDefault`), which on a desktop is off until it is chosen in the developer options. It is a configuration file of the package: change it, and an upgrade keeps it so.

## Openbox session

For a machine with LightDM and no labwc: install `retrobox-session-openbox`. It pulls in `retrobox-greeter` and LightDM and sets LightDM up like the labwc one ([above](#login-and-lock-screen-with-lightdm)); `retrobox-openbox` is the session it logs in to when `retrobox-labwc` is not installed (with another display manager, choose the session `retrobox-openbox` in it by hand). `retrobox-openbox-session` then:

1. runs the [session's steps](#session-steps).
2. starts Openbox with the first of `~/.config/retrobox/openbox/rc.xml`, `/etc/retrobox/openbox/rc.xml` and this tree's `share/openbox/rc.xml`, which takes the volume keys (`retrobox-volume`), Win+L (`loginctl lock-session`) and the power key (left to logind) so that EmulationStation never sees them, and opens every window fullscreen and without borders, as Batocera does (only normal windows: dialogs, menus and splash screens keep their size; the overlay's windows are not managed by Openbox).
3. once Openbox is up, hides the mouse cursor (the scripts `mouse-hide-x11` and `mouse-show-x11` in `libexec/` hide and show it, through `mouse-cursor-x11`), then starts the picom compositor (vsync, the overlay's translucency; no config file, so no shadows nor fades) and Retrobox. picom is `libexec/retrobox-picom`, run as the user unit `retrobox-picom.service` (the session hands `DISPLAY` and `XAUTHORITY` to the user manager and restarts it) so that a machine can stop it and start it again, around a suspend for instance; with no unit or no user manager, it runs in the background from the session (`retrobox-picom --daemon`). picom's backend is `[openbox] compositor` in `retrobox.ini`: `glx` (the default), `xrender`, `egl`, or `none` for no compositor; `[openbox] unredirect = yes` adds `--unredir-if-possible`, so a fullscreen game with nothing over it skips the compositor (less work per frame on a weak GPU; its own vsync is then what keeps it from tearing), and picom composites again when the overlay opens. If Retrobox ends, Openbox stays up. Missing `unclutter-xfixes` is reported and left alone: the console runs with the cursor visible.

Its log is `~/.local/state/retrobox/logs/openbox-session.log`. The polkit rule (power off, reboot, time zone, keyboard, language, the settings helper and the system update) is the package's, for the `retrobox` group; `retrobox-polkit-rule USER` prints the same one for a user. Retrobox finds `retrobox-system-settings` in `/usr/bin`.

## Session steps

Both sessions run `libexec/retrobox-session-steps` at every start (labwc from its autostart, once the compositor is up; Openbox before the window manager): the executables of these folders, in the order of their names, with `RETROBOX_SESSION` set to `labwc` or `openbox` (retrobox itself, and so EmulationStation, gets the same variable: its Home mode, which keeps the frontend open behind a game, is only offered in these two sessions, where a window can be brought to the front):

1. each component's steps (`[session] steps` of its `component.ini`; retrobox-greeter's power manager, for instance): the components installed from their tarball in retrobox-core's `components/` first, then the packages' (`/usr/share/retrobox/components/`), the first one of each name;
2. `/etc/retrobox/session.d/`: the machine's (nx-debian puts EmulationStation's defaults for the Switch there);
3. `~/.config/retrobox/session.d/`: the user's.

A step replaces the one of the same name of a folder above it, and one that is not an executable file (a link to `/dev/null`) takes it away. A failing one is logged and skipped. `retrobox-session-steps --list labwc` prints them in order.

## Mouse pointer

Two small standalone scripts in `libexec/` (they need only `wlrctl`, and `wlr-randr` for the second), meant to be run by labwc's autostart and by hooks of Retrobox or anything else in the session; copy them wherever you need them:

- `mouse-hide`: parks the pointer in the bottom-right corner. labwc's autostart runs it when the session starts.
- `mouse-show`: puts the pointer in the centre of the screen.

`wlrctl` can only move the pointer relatively, so `mouse-hide` sends it far past the corner (the compositor stops it at the edge) and `mouse-show` goes to the top-left corner and then back half the size of the screen, which it reads from `wlr-randr`.

For the Openbox session (X11), `mouse-hide-x11` and `mouse-show-x11` do the same, through `mouse-cursor-x11` (python3 and libXfixes, which every X session has; copy the three together). The X server hides the cursor, with XFixes, for as long as the client that asked stays connected, whatever the pointer does, so a tap on a touchscreen or a mouse that moves does not bring it back: `hide` leaves a small process holding that, `show` ends it, and the cursor is back. unclutter, which this replaces, shows the cursor again on every motion and, after a tap on the touchscreen, for its timeout. `mouse-cursor-x11 status` says which it is; the session hides it at start.

## Headphones

`libexec/retrobox-audio-jack` (started by the session) keeps the audio card on its **analog duplex** profile while headphones are plugged into the jack and on **HDMI** while they are not (analog if there is no HDMI profile available). PipeWire reports the jack but keeps the analog profile available without headphones, so it never leaves it by itself. It reacts to the card events of the audio server (`pactl subscribe`) and needs `pactl`. It only acts when what it wants changes (headphones plugged or unplugged, an HDMI profile becoming available, the session starting): a profile chosen by hand meanwhile, such as from the overlay's audio page or pavucontrol, is left alone until the next change. Other profile names (`pactl list cards` shows them) go in `~/.config/retrobox/session-labwc/environment`:

```
RETROBOX_AUDIO_HEADPHONES_PROFILE=output:analog-stereo+input:analog-stereo
RETROBOX_AUDIO_HDMI_PROFILE=output:hdmi-stereo
```

## Resolution

In console mode, EmulationStation's *System settings* offer **VIDEO OUTPUT** (the main screen) and **VIDEO MODE** (its resolution and refresh rate), as batocera's do, in both sessions: the labwc one (`wlr-randr`) and the Openbox one (`xrandr`). They are the front end of `retrobox-system-settings display`, which runs `libexec/retrobox-display`:

```
retrobox-system-settings display available            exit 0 if this session's outputs can be read and set
retrobox-system-settings display outputs              the connected outputs: "<name> <description>"
retrobox-system-settings display modes [OUTPUT]       its modes: "<WxH@Hz> <description>" (no OUTPUT or auto: the one in use)
retrobox-system-settings display get                  the choice: "<output> <mode>", auto for either
retrobox-system-settings display set OUTPUT MODE      puts a new one on screen, on trial (either may be auto); refuses an output or mode that isn't there
retrobox-system-settings display pending              exit 0 if the choice on screen waits for an answer; prints it
retrobox-system-settings display confirm              keeps it
retrobox-system-settings display revert               goes back to the kept one
retrobox-system-settings display restart              starts the session over
```

**The change is live**: the choice goes to the running session as soon as the menu is left, and EmulationStation's window follows the screen. Openbox resizes its full-screen windows by itself; labwc does it with the maximized ones, so its `rc.xml` maximizes EmulationStation's (a machine with an `rc.xml` of its own needs that rule too). What is left on `auto` goes back to how the session started: `retrobox-display start` writes it down in `$XDG_RUNTIME_DIR/retrobox-display.own` before it applies anything.

**A new choice is only kept once it is confirmed**, since a screen can take a mode it lists and still show nothing. EmulationStation asks whether to keep it; with no answer in 30 seconds (`RETROBOX_DISPLAY_TRIAL_SECS`), the one kept before comes back by itself. A choice still waiting when the session starts again (the machine was restarted, the session died) is dropped as well, so no choice can leave the machine without a picture. No root and no password.

`display restart` is for what is only read when the session starts, such as the language. The restart is the session's own: in labwc `retrobox-session-labwc --restart` (labwc ends and the session script starts it again; `[advanced] labwc_on_quit` plays no part); under LightDM (Openbox, or labwc with a display manager) `systemctl restart lightdm`, which the polkit rule lets the console's user do with no password, and which logs in again by itself.

- The kept choice is `output=` and `mode=` in `~/.config/retrobox/display.conf`, written by `display confirm` and by nothing else (a hand-written file works too). `display set` writes `display.conf.trying`, which is there while it waits for an answer. A saved output that isn't connected any more (an unplugged screen) is skipped with a note in the session log, and so is a mode its output doesn't offer (another monitor): the session's own pick and mode are used instead, and the choice stays in the file for when the screen is back.
- A mode is `WxH@Hz`: the refresh rate as `wlr-randr` or `xrandr` print it (`1920x1080@59.940002`, `1920x1080@60.00`), biggest first. Interlaced X11 modes are not offered.
- Both sessions apply it with `retrobox-display start` before anything is drawn: labwc's autostart, and `retrobox-openbox-autostart` for Openbox. It first applies the kernel command line's `video=` mode (labwc only, below), then the kept choice.
- Exit status of `retrobox-display apply`: 0 applied, 3 nothing was chosen, 1 failed. `start` (what the session scripts run) reports a failure in the session log and the session goes on.

Without a `display.conf`, no screen is chosen for you and the resolution is whatever the kernel command line forces, if anything. To limit it to 1280x720 at 60 Hz, add `video=CONNECTOR:1280x720@60` to `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub` (`sudo update-grub`, reboot); connector names are in `/sys/class/drm/card*-*/status` (e.g. `HDMI-A-2`). `retrobox-display start` applies that mode to the output it names (labwc starts every output on its preferred one). Without a `video=`, the screen's preferred mode is used. What EmulationStation saves overrides this.

## Configuration

The screen and resolution are chosen in EmulationStation ([Resolution](#resolution)); there is nothing to set here for them.

When Retrobox quits normally (exit status 0) the machine powers off; a crash, Win+Shift+E or a restart never do. That is the default of `./install.sh`; `--on-quit shell` just ends the service instead, so the TTY shows its login prompt (the choice lives in `~/.config/retrobox/session-labwc/on_quit`, and a re-run keeps it unless you give the option again).

`systemctl poweroff` and `reboot` (also the ones EmulationStation sends) need polkit to allow them. The installer writes `/etc/polkit-1/rules.d/50-retrobox-console.rules`, which lets your user power off and reboot from any session, start, stop and restart `retrobox-session-labwc.service`, and set the system's time zone, keyboard layout and language (on Debian, through `retrobox-settings-helper`) ([System settings](#system-settings-console-mode)) without a password (`--no-polkit` skips it, and then those need `sudo`; `--uninstall` removes it; it needs `polkitd` installed). If a reboot is already in progress when Retrobox exits, the power off does not replace it.

**D-Bus.** The session uses your user bus (`$XDG_RUNTIME_DIR/bus`, run by systemd's user manager), so portals, pipewire and wireplumber are one set shared with everything else you run, and the compositor's environment (`WAYLAND_DISPLAY`, ...) is handed to that bus while the session lasts. Without a user bus (no `dbus-user-session` on Debian) it falls back to a private one with `dbus-run-session`; `RETROBOX_LABWC_PRIVATE_BUS=1` forces that fallback.

The session log is `~/.local/state/retrobox/logs/labwc-session.log`; the service's own messages are in `journalctl -u retrobox-session-labwc`.

## Layout

```
install.sh    the installer: --check, install, --uninstall
bin/          retrobox-session-labwc, retrobox-openbox-session, retrobox-system-settings, retrobox-xdp-dns, retrobox-files
libexec/      display switcher, retrobox-display (main screen and mode), audio jack, mouse-hide, mouse-show, mouse-hide-x11, mouse-show-x11, mouse-cursor-x11,
              retrobox-common.sh (settings, keyboard), retrobox-openbox-autostart, retrobox-session-steps,
              retrobox-polkit-rule, retrobox-console-user, retrobox-settings-helper, retrobox-volume, retrobox-mobile-firewall
share/        labwc config templates, Openbox's rc.xml, the xsession entry, the polkit action, retrostation's defaults in the sessions
              and the udev rule of the built-in screen's brightness
tests/        smoke-test.sh (stand-in commands, throwaway HOME), display-test.sh (wlr-randr and xrandr stand-ins)
packaging/    build-deb.sh (the three packages), build-tarball.sh (the component tarball); .github/workflows/build.yml publishes them
component.ini the component's manifest, for retrobox-core
```

The packages put the tree in `/opt/retrobox` (like retrobox-core). What must
stay in /usr stays there: the `/usr/bin/` symlinks to `/opt/retrobox`, the xsession
entry (`/usr/share/xsessions`), the polkit action
(`/usr/share/polkit-1/actions`) and the docs (`/usr/share/doc`). Machine configuration
(session.d steps, the machine's rc.xml) lives in `/etc/retrobox` and is not
shipped: it belongs to the machine, not to the package.

## License

GPLv2, like retrobox-core. See [LICENSE](LICENSE).
