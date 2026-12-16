#!/bin/bash
# Behaviour test for hardened-server/userdata.sh: runs it as root in a throwaway container with stub
# package, service and AIDE commands, then checks the AIDE baseline, the daily check and the log file.
# A second run with a failing package update checks that the other steps still run, the failure is
# logged and the script exits non-zero without the reboot.
# Usage: tests/userdata-test.sh [repo dir]   (needs docker; USERDATA_TEST_IMAGE, default digtvbg.com:6000/home/ubuntu:latest)
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
IMG=${USERDATA_TEST_IMAGE:-digtvbg.com:6000/home/ubuntu:latest}
command -v docker >/dev/null || { echo 'FAIL userdata-test: docker not installed'; exit 1; }
# run_case ok|yum-fails
run_case() {
  timeout 300 docker run --rm -i --network none -v "$R/hardened-server/userdata.sh:/userdata.sh:ro" "$IMG" \
    bash -s -- "$1" <<'IN' 2>&1
set -u
CASE=$1
S=/stubs; L=/calls.log; mkdir -p $S /etc/selinux /etc/cron.daily /var/lib/aide
echo 'SELINUX=permissive' >/etc/selinux/config
for c in setenforce systemctl update-crypto-policies reboot; do
  printf '#!/bin/sh\necho "%s $*" >>%s\n' "$c" "$L" >"$S/$c"
done
cat >"$S/yum" <<EOF
#!/bin/sh
echo "yum \$*" >>$L
[ "$CASE" = yum-fails ] && [ "\$1" = update ] && exit 1
exit 0
EOF
cat >"$S/aide" <<'EOF'
#!/bin/sh
echo "aide $*" >>/calls.log
[ "$1" = --init ] && echo db >/var/lib/aide/aide.db.new.gz
exit 0
EOF
chmod +x $S/*
PATH=$S:$PATH timeout 60 bash /userdata.sh </dev/null >/dev/null 2>&1
rc=$?
sleep 1
fail=0
chk() { if eval "$1"; then echo "PASS $CASE: $2"; else echo "FAIL $CASE: $2"; fail=1; fi; }
chk 'grep -qx "SELINUX=enforcing" /etc/selinux/config' 'SELinux set to enforcing'
chk 'grep -qx "aide --init" $L' 'AIDE baseline created (aide --init)'
chk '[ -s /var/lib/aide/aide.db.gz ] && [ ! -e /var/lib/aide/aide.db.new.gz ]' 'AIDE baseline moved to aide.db.gz'
chk 'grep -n "" $L | grep -E "aide --init" | cut -d: -f1 | { read -r a; b=$(grep -n "yum remove" $L | cut -d: -f1); [ "$a" -gt "$b" ]; }' 'AIDE baseline after the last package change'
chk '[ -x /etc/cron.daily/aide-check ] && grep -q "aide --check" /etc/cron.daily/aide-check' 'daily AIDE check installed'
chk 'grep -qx "systemctl enable --now crond" $L' 'crond enabled and started'
chk 'grep -qx "systemctl disable sshd" $L && grep -qx "yum remove -y openssh-server" $L' 'SSH server disabled and removed'
chk 'grep -qx "update-crypto-policies --set DEFAULT" $L' 'DEFAULT crypto policy set'
chk 'grep -q userdata-start /var/log/userdata.log' 'output logged to /var/log/userdata.log'
if [ "$CASE" = ok ]; then
  chk '[ "$rc" -eq 0 ] && grep -q userdata-end /var/log/userdata.log' 'script ran to the end (rc 0, userdata-end)'
  chk '[ "$(tail -1 $L)" = "reboot " ]' 'reboot is the last step'
else
  chk '[ "$rc" -ne 0 ]' "a failed step makes the script exit non-zero (rc $rc)"
  chk 'grep -q "^userdata-failed: yum update -y (rc 1)" /var/log/userdata.log && ! grep -q userdata-end /var/log/userdata.log' 'the failed step is logged, no userdata-end'
  chk '! grep -q "^reboot" $L' 'no reboot after a failed step'
fi
exit $fail
IN
}
fail=0
for c in ok yum-fails; do
  out=$(run_case "$c")
  rc=$?
  printf '%s\n' "$out"
  [ "$rc" -eq 0 ] || fail=1
done
if [ "$fail" -eq 0 ]; then echo 'PASS userdata-test'; else echo 'FAIL userdata-test'; fi
exit "$fail"
