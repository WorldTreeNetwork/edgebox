#!/usr/bin/env bash
set -Eeuo pipefail
source /usr/local/lib/edgebox/common.sh

hostnamectl set-hostname "$EDGEBOX_HOSTNAME"
ln -snf "/usr/share/zoneinfo/$EDGEBOX_TIMEZONE" /etc/localtime
printf '%s\n' "$EDGEBOX_TIMEZONE" > /etc/timezone
/usr/local/sbin/edgebox-ssh-access
systemctl reset-failed ssh.service || true
systemctl enable ssh
systemctl restart ssh

if ! grep -q "^${EDGEBOX_LOCALE} " /etc/locale.gen; then
  printf '%s UTF-8\n' "$EDGEBOX_LOCALE" >> /etc/locale.gen
fi
locale-gen "$EDGEBOX_LOCALE"
update-locale LANG="$EDGEBOX_LOCALE"
printf '%s\n' "$EDGEBOX_KEYMAP" > /etc/default/keyboard.edgebox
