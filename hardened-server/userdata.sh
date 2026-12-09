#!/bin/bash
# Runs once on the first boot. Output goes to /var/log/userdata.log and the cloud-init log.
exec > >(tee -a /var/log/userdata.log) 2>&1
echo "userdata-start"
yum update -y
yum upgrade -y
yum install -y ansible git nginx aide cronie cronie-anacron
sed -i 's/SELINUX=permissive/SELINUX=enforcing/g' /etc/selinux/config
setenforce 1
systemctl enable nginx
systemctl start nginx
update-crypto-policies --set DEFAULT
systemctl disable sshd
systemctl stop sshd
yum remove -y openssh-server
# AIDE: baseline after the last package change, then a daily check through cron.
systemctl enable --now crond
aide --init
mv -f /var/lib/aide/aide.db.new.gz /var/lib/aide/aide.db.gz
cat >/etc/cron.daily/aide-check <<'EOF'
#!/bin/sh
/usr/sbin/aide --check >>/var/log/aide-check.log 2>&1
EOF
chmod 0755 /etc/cron.daily/aide-check
echo "userdata-end"
reboot
