#!/usr/bin/env bash
# retrobox-mobile-firewall opens the phone page's port in the one firewall that
# runs, takes exactly that back, and does nothing when no firewall runs. Needs no
# root and no firewall: fake firewall-cmd and ufw keep their rules in files.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
TOOL="${HERE}/libexec/retrobox-mobile-firewall"
failed=0
ok() { printf 'ok - %s\n' "$1"; }
bad() { printf 'not ok - %s\n' "$1"; failed=1; }
check() { if "${@:2}"; then ok "$1"; else bad "$1"; fi; }

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
mkdir -p "${WORK}/bin" "${WORK}/fw"

# a firewalld that runs when fw/firewalld exists; its rules are in fw/fd.perm and fw/fd.run
cat >"${WORK}/bin/firewall-cmd" <<'FAKE'
#!/usr/bin/env bash
dir="$(dirname "$0")/../fw"
file="${dir}/fd.run"
rule=""
action=""
for argument in "$@"; do
  case "${argument}" in
    --state) [[ -e "${dir}/firewalld" ]] && echo running || echo "not running"; exit 0 ;;
    --permanent) file="${dir}/fd.perm" ;;
    --add-rich-rule=*) action=add; rule="${argument#*=}" ;;
    --query-rich-rule=*) action=query; rule="${argument#*=}" ;;
    --remove-rich-rule=*) action=remove; rule="${argument#*=}" ;;
  esac
done
touch "${file}"
case "${action}" in
  add) printf '%s\n' "${rule}" >>"${file}" ;;
  query) grep -qFx -- "${rule}" "${file}" ;;
  remove) grep -vFx -- "${rule}" "${file}" >"${file}.new"; mv "${file}.new" "${file}" ;;
esac
FAKE

# a ufw that is active when fw/ufw exists; its rules are in fw/ufw.rules
cat >"${WORK}/bin/ufw" <<'FAKE'
#!/usr/bin/env bash
dir="$(dirname "$0")/../fw"
touch "${dir}/ufw.rules"
case "$1" in
  status) [[ -e "${dir}/ufw" ]] && echo "Status: active" || echo "Status: inactive" ;;
  allow)
    shift
    spec="$*"
    spec="${spec% comment *}"
    grep -qFx -- "${spec}" "${dir}/ufw.rules" || printf '%s\n' "${spec}" >>"${dir}/ufw.rules" ;;
  --force)
    shift 3
    grep -vFx -- "$*" "${dir}/ufw.rules" >"${dir}/ufw.new"; mv "${dir}/ufw.new" "${dir}/ufw.rules" ;;
esac
FAKE
chmod +x "${WORK}/bin/firewall-cmd" "${WORK}/bin/ufw"

export RETROBOX_MOBILE_NO_ROOT=1
export RETROBOX_MOBILE_FIREWALL_STATE="${WORK}/state"
export RETROBOX_MOBILE_PORT=28087
printf 'ID=debian\n' >"${WORK}/os-debian"
printf 'ID=fedora\n' >"${WORK}/os-fedora"
export RETROBOX_OS_RELEASE="${WORK}/os-debian"
run() { PATH="${WORK}/bin:/usr/bin:/bin" "${TOOL}" "$@"; }
reset() { rm -f "${WORK}/fw/"* "${WORK}/state"; }
lines() { if [[ -e "$1" ]]; then grep -c . "$1" || true; else echo 0; fi; }

# no firewall runs: nothing is done and nothing is kept
reset
run open >/dev/null
check "no firewall: nothing is written" test ! -e "${WORK}/state"
check "no firewall: status says so" test "$(run status)" = no-firewall

# firewalld
reset
touch "${WORK}/fw/firewalld"
run open >/dev/null
check "firewalld: 3 permanent rules" test "$(lines "${WORK}/fw/fd.perm")" = 3
check "firewalld: 3 running rules" test "$(lines "${WORK}/fw/fd.run")" = 3
check "firewalld: the state says so" test "$(cat "${WORK}/state")" = firewalld
check "firewalld: the rules are for the port and the private networks" grep -q 'source address="192.168.0.0/16" port port="28087" protocol="tcp" accept' "${WORK}/fw/fd.perm"
run open >/dev/null
check "firewalld: a second open adds nothing" test "$(lines "${WORK}/fw/fd.perm")" = 3
check "firewalld: status is open" test "$(run status)" = "open firewalld"
run close >/dev/null
check "firewalld: close removes the permanent rules" test "$(lines "${WORK}/fw/fd.perm")" = 0
check "firewalld: close removes the running rules" test "$(lines "${WORK}/fw/fd.run")" = 0
check "firewalld: close forgets the state" test ! -e "${WORK}/state"
run close >/dev/null
check "firewalld: a second close is harmless" test "$(run status)" = closed

# ufw
reset
touch "${WORK}/fw/ufw"
run open >/dev/null
check "ufw: 3 rules" test "$(lines "${WORK}/fw/ufw.rules")" = 3
check "ufw: the state says so" test "$(cat "${WORK}/state")" = ufw
run open >/dev/null
check "ufw: a second open adds nothing" test "$(lines "${WORK}/fw/ufw.rules")" = 3
run close >/dev/null
check "ufw: close removes them" test "$(lines "${WORK}/fw/ufw.rules")" = 0

# both run: the system's own only, never both
reset
touch "${WORK}/fw/ufw" "${WORK}/fw/firewalld"
run open >/dev/null
check "both on Debian: ufw only" test "$(cat "${WORK}/state"):$(lines "${WORK}/fw/fd.perm")" = ufw:0
run close >/dev/null
RETROBOX_OS_RELEASE="${WORK}/os-fedora" run open >/dev/null
check "both on Fedora: firewalld only" test "$(cat "${WORK}/state"):$(lines "${WORK}/fw/ufw.rules")" = firewalld:0
run close >/dev/null

# removing the firewall's rules is what close does even if another one runs by then
reset
touch "${WORK}/fw/firewalld"
run open >/dev/null
rm -f "${WORK}/fw/firewalld"
touch "${WORK}/fw/ufw"
run close >/dev/null
check "close undoes what was done, in the firewall it was done with" test "$(lines "${WORK}/fw/fd.perm")" = 0

# without root and not for the tests, it refuses
check "refused without root" bash -c "! RETROBOX_MOBILE_NO_ROOT= '${TOOL}' open >/dev/null 2>&1 || [ \"\$(id -u)\" = 0 ]"
check "usage is an error" bash -c "! '${TOOL}' nothing >/dev/null 2>&1"
exit "${failed}"
