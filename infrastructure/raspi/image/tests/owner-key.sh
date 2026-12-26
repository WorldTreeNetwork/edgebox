#!/usr/bin/env bash
set -Eeuo pipefail
dir=$(cd -- "$(dirname "$0")/.." && pwd)
parse=$dir/rootfs/common/usr/local/sbin/edgebox-owner-key
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ssh-keygen -q -t ed25519 -N '' -f "$tmp/key"
valid=$(cut -d' ' -f1-2 "$tmp/key.pub")
[[ $("$parse" < "$tmp/key.pub") == "$valid" ]]
[[ $(printf '%s\r\n' "$valid" | "$parse") == "$valid" ]]
for bad in "" "ssh-ed25519 junk" "command=whoami $valid" "$valid"$'\n'"$valid" "$(cat "$tmp/key")"; do
  if printf '%s\n' "$bad" | "$parse" >/dev/null 2>&1; then
    echo 'invalid owner key accepted' >&2
    exit 1
  fi
done
grep -Fxq Requires=edgebox-ssh-access.service "$dir/rootfs/common/etc/systemd/system/ssh.service.d/edgebox.conf"
grep -Fxq Requires=edgebox-ssh-access.service "$dir/rootfs/common/etc/systemd/system/edgebox-first-boot.service"
enroll=$dir/bin/enroll-card
mkdir "$tmp/edgebox"
touch "$tmp/cmdline.txt" "$tmp/edgebox/site.env"
if "$enroll" "$tmp" "$tmp/key.pub" 2>/dev/null; then exit 1; fi
touch "$tmp/edgebox/README.txt"
if "$enroll" "$tmp" "$tmp/key" 2>/dev/null; then exit 1; fi
"$enroll" "$tmp" "$tmp/key.pub" >/dev/null
[[ $(<"$tmp/edgebox/owner.pub") == "$valid" ]]
if "$enroll" "$tmp" "$tmp/key.pub" 2>/dev/null; then exit 1; fi
