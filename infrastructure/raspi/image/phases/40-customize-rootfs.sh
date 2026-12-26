#!/usr/bin/env bash
set -Eeuo pipefail
[[ ${1:-} == --dry-run ]] && DRY_RUN=true
source "$IMAGE_DIR/lib/common.sh"

if is_true "${DRY_RUN:-false}"; then
  log "would inject common and selected profile overlays plus first-boot configuration"
  exit 0
fi
require_root
root_mount=$(<"$WORK_DIR/root-mount.path")
boot_mount=$(<"$WORK_DIR/boot-mount.path")

rsync -a "$IMAGE_DIR/rootfs/common/" "$root_mount/"
IFS=',' read -ra profiles <<< "$EDGEBOX_PROFILES"
for profile in "${profiles[@]}"; do
  [[ -d "$IMAGE_DIR/rootfs/$profile" ]] || die "unknown or missing profile overlay: $profile"
  if [[ "$profile" == pxe && ! -f "$IMAGE_DIR/rootfs/pxe/srv/tftp/ipxe.efi" ]]; then
    die "PXE profile is not releasable until a pinned ipxe.efi artifact is staged"
  fi
  rsync -a "$IMAGE_DIR/rootfs/$profile/" "$root_mount/"
done

# The stock image hostname is raspberrypi. First boot runs only after
# network-online, so the first DHCP request would keep that name unless it
# is written here.
printf '%s\n' "$EDGEBOX_HOSTNAME" > "$root_mount/etc/hostname"
if [[ -f "$root_mount/etc/hosts" ]] && grep -qE '^127\.0\.1\.1[[:space:]]' "$root_mount/etc/hosts"; then
  sed -i -E "s/^(127\\.0\\.1\\.1[[:space:]]+).*/\\1${EDGEBOX_HOSTNAME}/" "$root_mount/etc/hosts"
else
  printf '127.0.1.1\t%s\n' "$EDGEBOX_HOSTNAME" >> "$root_mount/etc/hosts"
fi

install -d -m 0700 "$root_mount/etc/edgebox"
install -m 0600 "$IMAGE_DIR/config/defaults.env" "$root_mount/etc/edgebox/defaults.env"
install -m 0600 "$CONFIG_FILE" "$root_mount/etc/edgebox/site.env"
printf '%s\n' "$EDGEBOX_PROFILES" > "$root_mount/etc/edgebox/profiles"
chmod 0600 "$root_mount/etc/edgebox/profiles"

# Retain a non-secret copy on bootfs for recovery/inspection. The validator
# rejects private-key and password-shaped fields from site configuration.
install -d -m 0755 "$boot_mount/edgebox"
sed -E '/(PRIVATE_KEY|PASSWORD|TOKEN|SECRET)=/Id' "$CONFIG_FILE" > "$boot_mount/edgebox/site.env"
chmod 0644 "$boot_mount/edgebox/site.env"
if [[ "$EDGEBOX_SSH_PUBLIC_KEY" == boot ]]; then
  printf '%s\n' 'Before first boot, copy one SSH public key to edgebox/owner.pub.' \
    'Use a .pub file, never a private key. Do not edit site.env.' > "$boot_mount/edgebox/README.txt"
fi

ln -sf /etc/systemd/system/edgebox-first-boot.service \
  "$root_mount/etc/systemd/system/multi-user.target.wants/edgebox-first-boot.service"
install -d -m 0755 "$root_mount/etc/systemd/system/sysinit.target.wants"
ln -sf /etc/systemd/system/edgebox-ssh-access.service \
  "$root_mount/etc/systemd/system/sysinit.target.wants/edgebox-ssh-access.service"
ln -sf /usr/lib/systemd/system/ssh.service \
  "$root_mount/etc/systemd/system/multi-user.target.wants/ssh.service"

# edgebox-ssh-access is the only host-key generator. The seal makes the next
# boot a first boot, which would also start the stock generators, and
# regenerate_ssh_host_keys deletes keys before it makes new ones. Mask them.
#
# systemd-firstboot also runs on that boot and prompts on the console for
# locale, keymap, and a root password. A headless box has no one to answer.
# Edgebox sets those itself and root stays locked.
# The pinned Lite base also offers an interactive account wizard and
# cloud-init bootfs provisioning. Neither may compete with owner.pub.
install -d -m 0755 "$root_mount/etc/cloud"
touch "$root_mount/etc/cloud/cloud-init.disabled"
rm -f "$root_mount/etc/ssh/sshd_config.d/rename_user.conf"
for unit in regenerate_ssh_host_keys.service sshd-keygen.service systemd-firstboot.service userconfig.service sshswitch.service; do
  rm -f "$root_mount/etc/systemd/system/"*.wants/"$unit"
  ln -sf /dev/null "$root_mount/etc/systemd/system/$unit"
done
