# retrobox-system-settings

What turns a machine into a [Retrobox](https://github.com/RetroboxProject/retrobox-core) console, with Retrobox as its only interface, in one of two sessions, plus [the machine's settings](#system-settings-console-mode) that EmulationStation changes in console mode:

- the **labwc** session (Wayland), for **minimal systems** (Debian netinstall, Arch, ...): the machine boots on a TTY, where a systemd service starts [labwc](https://labwc.github.io) and Retrobox runs inside it. No desktop, no display manager, no autologin. Most of this README is about it.
- the **Openbox** session (X11), for a **display manager** that logs the console's user into it, as nx-debian's image does with lightdm: see [Openbox session](#openbox-session). It used to be *retrobox-labwc*; running `install.sh` again moves an install of it to the new names (`retrobox-session-labwc.service`, `~/.local/share/retrobox-session-labwc`, `~/.config/retrobox/session-labwc`, the polkit rule `50-retrobox-console.rules`), keeping its TTY and on-quit choice; a session still running goes on until the next boot.

It is a single installer: it installs no packages, it checks what the system must already have and sets up the rest (your home, plus one service and one polkit rule through `sudo`).

The session is an ordinary service, so you can manage it from anywhere, ssh included:

```bash
systemctl stop retrobox-session-labwc      # bare system: the TTY gets its login prompt back
systemctl start retrobox-session-labwc     # the gaming session again
systemctl restart retrobox-session-labwc   # start over (e.g. after a keyboard change)
```

- **Win+Shift+R** restarts the session (it re-reads the system keyboard), **Win+Shift+E** exits labwc and ends it.
- The mouse pointer is parked in the bottom-right corner when the session starts (see [Mouse pointer](#mouse-pointer)). The volume keys (5% a press, capped at 100%, no distorted boost; through `retrobox-overlay --volume` when the overlay is installed, which can show the volume, else `wpctl` or `pactl`), **Print** (Retrobox screenshot), **Alt+Tab**, **Alt+F4** and **Win+T** (terminal) work as usual.

Retrobox ending closes labwc; unless the machine is set to power off, the service ends and the TTY shows its login prompt.

## Requirements

Installed by you, with your package manager (`./install.sh --check --tty N` tells you which):

| | Debian | Arch |
|---|---|---|
| labwc | `labwc` | `labwc` |
| pipewire-pulse | `pipewire-pulse` | `pipewire-pulse` |
| a terminal | `foot` (or `alacritty`) | `foot` |
| dbus-run-session | `dbus-bin` | `dbus` |
| user bus (recommended) | `dbus-user-session` | `dbus` |
| recommended | `wlr-randr wireplumber xwayland wlrctl pulseaudio-utils` | `wlr-randr wireplumber xorg-xwayland wlrctl libpulse` |

plus `retrobox-core`, systemd and PAM (`libpam-systemd` on Debian). For any TTY but 1, `chvt` (package `kbd`) is needed too.

## Install

```bash
git clone https://github.com/RetroboxProject/retrobox-system-settings && cd retrobox-system-settings
./install.sh --tty 1        # --check --tty 1 only checks; --force installs even if a check fails
```

Or, on Debian, with the packages of a [release](../../releases) (or `packaging/build-deb.sh`), which pull what the session needs through apt and put this tree in `/opt/retrobox` (the retrobox layout). The labwc package sets the session up by itself, for the user with uid 1000 on tty8 unless the machine's `retrobox.ini` says otherwise ([below](#the-package-sets-the-session-up-by-itself)):

```bash
sudo apt install ./retrobox-system-settings_*_all.deb ./retrobox-session-labwc_*_all.deb
```

With a checkout of retrobox-core and no packages, the **component tarball** of a release
(`retrobox-system-settings-<version>-all.tar.gz`, or `packaging/build-tarball.sh`) goes in its
`components/` folder: `bin/retrobox --install-component retrobox-system-settings-*.tar.gz`.
Retrobox then finds `retrobox-system-settings` and `retrobox-update` in it, and its
`install.sh` (`components/system-settings/install.sh`) sets the labwc session up from there.
What needs root and a fixed place (the polkit action, `sudoers.d`, the Openbox xsession) only
comes with the packages. [`component.ini`](component.ini) is how retrobox-core sees this tree
(what it needs and provides); the packages install it in
`/usr/share/retrobox/components/system-settings/`.

Every push to `main` publishes a rolling **continuous** pre-release, versioned `X.Y.Z.<UTC timestamp>` (above the last release, below the next one), so each build installs over the previous one. To follow it on a device: `sudo retrobox-update --allow-prereleases`. Real releases are published by hand: run the *build* workflow with a tag (`vX.Y[.Z]`).

| Package | What it has |
|---|---|
| `retrobox-system-settings` | what every console needs: `retrobox-system-settings`, `retrobox-polkit-rule`, the volume keys' `retrobox-volume` |
| `retrobox-session-labwc` | the labwc session and its installer (`retrobox-session-install`); it sets itself up on install (below); also a display manager's Wayland session, `/usr/share/wayland-sessions/retrobox-labwc.desktop` ([below](#labwc-session-from-a-display-manager)) |
| `retrobox-session-openbox` | the Openbox session and its `/usr/share/xsessions/retrobox-openbox.desktop` |

### The package sets the session up by itself

Installing `retrobox-session-labwc` is enough: its `postinst` runs `install.sh --machine` (as root, with no password to ask), on every install, upgrade and `dpkg-reconfigure`. With no configuration at all the session is for **the user with uid 1000, on tty8**. The machine's own word is its `retrobox.ini` (`/etc/retrobox/retrobox.ini` or a drop-in of `/etc/retrobox/retrobox.ini.d/`; an example is in `share/examples/session-labwc.ini` and, installed, in `/usr/share/doc/retrobox-session-labwc/examples/`):

```ini
[advanced]
labwc_user = neon   # the user who plays: must exist, with a home, and not be root (else the user with uid 1000)
labwc_tty = 8       # the gaming TTY, 1-12 (else 8; once answered, the debconf dialog's choice wins)
labwc_on_quit = poweroff   # what a normal quit of Retrobox does: poweroff or shell (else poweroff)
```

To change the TTY, run `sudo dpkg-reconfigure retrobox-session-labwc`: debconf's dialog (the ncurses one on a console) asks which TTY, 1 to 12, the session takes over, and the `postinst` hands the answer to `install.sh --machine --tty N`. Once answered, the dialog's choice wins over `labwc_tty`; the first dialog starts from the `labwc_tty` of the machine's `retrobox.ini` when it has one, and an unattended install (non-interactive frontend) with no answer uses that value, else 8. It can be preseeded: `echo "retrobox-session-labwc retrobox-session-labwc/tty select 12" | sudo debconf-set-selections`. systemd needs the TTY in the service, so it is read when the package is configured, not at every boot: the service follows, and the machine starts on the new TTY at the next boot (`sudo retrobox-session-install --machine --tty N` does the same by hand). Only debconf and `/etc/retrobox` count for this, never a file in the home of the user.

- **Idempotent.** The same machine gives the same result: a service or rule that is already right is not rewritten, and an edited unit is put back.
- **Reproducible.** The service runs the tree where it is (`/opt/retrobox`) and renders labwc's config into its runtime directory (`/run/retrobox-session-labwc`) every time it starts, so nothing the session needs is generated in a home; the environment of whoever runs the installer, `XDG_*` included, is ignored.
- **Nobody to set up for** (no `labwc_user` and no user with uid 1000 yet): it says so and does nothing; set `labwc_user` and reconfigure. A user or a TTY that is wrong (no such user, root, out of range) fails the `configure` before anything is written, so a machine never looks configured when it is not.
- **Root writes `/etc`, and only `/etc`.** The service, the polkit rule and the settings helper are written by root; nothing is written in the home of the user. What happens when Retrobox quits is `[advanced] labwc_on_quit` of the machine's `retrobox.ini` (`poweroff` or `shell`, `poweroff` by default), read at every start. What an earlier version left in the home (the copy of the tree, labwc's config, `50-labwc.ini`) is not read any more: `install.sh --uninstall`, as that user, removes it.
- **Safe in a chroot.** It starts nothing and asks systemd nothing when it is not running: the service starts at the next boot (`systemctl start retrobox-session-labwc` on a live machine).
- **A machine with the old install** (`retrobox-labwc`) ends with one service: its service and polkit rule are removed by their fixed names and mark, and the user's files move to the new names.
- **Removal.** `apt remove` (`prerm`) takes away the service and the polkit rule, only if this installer wrote them; the home of the user stays (`install.sh --uninstall`, as that user, removes it).

`sudo tests/root-mode-test.sh` checks all of it with a throwaway user.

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
retrobox-system-settings keyboard get | list-layouts | list-variants LAYOUT | set LAYOUT [VARIANT]
retrobox-system-settings locale get | list | set LANGUAGE
retrobox-system-settings display available | outputs | modes [OUTPUT] | get | set OUTPUT MODE | restart
```

They are the system's own settings, set with systemd's `timedatectl` and `localectl`, so they end up where the distribution keeps them (`/etc/localtime`; `/etc/default/keyboard` on Debian, which the session reads, and which also sets the text console; `/etc/default/locale` or `/etc/locale.conf`) and are read back from there. The layouts and variants are XKB's (`/usr/share/X11/xkb/rules/evdev.lst`); a new layout keeps the model and options the system had. Debian doesn't let `localed` set the keyboard nor the language (its D-Bus policy, `systemd-localed-read-only.conf`, rejects `SetX11Keyboard` and `SetLocale`), so where there is a `/etc/default/keyboard` or a `/etc/default/locale` the program runs `libexec/retrobox-settings-helper` as root with `pkexec` instead: it only changes `XKBLAYOUT` and `XKBVARIANT` there, to a layout and variant XKB lists, or `LANG`, to a UTF-8 locale the system has. It has its own polkit action, `org.retroboxproject.system-settings.set`, which names a root-owned copy of it: the package's, or the one `install.sh` puts in `/usr/local/libexec/retrobox-system-settings/` (with the action in `/usr/share/polkit-1/actions/`; `--uninstall` removes both). It needs `pkexec` (`apt install pkexec`). A language is a locale's language and territory (`es_ES`), set as `LANG`; only the system's UTF-8 locales are offered (`localectl list-locales`), so on Debian a language must be generated first (add `es_ES.UTF-8 UTF-8` to `/etc/locale.gen` and run `sudo locale-gen`, or `sudo dpkg-reconfigure locales`). EmulationStation offers the ones it has a translation for and follows the system's language. A new time zone applies at once; a new keyboard layout or language when the session starts again, which EmulationStation offers. No password is asked: the polkit rule below lets your user do these three things. When it can't (no systemd, no rule), EmulationStation shows why.

### XDP DNS (DNS over TLS)

The *Network settings* also offer **XDP DNS** as a toggle (retrobox-emulationstation's patch 0021), the frontend of `bin/retrobox-xdp-dns`, linked and packaged like the program above:

```
retrobox-xdp-dns on | off | status
```

`on` writes systemd-resolved's drop-in `/etc/systemd/resolved.conf.d/26-putotebas.conf` — XDP's servers `85.208.114.51` and `2a0e:97c0:c40::51` (`dns.xdp.es`), `DNSOverTLS=yes`, `DNSSEC=allow-downgrade` — and restarts `systemd-resolved`; `off` removes the file and restarts it; `status` prints `on` or `off` (the file is there or not), which is what EmulationStation shows (no `retrobox-xdp-dns` on the machine, no toggle). The root part goes through `pkexec` and `retrobox-settings-helper` (the same polkit action, so the console's user needs no password), and the file's content is fixed in the helper: nothing of the caller's gets into it. NetworkManager is left alone and the two coexist: it keeps managing the links and handing their DHCP DNS to resolved per link; the drop-in only adds the global servers, so `off` puts everything back exactly as it was. `status` warns when `systemd-resolved` isn't running or `/etc/resolv.conf` isn't its stub (`127.0.0.53`), where the drop-in would change nothing.

## System update

`retrobox-update` updates a Debian that runs Retrobox as its only interface, in one go: `apt-get update` and `dist-upgrade` (configuration files changed by hand are kept), then Retrobox's own packages, then `apt-get autoremove --purge` and `apt-get clean`. Retrobox has no apt repository yet, so its packages come from the GitHub releases of the repositories in `share/releases.d/retrobox.list` (retrobox-core, this one, retrobox-mangohud, retrobox-emulationstation, retrobox-overlay) and in the lists each component's package installs in `/usr/share/retrobox/releases.d/` (`50-retrobox-overlay.list`, `60-retrobox-greeter.list`...), so a component brings its own repository: the newest release of each (a repository in several lists is read once, where it first appears: the shipped lists first, then the others, by name), and from it the `.deb` files of the packages that are installed and older, checked against the release's `SHA256SUMS`. A list of the same name in `/etc/retrobox/releases.d/` replaces the shipped one, and other lists there add repositories; after a repository, a list can name packages to install when they are not (`REPO PACKAGE...`). `--allow-prereleases` takes pre-releases too, `--no-apt` only does Retrobox's packages, and `--download-only DIR` only downloads and checks them. Sleep and shutdown are held off while it runs.

A machine without this package is an ordinary computer, updated the ordinary way.

The overlay's *System* page offers it (*Update system*) when `retrobox-system-settings update available` says it can (`retrobox-update` installed, `pkexec`, apt), and shows what `retrobox-system-settings update run` prints in its task screen: that runs `retrobox-update` as root through `pkexec`, under its own polkit action (`org.retroboxproject.system-settings.update`, which names the package's `/opt/retrobox/bin/retrobox-update` or `install.sh`'s copy in `/usr/local/libexec/retrobox-system-settings/`), granted to the console's user by the polkit rule. In a terminal, `sudo retrobox-update` does the same. On a console, sudo asks no password for it: the package puts the `retrobox` group's members (nx-debian's user is one; elsewhere `sudo usermod -aG retrobox USER`) in `/etc/sudoers.d/retrobox-nopasswd`, which allows exactly `retrobox-update` (never with `--download-only`, which writes wherever it is told) and `retrobox-apt`. `retrobox-apt` is the one `apt-get` that retrobox-core's installers use for an emulator's build dependencies: only `update` and `install [-y] [-s]` with plain package names (no paths, no `NAME/RELEASE`, no other options), so it can install what the distribution's repositories offer but nothing else as root. Remove the file, or the user from the group, to get the password prompt back. GitHub is read without a token, as the installers do (60 anonymous requests an hour per address, one per repository).

### sudo's password prompt

The `retrobox-system-settings` package also makes sudo show an asterisk for each character typed at its password prompt (`Defaults pwfeedback`, in `/etc/sudoers.d/retrobox-pwfeedback`): what an emulator's installer asks in the overlay's task screen (its build dependencies) is typed with a controller or an on-screen keyboard, where nothing on the screen would otherwise say it was taken. It is a configuration file of the package: remove it, or change it, and an upgrade keeps it so.

## labwc session from a display manager

The labwc session can also be started by a display manager instead of the TTY service: LightDM runs
Wayland sessions on a VT of its own, and its greeter (an X one) is then the machine's lock screen too. With
[retrobox-greeter](https://github.com/RetroboxProject/retrobox-greeter) as LightDM's greeter,
retrobox-power-manager asks LightDM to lock before a suspend: the greeter comes up on its VT, labwc is left
alone behind it, and A goes back to it. (No other way to lock a Wayland session into a real greeter: greetd
and the like only log in.)

1. In the machine's `retrobox.ini` (`/etc/retrobox/retrobox.ini` or a drop-in of `/etc/retrobox/retrobox.ini.d/`):
   `[advanced] labwc_start = display-manager`, and `sudo dpkg-reconfigure retrobox-session-labwc`. The
   package then sets up no service (and takes away one it had set up); the polkit rule and the settings
   helper stay. `labwc_tty` means nothing then.
2. LightDM logs the user into the session `retrobox-labwc`: `autologin-user=USER`,
   `autologin-session=retrobox-labwc` (an example, with retrobox-greeter as the greeter:
   `share/examples/lightdm-retrobox-labwc.conf`, installed in `/usr/share/doc/retrobox-session-labwc/examples/`).

The session runs `retrobox-session-labwc --display-manager`: no gaming TTY to check, and labwc's config is
rendered into `$XDG_RUNTIME_DIR/retrobox-session-labwc` at every start (as the service does into its runtime
directory). Everything else is the same: the keyboard, the restart (Win+Shift+R), the session steps, the log
(`~/.local/state/retrobox/logs/labwc-session.log`). When the session ends LightDM takes over, and with autologin
it starts it again: keep `labwc_on_quit = poweroff` so that quitting Retrobox powers off.

## The machine's environment and first step

Some machines need something of the labwc session before anything is drawn: the DRM devices wlroots must scan out and render on, the GPU the games use, a panel mounted sideways. Two optional files of `/etc/retrobox/labwc/` say it, for both ways of starting the session (the service and a display manager):

- `environment`: `KEY=VALUE` lines, as labwc's own `environment` file (no quotes, no expansion; `#` starts a comment line), exported by `retrobox-session-labwc` before it starts labwc and Retrobox, so both get them. A line that is not `KEY=VALUE` is skipped and logged.
- `autostart`: an executable that labwc's autostart runs first, before `retrobox-display` applies the mode, and waits for: the place to turn the output (`wlr-randr --output DSI-1 --transform 90`).

nx-debian's mainline images set both for the Switch.

## Openbox session

For a machine whose display manager logs the console's user in (no TTY service, no `install.sh`): install `retrobox-session-openbox` and choose its session, `retrobox-openbox` (lightdm: `autologin-session=retrobox-openbox`). `retrobox-openbox-session` then:

1. runs the [session's steps](#session-steps).
2. starts Openbox with the first of `~/.config/retrobox/openbox/rc.xml`, `/etc/retrobox/openbox/rc.xml` and this tree's `share/openbox/rc.xml`, which takes the volume keys (`retrobox-volume`) and the power key (left to logind) so that EmulationStation never sees them, and opens every window fullscreen and without borders, as Batocera does (only normal windows: dialogs, menus and splash screens keep their size; the overlay's windows are not managed by Openbox).
3. once Openbox is up, hides the mouse cursor (the scripts `mouse-hide-x11` and `mouse-show-x11` in `libexec/` hide and show it, through `mouse-cursor-x11`), then starts the picom compositor (vsync, the overlay's translucency; no config file, so no shadows nor fades) and Retrobox. picom's backend is `[openbox] compositor` in `retrobox.ini`: `glx` (the default), `xrender`, `egl`, or `none` for no compositor; `[openbox] unredirect = yes` adds `--unredir-if-possible`, so a fullscreen game with nothing over it skips the compositor (less work per frame on a weak GPU; its own vsync is then what keeps it from tearing), and picom composites again when the overlay opens. If Retrobox ends, Openbox stays up. Missing `unclutter-xfixes` is reported and left alone: the console runs with the cursor visible.

Its log is `~/.local/state/retrobox/logs/openbox-session.log`. With no `install.sh`, nothing writes the polkit rule: the machine writes it, with `retrobox-polkit-rule USER > /etc/polkit-1/rules.d/50-retrobox-console.rules` (power off, reboot, time zone, keyboard, language, the settings helper and the system update for that user). Retrobox finds `retrobox-system-settings` in `/usr/bin`.

## Session steps

Both sessions run `libexec/retrobox-session-steps` at every start (labwc from its autostart, once the compositor is up; Openbox before the window manager): the executables of these folders, in the order of their names, with `RETROBOX_SESSION` set to `labwc` or `openbox`:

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
retrobox-system-settings display set OUTPUT MODE      saves a new one to try (either may be auto); refuses an output or mode that isn't there
retrobox-system-settings display restart              starts the session over
retrobox-system-settings display pending              exit 0 if the choice on screen waits for an answer; prints it
retrobox-system-settings display confirm              keeps it
retrobox-system-settings display revert               drops it and starts the session over on the kept one
```

Like batocera, **nothing changes while the menu is open**: the choice is saved, and when the menu is left the session restarts and applies it before Retrobox starts, so EmulationStation (and every game after it) starts on the final screen and mode. The restart is the session's own: in labwc `retrobox-session-labwc --restart` (labwc ends and the session script starts it again; `[advanced] labwc_on_quit` plays no part); in Openbox the X session ends and the display manager logs the console's user in again (lightdm's `autologin-session`, as set up for this session). No root and no password.

Like batocera too, **a new choice is only kept once it is confirmed**, since a screen can take a mode it lists and still show nothing. When the session starts on it, EmulationStation asks whether to keep it; with no answer in 30 seconds (`RETROBOX_DISPLAY_TRIAL_SECS`), the choice is dropped and the session starts over on the one kept before. A choice still waiting when the session starts again (the machine was restarted, the session died) is dropped as well, so no choice can leave the machine without a picture.

- Only **one screen** is managed, the main one. A chosen output is the only one left on (at 0,0; in X11 it also becomes the primary), so on a laptop with an external screen this is how the screen to use is chosen. With **AUTO** as the output nothing else is touched: every output stays as labwc (or the X server) leaves it, and a chosen mode goes on the one in use (labwc: the first that is on; Openbox: the primary). With **AUTO** as the mode, the output keeps the mode the session started with (the kernel command line's `video=` one, if any, below); an output that was off gets that `video=` mode, else its preferred one.
- The kept choice is `output=` and `mode=` in `~/.config/retrobox/display.conf`, written by `display confirm` and by nothing else (a hand-written file works too). `display set` writes `display.conf.new`, which `retrobox-display start` moves to `display.conf.trying` while it waits for an answer. A saved output that isn't connected any more (an unplugged screen) is skipped with a note in the session log, and so is a mode its output doesn't offer (another monitor): the session's own pick and mode are used instead, and the choice stays in the file for when the screen is back.
- A mode is `WxH@Hz`: the refresh rate as `wlr-randr` or `xrandr` print it (`1920x1080@59.940002`, `1920x1080@60.00`), biggest first. Interlaced X11 modes are not offered.
- Both sessions apply it with `retrobox-display start` before anything is drawn: labwc's autostart, and `retrobox-openbox-autostart` for Openbox. It first applies the kernel command line's `video=` mode (labwc only, below), then the new choice on trial, if there is one, else the kept one.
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
bin/          retrobox-session-labwc, retrobox-openbox-session, retrobox-system-settings, retrobox-xdp-dns
libexec/      display switcher, retrobox-display (main screen and mode), audio jack, mouse-hide, mouse-show, mouse-hide-x11, mouse-show-x11, mouse-cursor-x11,
              retrobox-common.sh (settings, keyboard), retrobox-openbox-autostart, retrobox-session-steps,
              retrobox-polkit-rule, retrobox-settings-helper, retrobox-volume
share/        labwc config templates, Openbox's rc.xml, the xsession entry, the polkit action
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
