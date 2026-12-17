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
# an iptables that filters when fw/ipt-drop exists; its rules are "<chain> <arguments>" in fw/ipt.rules, its chains in fw/ipt.chains
cat >"${WORK}/bin/iptables" <<'FAKE'
#!/usr/bin/env bash
dir="$(dirname "$0")/../fw"
touch "${dir}/ipt.rules" "${dir}/ipt.chains"
args=("$@")
[[ "${args[0]}" == -w ]] && args=("${args[@]:1}")
action="${args[0]}"
case "${action}" in
  -S)
    [[ -e "${dir}/ipt-drop" ]] && echo "-P INPUT DROP" || echo "-P INPUT ACCEPT"
    sed -n 's/^INPUT //p' "${dir}/ipt.rules" ;;
  -n) grep -qFx -- "${args[2]}" "${dir}/ipt.chains" ;;
  -N) printf '%s\n' "${args[1]}" >>"${dir}/ipt.chains" ;;
  -X) grep -vFx -- "${args[1]}" "${dir}/ipt.chains" >"${dir}/ipt.new"; mv "${dir}/ipt.new" "${dir}/ipt.chains" ;;
  -F) grep -v -- "^${args[1]} " "${dir}/ipt.rules" >"${dir}/ipt.new"; mv "${dir}/ipt.new" "${dir}/ipt.rules" ;;
  -C) grep -qFx -- "${args[*]:1}" "${dir}/ipt.rules" ;;
  -A) printf '%s\n' "${args[*]:1}" >>"${dir}/ipt.rules" ;;
  -I) printf '%s %s\n' "${args[1]}" "${args[*]:3}" >>"${dir}/ipt.rules" ;;
  -D) grep -vFx -m1 -- "${args[*]:1}" "${dir}/ipt.rules" >"${dir}/ipt.new" || true; mv "${dir}/ipt.new" "${dir}/ipt.rules" ;;
esac
FAKE
chmod +x "${WORK}/bin/firewall-cmd" "${WORK}/bin/ufw" "${WORK}/bin/iptables"

export RETROBOX_MOBILE_NO_ROOT=1
export RETROBOX_MOBILE_PATH_EXTRA=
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

# plain iptables: only if it filters, and only when neither firewalld nor ufw runs
reset
run open >/dev/null
check "iptables that does not filter: nothing is done" test ! -e "${WORK}/state"
touch "${WORK}/fw/ipt-drop"
run open >/dev/null
check "iptables: the state says so" test "$(cat "${WORK}/state")" = iptables
check "iptables: 3 rules in the chain" test "$(grep -c '^RETROBOX-MOBILE ' "${WORK}/fw/ipt.rules")" = 3
check "iptables: one jump from INPUT, for the port" grep -qFx 'INPUT -p tcp --dport 28087 -j RETROBOX-MOBILE' "${WORK}/fw/ipt.rules"
run open >/dev/null
check "iptables: a second open adds nothing" test "$(lines "${WORK}/fw/ipt.rules")" = 4
check "iptables: status is open" test "$(run status)" = "open iptables"
# a reboot: the rules are gone and the state stays
rm -f "${WORK}/fw/ipt.rules" "${WORK}/fw/ipt.chains"
run restore >/dev/null
check "iptables: restore puts them back" test "$(lines "${WORK}/fw/ipt.rules")" = 4
run restore >/dev/null
check "iptables: a second restore adds nothing" test "$(lines "${WORK}/fw/ipt.rules")" = 4
run close >/dev/null
check "iptables: close takes the rules and the chain away" test "$(lines "${WORK}/fw/ipt.rules"):$(lines "${WORK}/fw/ipt.chains")" = 0:0
check "iptables: close forgets the state" test ! -e "${WORK}/state"
run restore >/dev/null
check "restore with no state does nothing" test "$(lines "${WORK}/fw/ipt.rules")" = 0
# ufw running: iptables is left alone
touch "${WORK}/fw/ufw"
run open >/dev/null
check "ufw wins over iptables" test "$(cat "${WORK}/state"):$(lines "${WORK}/fw/ipt.rules")" = ufw:0
run close >/dev/null

# without root and not for the tests, it refuses
check "refused without root" bash -c "! RETROBOX_MOBILE_NO_ROOT= '${TOOL}' open >/dev/null 2>&1 || [ \"\$(id -u)\" = 0 ]"
check "usage is an error" bash -c "! '${TOOL}' nothing >/dev/null 2>&1"
exit "${failed}"
