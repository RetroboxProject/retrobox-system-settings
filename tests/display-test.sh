#!/usr/bin/env bash
# Test of the main screen and resolution (libexec/retrobox-display, `retrobox-console-settings
# display`): stand-in wlr-randr and xrandr that print what the
# real ones do and record what they are asked, a throwaway HOME, no compositor, no root.
#
#   tests/display-test.sh
# shellcheck disable=SC2015  # "A && B || fail" is how the checks read
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
WORK="$(mktemp -d)"
trap 'jobs -p | xargs -r kill 2>/dev/null; rm -rf "${WORK}"' EXIT

fail() { echo "DISPLAY TEST FAILED: $*" >&2; exit 1; }
pass() { echo "ok - $*"; }
# check NAME WANTED GOT
check() { [[ "$3" == "$2" ]] && pass "$1" || fail "$1: wanted [$2], got [$3]"; }

export HOME="${WORK}/home"
mkdir -p "${HOME}/.config/retrobox"
unset XDG_CONFIG_HOME RETROBOX_CONFIGDIR DISPLAY WAYLAND_DISPLAY XDG_SESSION_PATH
export XDG_RUNTIME_DIR="${WORK}/run"
mkdir -p "${XDG_RUNTIME_DIR}"
export RETROBOX_SYSCONFDIR="${WORK}/etc-retrobox"
export RETROBOX_CMDLINE_FILE="${WORK}/cmdline"
echo "quiet splash" >"${RETROBOX_CMDLINE_FILE}"
CONF="${HOME}/.config/retrobox/display.conf"
export STUB_LOG="${WORK}/log"

