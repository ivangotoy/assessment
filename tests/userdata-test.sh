#!/bin/bash
# Behaviour test for hardened-server/userdata.sh: runs it as root in a throwaway container with stub
# package, service and AIDE commands, then checks the AIDE baseline, the daily check and the log file.
# Usage: tests/userdata-test.sh [repo dir]   (needs docker; USERDATA_TEST_IMAGE, default ubuntu:24.04)
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
IMG=${USERDATA_TEST_IMAGE:-ubuntu:24.04}
command -v docker >/dev/null || { echo 'SKIP userdata-test: docker not installed'; exit 0; }
out=$(timeout 300 docker run --rm -i --network none -v "$R/hardened-server/userdata.sh:/userdata.sh:ro" "$IMG" bash -s <<'IN' 2>&1
set -u
S=/stubs; L=/calls.log; mkdir -p $S /etc/selinux /etc/cron.daily /var/lib/aide
echo 'SELINUX=permissive' >/etc/selinux/config
for c in yum setenforce systemctl update-crypto-policies reboot; do
  printf '#!/bin/sh\necho "%s $*" >>%s\n' "$c" "$L" >"$S/$c"
done
cat >"$S/aide" <<'EOF'
#!/bin/sh
echo "aide $*" >>/calls.log
[ "$1" = --init ] && echo db >/var/lib/aide/aide.db.new.gz
exit 0
EOF
chmod +x $S/*
PATH=$S:$PATH timeout 60 bash /userdata.sh </dev/null >/dev/null 2>&1 || echo "userdata.sh rc=$?"
sleep 1
fail=0
chk() { if eval "$1"; then echo "PASS $2"; else echo "FAIL $2"; fail=1; fi; }
chk 'grep -qx "SELINUX=enforcing" /etc/selinux/config' 'SELinux set to enforcing'
chk 'grep -qx "aide --init" $L' 'AIDE baseline created (aide --init)'
chk '[ -s /var/lib/aide/aide.db.gz ] && [ ! -e /var/lib/aide/aide.db.new.gz ]' 'AIDE baseline moved to aide.db.gz'
chk 'grep -n "" $L | grep -E "aide --init" | cut -d: -f1 | { read -r a; b=$(grep -n "yum remove" $L | cut -d: -f1); [ "$a" -gt "$b" ]; }' 'AIDE baseline after the last package change'
chk '[ -x /etc/cron.daily/aide-check ] && grep -q "aide --check" /etc/cron.daily/aide-check' 'daily AIDE check installed'
chk 'grep -qx "systemctl enable --now crond" $L' 'crond enabled and started'
chk 'grep -q userdata-start /var/log/userdata.log && grep -q userdata-end /var/log/userdata.log' 'output logged to /var/log/userdata.log'
chk '[ "$(tail -1 $L)" = "reboot " ]' 'reboot is the last step (the script ran to the end)'
exit $fail
IN
)
rc=$?
printf '%s\n' "$out"
if [ "$rc" -eq 0 ]; then echo 'PASS userdata-test'; else echo "FAIL userdata-test rc=$rc"; fi
exit "$rc"
