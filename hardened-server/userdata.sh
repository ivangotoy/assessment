#!/bin/bash
# Runs once on the first boot. Output goes to /var/log/userdata.log and the cloud-init log.
# Every step runs even when an earlier one failed, so a failed boot still gets all the hardening that
# works. Any failed step ends the script with userdata-failed and exit 1 instead of the reboot, so
# cloud-init reports the failure.
exec > >(tee -a /var/log/userdata.log) 2>&1
failed=()
# step <command...>: run one step, record it when it fails
step() {
  "$@" || failed+=("$* (rc $?)")
}
aide_daily_check() {
  cat >/etc/cron.daily/aide-check <<'EOF' && chmod 0755 /etc/cron.daily/aide-check
#!/bin/sh
/usr/sbin/aide --check >>/var/log/aide-check.log 2>&1
EOF
}
echo "userdata-start"
step yum update -y
step yum upgrade -y
step yum install -y ansible git nginx aide cronie cronie-anacron
step sed -i 's/SELINUX=permissive/SELINUX=enforcing/g' /etc/selinux/config
step setenforce 1
step systemctl enable nginx
step systemctl start nginx
step update-crypto-policies --set DEFAULT
step systemctl disable sshd
step systemctl stop sshd
step yum remove -y openssh-server
# AIDE: baseline after the last package change, then a daily check through cron.
step systemctl enable --now crond
step aide --init
step mv -f /var/lib/aide/aide.db.new.gz /var/lib/aide/aide.db.gz
step aide_daily_check
if [ "${#failed[@]}" -ne 0 ]; then
  printf 'userdata-failed: %s\n' "${failed[@]}"
  exit 1
fi
echo "userdata-end"
reboot