# --- stand-in commands -------------------------------------------------------------
STUBS="${WORK}/stubs"
mkdir -p "${STUBS}"
cat >"${STUBS}/systemctl" <<'SH'
#!/bin/sh
echo "systemctl $*" >>"$STUB_LOG"
SH
cat >"${STUBS}/wlr-randr" <<'SH'
#!/bin/sh
if [ $# -gt 0 ]; then echo "wlr-randr $*" >>"$STUB_LOG"; exit 0; fi
cat <<OUT
eDP-1 "Chimei Innolux Corporation 0x1234 (eDP-1)"
  Enabled: no
  Modes:
    1920x1080 px, 60.000000 Hz (preferred)
    1280x720 px, 60.000000 Hz
HDMI-A-1 "Samsung Electric Company SAMSUNG (HDMI-A-1)"
  Enabled: ${STUB_HDMI:-yes}
  Modes:
    3840x2160 px, 30.000000 Hz
    1920x1080 px, 60.000000 Hz (preferred, current)
    1920x1080 px, 59.940002 Hz
    1280x720 px, 60.000000 Hz
  Position: 0,0
OUT
[ -z "${STUB_TURNED:-}" ] || printf '  Transform: 90\n  Scale: 1.500000\n' # (the last one, HDMI-A-1)
SH
# shellcheck disable=SC2016  # expanded by the stand-in, not here
printf '#!/bin/sh\necho "wlrctl $*" >>"$STUB_LOG"\n' >"${STUBS}/wlrctl"
cat >"${STUBS}/xrandr" <<'SH'
#!/bin/sh
if [ "$1" != "--query" ]; then echo "xrandr $*" >>"$STUB_LOG"; exit 0; fi
cat <<OUT
Screen 0: minimum 320 x 200, current 1920 x 1080, maximum 16384 x 16384
eDP-1 connected ${STUB_EDP-1920x1080+0+0 }(normal left inverted right x axis y axis) 344mm x 193mm
   1920x1080     60.01*+  59.97
   1920x1080i    30.00
   1280x720      60.00
HDMI-1 connected primary 1920x1080+1920+0 (normal left inverted right x axis y axis) 527mm x 296mm
   1920x1080     60.00*+  50.00
   1280x720      60.00
DP-1 disconnected (normal left inverted right x axis y axis)
OUT
SH
# openbox, as a command (what restart runs) and as a process (what restart looks for)
cat >"${STUBS}/openbox" <<'SH'
#!/bin/sh
echo "openbox $*" >>"$STUB_LOG"
SH
chmod +x "${STUBS}"/*
mkdir -p "${WORK}/proc"
SETTINGS="${ROOT}/bin/retrobox-console-settings"
DISPLAY_TOOL="${ROOT}/libexec/retrobox-display"
export PATH="${STUBS}:${PATH}"
log() { cat "${STUB_LOG}" 2>/dev/null || true; : >"${STUB_LOG}"; }
: >"${STUB_LOG}"

# --- wlroots (labwc) ------------------------------------------------------------------
export WAYLAND_DISPLAY=wayland-0
"${SETTINGS}" display available && pass "wlr-randr: available" || fail "available"
check "outputs" "eDP-1 Chimei Innolux Corporation 0x1234 (eDP-1)
HDMI-A-1 Samsung Electric Company SAMSUNG (HDMI-A-1)" "$("${SETTINGS}" display outputs)"
check "modes of the output in use, biggest first, no repeats" "3840x2160@30 3840x2160, 30 Hz
1920x1080@60 1920x1080, 60 Hz
1920x1080@59.940002 1920x1080, 59.940002 Hz
1280x720@60 1280x720, 60 Hz" "$("${SETTINGS}" display modes)"
check "modes of another output" "1920x1080@60 1920x1080, 60 Hz
1280x720@60 1280x720, 60 Hz" "$("${SETTINGS}" display modes eDP-1)"
check "nothing saved" "auto auto" "$("${SETTINGS}" display get)"
rc=0
"${DISPLAY_TOOL}" apply || rc=$?
check "apply with nothing saved says so (3) and touches nothing" "3:" "${rc}:$(log)"

# keep OUTPUT MODE: a choice already kept (display.conf), as confirm leaves it
keep() { printf 'output=%s\nmode=%s\n' "$1" "$2" >"${CONF}"; }

keep HDMI-A-1 1920x1080@59.940002
"${DISPLAY_TOOL}" apply >/dev/null
check "a chosen output is the only one on, at its mode" \
  "wlr-randr --output HDMI-A-1 --on --pos 0,0 --mode 1920x1080@59.940002Hz --output eDP-1 --off" "$(log)"

keep auto 1280x720
"${DISPLAY_TOOL}" apply >/dev/null
check "a mode with the output on auto touches no other output" \
  "wlr-randr --output HDMI-A-1 --on --pos 0,0 --mode 1280x720" "$(log)"

keep eDP-1 auto
"${DISPLAY_TOOL}" apply >/dev/null
check "an output that was off, on auto: its preferred mode" "wlr-randr --output eDP-1 --on --pos 0,0 --preferred --output HDMI-A-1 --off" "$(log)"

keep HDMI-A-1 auto
"${DISPLAY_TOOL}" apply >/dev/null
check "an output that is on, on auto: it keeps the mode the session started with (never the preferred one)" \
  "wlr-randr --output HDMI-A-1 --on --pos 0,0 --output eDP-1 --off" "$(log)"

echo "quiet video=eDP-1:1280x720@60" >"${RETROBOX_CMDLINE_FILE}"
keep eDP-1 auto
"${DISPLAY_TOOL}" apply >/dev/null
check "an output that was off, on auto: the video= mode for it" \
  "wlr-randr --output eDP-1 --on --pos 0,0 --mode 1280x720@60Hz --output HDMI-A-1 --off" "$(log)"
echo "quiet splash" >"${RETROBOX_CMDLINE_FILE}"

keep eDP-1 auto
for bad in "HDMI-A-1 800x600" "DP-9 auto" "HDMI-A-1 1920x1080@12" "a;b auto" "HDMI-A-1 \$(id)"; do
  # shellcheck disable=SC2086  # the two words are the point
  out="$("${SETTINGS}" display set ${bad} 2>&1)" && fail "set ${bad} should fail"
  [[ "${out}" == Error:* ]] || fail "set ${bad}: no 'Error:' line: ${out}"
done
check "a refused choice saves and touches nothing" "eDP-1 auto:no:" "$("${SETTINGS}" display get):$([[ -e "${CONF}.trying" ]] && echo yes || echo no):$(log)"
pass "set refuses unknown outputs and modes, and anything odd"
"${SETTINGS}" display set eDP-1 auto
check "setting the kept choice again leaves nothing to try, and touches nothing" "no:" "$([[ -e "${CONF}.trying" ]] && echo yes || echo no):$(log)"

# a saved mode the output doesn't have (another screen) falls back to the session's own
keep HDMI-A-1 800x600
"${DISPLAY_TOOL}" apply 2>"${WORK}/err" >/dev/null
check "a mode the output lacks: the session's own, with a note" "wlr-randr --output HDMI-A-1 --on --pos 0,0 --output eDP-1 --off:1" \
  "$(log):$(grep -c 'no mode 800x600' "${WORK}/err")"
# an output that isn't connected is the session's own pick (and its mode is dropped)
keep DP-7 1280x720
rc=0
"${DISPLAY_TOOL}" apply 2>"${WORK}/err" >/dev/null || rc=$?
check "an output that is gone: nothing applied (3), with a note" "3::1" "${rc}:$(log):$(grep -c 'DP-7 is not connected' "${WORK}/err")"

# start: the kernel command line's video= mode, then the choice
rm -f "${CONF}"
"${DISPLAY_TOOL}" start
check "start with no choice and no video= does nothing" "" "$(log)"
echo "quiet video=HDMI-A-1:1280x720@60" >"${RETROBOX_CMDLINE_FILE}"
"${DISPLAY_TOOL}" start
check "start applies the video= mode to the output it names" "wlr-randr --output HDMI-A-1 --mode 1280x720@60Hz" "$(log)"
keep HDMI-A-1 1920x1080@59.940002
"${DISPLAY_TOOL}" start
check "start applies video= first, the kept choice after it" "wlr-randr --output HDMI-A-1 --mode 1280x720@60Hz
wlr-randr --output HDMI-A-1 --on --pos 0,0 --mode 1920x1080@59.940002Hz --output eDP-1 --off" "$(log)"
keep eDP-1 800x600
"${DISPLAY_TOOL}" start 2>/dev/null && pass "start goes on when the kept choice is unusable (a mode it lacks: the session's own)" || fail "start failed"
log >/dev/null
keep DP-7 auto
"${DISPLAY_TOOL}" start 2>/dev/null && pass "start exits 0 when the chosen output is gone (nothing to apply)" || fail "start failed with an unplugged output"
log >/dev/null

# --- a new choice on trial --------------------------------------------------------------------
# what the stand-ins say never changes: HDMI-A-1, at 1920x1080@60, is always the one that is on
echo "quiet splash" >"${RETROBOX_CMDLINE_FILE}"
pending() { "${SETTINGS}" display pending || echo none; }
OWN_SCREENS="wlr-randr --output eDP-1 --off --output HDMI-A-1 --on --pos 0,0 --mode 1920x1080@60Hz"
PARKED="wlrctl pointer move 32767 32767"
export RETROBOX_DISPLAY_TRIAL_SECS=1
rm -f "${CONF}"
"${DISPLAY_TOOL}" start
check "start writes down the screens it finds" "HDMI-A-1 1920x1080@60 0,0:" "$(cat "${XDG_RUNTIME_DIR}/retrobox-display.own"):$(log)"

check "set says nothing when it goes well" "" "$("${SETTINGS}" display set eDP-1 1280x720@60 2>/dev/null)"
check "a new output is on screen at once, and the pointer is parked again" \
  "wlr-randr --output eDP-1 --on --pos 0,0 --mode 1280x720@60Hz --output HDMI-A-1 --off
${PARKED}" "$(log)"
check "it is pending, and nothing is kept yet" "eDP-1 1280x720@60:eDP-1 1280x720@60:no" \
  "$(pending):$("${SETTINGS}" display get):$([[ -e "${CONF}" ]] && echo yes || echo no)"
"${SETTINGS}" display confirm
sleep 1.5
check "confirmed: kept, nothing pending, and the timer does nothing" "eDP-1 1280x720@60:none:" "$("${SETTINGS}" display get):$(pending):$(log)"

"${SETTINGS}" display set auto 1280x720@60 2>/dev/null
check "a mode with the output on auto: first the screens the session started with" "${OWN_SCREENS}
wlr-randr --output HDMI-A-1 --on --pos 0,0 --mode 1280x720@60Hz
${PARKED}" "$(log)"
sleep 1.5
check "no answer: the kept choice comes back by itself" \
  "wlr-randr --output eDP-1 --on --pos 0,0 --mode 1280x720@60Hz --output HDMI-A-1 --off
${PARKED}:eDP-1 1280x720@60:none" "$(log):$("${SETTINGS}" display get):$(pending)"

export RETROBOX_DISPLAY_TRIAL_SECS=30
"${SETTINGS}" display set auto auto 2>/dev/null
check "back to auto auto: the screens the session started with, on trial too" "${OWN_SCREENS}
${PARKED}:auto auto" "$(log):$(pending)"
"${SETTINGS}" display confirm
"${SETTINGS}" display set HDMI-A-1 1280x720@60 2>/dev/null
log >/dev/null
"${SETTINGS}" display revert 2>/dev/null
check "revert puts the kept one back, with no restart" "${OWN_SCREENS}
${PARKED}:auto auto:none" "$(log):$("${SETTINGS}" display get):$(pending)"

"${SETTINGS}" display set HDMI-A-1 1280x720@60 2>/dev/null
"${SETTINGS}" display set auto auto 2>/dev/null
check "setting the kept choice during a trial ends it" "auto auto:none" "$("${SETTINGS}" display get):$(pending)"
log >/dev/null

"${SETTINGS}" display set HDMI-A-1 1280x720@60 2>/dev/null
log >/dev/null
"${DISPLAY_TOOL}" start 2>"${WORK}/err" >/dev/null
check "a trial nobody answered (the machine restarted) is dropped at the next start" ":1:none" \
  "$(log):$(grep -c 'never confirmed' "${WORK}/err"):$(pending)"

STUB_TURNED=1 "${SETTINGS}" display set eDP-1 auto 2>/dev/null
log >/dev/null
STUB_HDMI=no "${SETTINGS}" display revert 2>/dev/null
check "a panel mounted sideways comes back turned and scaled as it was" "${OWN_SCREENS} --transform 90 --scale 1.5
${PARKED}" "$(log)"
rm -f "${CONF%.conf}.turns"

echo "HDMI-A-1 1280x720@60 0,0" >"${XDG_RUNTIME_DIR}/retrobox-display.own"
"${SETTINGS}" display set HDMI-A-1 auto 2>/dev/null
check "auto is the mode the session started with, when another one is on screen" \
  "wlr-randr --output HDMI-A-1 --on --pos 0,0 --mode 1280x720@60Hz --output eDP-1 --off
${PARKED}" "$(log)"
"${SETTINGS}" display revert 2>/dev/null
log >/dev/null
out="$("${SETTINGS}" display confirm 2>&1)" && fail "confirm with nothing pending" || [[ "${out}" == Error:* ]] && pass "confirm with nothing pending: Error: line"
unset RETROBOX_DISPLAY_TRIAL_SECS
rm -f "${CONF}" "${XDG_RUNTIME_DIR}/retrobox-display.own"

# --- X11 (Openbox) ----------------------------------------------------------------------
unset WAYLAND_DISPLAY
export DISPLAY=:0
check "outputs (disconnected ones left out)" "eDP-1 eDP-1 (1920x1080)
HDMI-1 HDMI-1 (1920x1080)" "$("${SETTINGS}" display outputs)"
check "modes of the primary, no interlaced ones" "1920x1080@60.00 1920x1080, 60.00 Hz
1920x1080@50.00 1920x1080, 50.00 Hz
1280x720@60.00 1280x720, 60.00 Hz" "$("${SETTINGS}" display modes)"
keep eDP-1 1920x1080@59.97
"${DISPLAY_TOOL}" apply >/dev/null
check "a chosen output is the only one on and the primary" \
  "xrandr --output eDP-1 --mode 1920x1080 --rate 59.97 --pos 0x0 --primary --output HDMI-1 --off" "$(log)"
keep auto 1280x720@60.00
"${DISPLAY_TOOL}" apply >/dev/null
check "a mode on the primary, no other output touched" "xrandr --output HDMI-1 --mode 1280x720 --rate 60.00 --pos 0x0" "$(log)"
keep HDMI-1 auto
"${DISPLAY_TOOL}" apply >/dev/null
check "an output that is on, on auto: it keeps its mode (no --auto)" "xrandr --output HDMI-1 --pos 0x0 --primary --output eDP-1 --off" "$(log)"
rm -f "${CONF}"
echo "quiet video=HDMI-1:1280x720@60" >"${RETROBOX_CMDLINE_FILE}"
"${DISPLAY_TOOL}" start
check "start on X11 does not apply video= (the X server takes the kernel's mode)" "" "$(log)"
echo "quiet splash" >"${RETROBOX_CMDLINE_FILE}"

"${SETTINGS}" display set eDP-1 1280x720@60.00 2>/dev/null
"${SETTINGS}" display revert 2>/dev/null
check "a trial and the way back: every output where it was, and the primary one" "xrandr --output eDP-1 --mode 1280x720 --rate 60.00 --pos 0x0 --primary --output HDMI-1 --off
xrandr --output eDP-1 --mode 1920x1080 --rate 60.01 --pos 0x0 --output HDMI-1 --mode 1920x1080 --rate 60.00 --pos 1920x0 --primary" "$(log)"
STUB_EDP="1920x1080+0+0 left " "${SETTINGS}" display set HDMI-1 auto 2>/dev/null
log >/dev/null
STUB_EDP="" "${SETTINGS}" display revert 2>/dev/null
check "...and turned as it was" "xrandr --output eDP-1 --mode 1920x1080 --rate 60.01 --pos 0x0 --rotate left --output HDMI-1 --mode 1920x1080 --rate 60.00 --pos 1920x0 --primary" "$(log)"

# xrandr is never used in a Wayland session, whatever DISPLAY says (Xwayland's outputs are fake)
export WAYLAND_DISPLAY=wayland-0
"${SETTINGS}" display outputs | grep -q '^HDMI-A-1 ' && pass "a Wayland session reads wlr-randr, not xrandr" || fail "Wayland used xrandr"
unset WAYLAND_DISPLAY DISPLAY

# --- no outputs to read ---------------------------------------------------------------------
"${SETTINGS}" display available && fail "available with no display" || pass "no display: not available"
out="$("${SETTINGS}" display outputs 2>&1)" && fail "outputs with no display" || [[ "${out}" == Error:* ]] && pass "no display: Error: line"

# --- restart ----------------------------------------------------------------------------------
out="$("${SETTINGS}" display restart 2>&1)" && fail "restart with no session" || [[ "${out}" == Error:* ]] && pass "restart with no session: Error: line"

: >"${STUB_LOG}"
XDG_SESSION_PATH=/org/freedesktop/DisplayManager/Session0 "${SETTINGS}" display restart
check "a session LightDM started: LightDM restarts, and logs in again" "systemctl restart lightdm.service" "$(log)"

cp "$(command -v sleep)" "${WORK}/proc/openbox"
"${WORK}/proc/openbox" 60 &
"${SETTINGS}" display restart
check "Openbox's session ends (the display manager starts it again)" "openbox --exit" "$(log)"
kill %1 2>/dev/null || true
wait 2>/dev/null || true

cp "$(command -v sleep)" "${WORK}/proc/labwc"
"${WORK}/proc/labwc" 60 &
labwc_pid=$!
"${SETTINGS}" display restart
sleep 0.3
if kill -0 "${labwc_pid}" 2>/dev/null; then fail "labwc still running after the restart"; fi
[[ -e "${XDG_RUNTIME_DIR}/retrobox-session-labwc.restart" ]] \
  && pass "the labwc session is asked to start over (restart flag, labwc ended)" || fail "no restart flag"
wait 2>/dev/null || true

echo "all display checks passed"
