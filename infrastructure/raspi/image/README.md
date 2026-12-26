# Edgebox Raspberry Pi image builder

This pipeline produces a customised Raspberry Pi OS Lite 64-bit image. It
downloads a checksum-pinned official base, operates only on a disposable copy,
injects an idempotent first-boot provisioner, removes unique identity, and
emits a compressed image with checksum and provenance manifest.

## Build host

A real build requires Linux and root, for loop devices and mounts. Install
`curl`, `ca-certificates`, `xz-utils`, `coreutils`, `fdisk` (for `sfdisk`),
`e2fsprogs`, `openssh-client`, and `rsync`. Partition tables are edited with `sfdisk` and mounted by byte
offset, so the host kernel does not need an MBR parser. That is what makes
the build run in a Mjolnir guest. macOS can run the static checks and
`--dry-run`, not the image lifecycle.

`mj spawn --target raspi-image` uses the defaults in the repo `mjolnir.toml`
(Ubuntu 24.04, 4096 MiB, DHCP, `core,apps`). Forgejo runs
`.forgejo/workflows/raspi-image.yml` on the same kind of guest. A committed
`config/site.env` is never required: without one, the build uses those
defaults and boot-time SSH key enrollment.

## Configure

`build-image` loads `config/defaults.env` first, then the file passed to
`--config`. The site file overrides one key at a time. Unknown keys are
rejected, so do not put passwords, tokens, or private keys in it.

```sh
cp infrastructure/raspi/image/config/site.example.env \
  infrastructure/raspi/image/config/site.env
```

`config/site.env` is a local file. Do not commit it. For a public build, use
`--config infrastructure/raspi/image/config/public.env`. For a dedicated
private image, set one SSH public key in the ignored site file. Only images
whose manifest declares boot enrollment can use the public publisher.

| Variable                                                                                                          | Default       | What it sets                                                                                                                                                             |
| ----------------------------------------------------------------------------------------------------------------- | ------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `EDGEBOX_HOSTNAME`                                                                                                | `edgebox`     | Written into `/etc/hostname` and `/etc/hosts` while the image is built, so the first DHCP lease already uses it. First boot also tells NetworkManager to send this name. |
| `EDGEBOX_USER`                                                                                                    | `edgebox`     | Account created on first boot, in group `sudo`, with passwordless sudo. SSH only.                                                                                        |
| `EDGEBOX_SSH_PUBLIC_KEY`                                                                                          | `boot`        | Accept one owner key from bootfs on initial enrollment, or set an explicit OpenSSH public key for a private build.                                                       |
| `EDGEBOX_TIMEZONE`                                                                                                | `Etc/UTC`     | `/etc/localtime`. The example file uses `America/Los_Angeles`.                                                                                                           |
| `EDGEBOX_LOCALE`                                                                                                  | `en_US.UTF-8` | Generated and set as `LANG`.                                                                                                                                             |
| `EDGEBOX_KEYMAP`                                                                                                  | `us`          | Recorded for the console keymap.                                                                                                                                         |
| `EDGEBOX_LAN_INTERFACE`                                                                                           | `eth0`        | Interface NetworkManager must already have a connection for.                                                                                                             |
| `EDGEBOX_NETWORK_MODE`                                                                                            | `dhcp`        | `dhcp` or `static`. A router reservation is the stable-address setup.                                                                                                    |
| `EDGEBOX_LAN_ADDRESS`                                                                                             | empty         | Required for `static`, with prefix, such as `192.168.0.90/24`.                                                                                                           |
| `EDGEBOX_LAN_GATEWAY`                                                                                             | empty         | Required for `static`.                                                                                                                                                   |
| `EDGEBOX_LAN_DNS`                                                                                                 | empty         | Required for `static`.                                                                                                                                                   |
| `EDGEBOX_LOCAL_DOMAIN`                                                                                            | `local`       | Local domain passed through to the provisioner.                                                                                                                          |
| `EDGEBOX_PROFILES`                                                                                                | `core,apps`   | Comma-separated. `core` and `apps` are usable. `pxe` stays gated until a pinned iPXE binary is added.                                                                    |
| `EDGEBOX_DATA_MOUNT`                                                                                              | `/Media`      | Mount point for an existing data filesystem. The provisioner never formats disks.                                                                                        |
| `EDGEBOX_DATA_UUID`                                                                                               | empty         | Optional UUID of that filesystem.                                                                                                                                        |
| `EDGEBOX_PXE_MODE`                                                                                                | `disabled`    | `disabled`, `tftp-only`, `proxy`, or `authoritative`.                                                                                                                    |
| `EDGEBOX_PXE_DHCP_START`, `EDGEBOX_PXE_DHCP_END`, `EDGEBOX_PXE_NETMASK`, `EDGEBOX_PXE_GATEWAY`, `EDGEBOX_PXE_DNS` | empty         | Required together when `EDGEBOX_PXE_MODE=authoritative`.                                                                                                                 |
| `EDGEBOX_ACKNOWLEDGE_DHCP_SERVER`                                                                                 | unset         | Must be `true` before an authoritative DHCP server is baked in.                                                                                                          |

## Enroll a public image

Check that the matching manifest says `ssh_enrollment=boot`. Earlier
images cannot use this procedure. Verify the checksum before flashing.
Use Raspberry Pi Imager with OS customization skipped. After flashing,
reinsert the card and copy one OpenSSH public key to the **bootfs**
partition before powering on. On macOS with the default volume name:

```sh
infrastructure/raspi/image/bin/enroll-card /Volumes/bootfs ~/.ssh/id_ed25519.pub
diskutil eject /Volumes/bootfs
```

Use the public `.pub` file only. Anyone who controls this file before
enrollment can obtain passwordless sudo. Keep the card in your custody.
The enrollment file accepts one key without options. A missing or invalid
key blocks SSH and provisioning. Power down, correct the file and reboot.
The boot partition's `site.env` is an inspection copy only.

After enrollment, replacing `owner.pub` has no effect. Manage
`~/.ssh/authorized_keys` over SSH and test a second session before removing
your original key. Keep a backup. Reflash if locked out. Never share an
already-booted card as a public image.

## Build

```sh
sudo infrastructure/raspi/image/bin/build-image \
  --config infrastructure/raspi/image/config/site.env
```

`--profile NAME` appends a profile without editing the site file. `--cache-dir`
chooses where the pinned Raspberry Pi OS Lite archive is stored. The default
cache is `$XDG_CACHE_HOME/edgebox/raspi` or `~/.cache/edgebox/raspi`.

Artifacts are written to `dist/raspi/`. The file is
`edgebox-<base release>-arm64.img.xz` plus `.sha256` and `.manifest`. Flash it
with Raspberry Pi Imager's **Use Custom** option, or write the decompressed
image to the card:

```sh
xz -dk -c dist/raspi/edgebox-2026-09-15-arm64.img.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

Check `lsblk` and use the USB microSD, not an internal disk. The image root
partition is a few gigabytes. The base image's `resize` flag in `cmdline.txt`
grows it to the card on first boot.

The CI workflow selects `config/public.env` explicitly. A private
build uses your configured key and ignores any boot partition key.

Forgejo publishes that image through the blob door. The bytes are
addressed by Blake3. The download host only streams the hashes named
in the latest pointer:

```text
https://downloads.vm.worldtree.network/edgebox/latest.img.xz
https://downloads.vm.worldtree.network/edgebox/latest
```

The compatibility service runs `serve/image-http` from
`/usr/local/libexec/edgebox-image-http` on the download host. Install it
alongside `serve/edgebox-image-http.service` independently of Mjolnir
release switches. Keep the pointer directory writable by the service user.
Check the public URL, byte length and SHA-256 after restarting the unit.

Profiles may be selected in `site.env` or appended on the command line. `core`
and `apps` are usable. The `pxe` profile is deliberately gated until a pinned,
checksummed custom iPXE binary and boot payload are added.

## Validate without building

```sh
infrastructure/raspi/image/tests/static.sh
infrastructure/raspi/image/bin/build-image \
  --config infrastructure/raspi/image/tests/fixtures/site.env \
  --dry-run
```

## First boot

`edgebox-ssh-access.service` runs from sysinit, before `sshd`. The image seal
deletes SSH host keys. Without keys, `sshd -t` exits 255 and the stock unit
does not restart it, so port 22 stays closed. The early unit creates the user,
writes `authorized_keys`, generates host keys, and only then lets `sshd`
start. It does not wait for `network-online`.

It is the only host-key generator. The seal writes `uninitialized` to
`/etc/machine-id`, as the stock image does, so the first boot is a systemd
first boot and a new machine ID is committed. That would also start the stock
`regenerate_ssh_host_keys.service` and `sshd-keygen.service`, so the build
masks both. It also masks `systemd-firstboot.service`, which would otherwise
wait at the console for a locale, keymap, and root password.

The image runs `edgebox-first-boot.service` after networking becomes ready.
Each step has its own completion marker, so a failed boot can resume safely.
The overall completion marker is written only after validation passes. Logs are
available through `journalctl -u edgebox-first-boot` and at
`/var/log/edgebox/first-boot.log`.

## Qualify the signing handoff

The manual `.forgejo/workflows/raspi-handoff.yml` workflow transfers a
640 MiB synthetic fixture, checksum and manifest between separate runner
jobs. It uses no signing key or site configuration. The verification job
does no checkout and executes no artifact. A passing run establishes that
the runner can carry this payload size. It does not establish that the two
jobs have separate trust boundaries. Check runner isolation and ensure the
publisher uses a trusted binary before provisioning any signing credential.

The package phase writes a basename in the checksum file. After moving all
three files together, verify the downloaded image from their new directory
using `sha256sum --check IMAGE.img.xz.sha256` with the actual filename.
The production workflow still uses the legacy publisher during qualification.

## Pi 5 first-boot acceptance

1. Use wired Ethernet on a trusted LAN with DHCP and internet. Leave the
   data SSD disconnected for the initial SD-only check unless a data UUID
   was explicitly configured.
2. Find the DHCP lease for `edgebox`. Connect as `edgebox`, not the user
   from an older Pi. Verify the new host fingerprint at the console where
   available. Do not blindly remove an existing known-host entry.
3. Check the following after network provisioning finishes:

   ```sh
   ssh edgebox@edgebox.local
   sudo journalctl -b -u edgebox-ssh-access -u edgebox-first-boot
   sudo cat /var/lib/edgebox/install-report.txt
   sudo test -f /var/lib/edgebox/first-boot.complete
   lsblk -f
   sudo docker ps
   ```

4. Reboot and verify the same host key and login, the expanded root
   partition and the expected application containers. Confirm the SSD is
   mounted with `findmnt --mountpoint /Media` before writing persistent
   data there. The default empty UUID does not mount or format anything.
5. Keep bootstrap services on the trusted LAN. Set up HTTPS and disable
   open registrations before storing real data. The Edgebox web app and
   storage pilot have separate deployment steps.

## Image readiness record, 2026-12-25

The public candidate from `9e4363c` uses the pinned September 15 ARM64
Lite base with DHCP, `core,apps`, and boot-time enrollment. Its raw disk
was customized and sealed in an Ubuntu Mjolnir VM. Compression and final
validation ran on macOS. The raw SHA-256 in the VM and after unpacking
the local artifact matched. Use the manifest and checksum shipped beside
each build. Rebuilding the same code can produce different bytes.

The Linux checks covered offset mounting and growth, enrollment with missing,
malformed and valid keys, a real SSH login inside an isolated test root,
and refusal of a second key substituted after enrollment. These checks used
a disposable Linux account and keys. The mounted Pi filesystem contained
no enrolled key or SSH host keys. The build disables the interactive Pi
user wizard and cloud-init to keep enrollment under Edgebox control.

The Ubuntu host's systemd verifier reported differences in the base OS
timesync and run-lock units and missing SSH manual pages. Verify actual
boot ordering, DHCP, root expansion, the application stack and reboot on
a Pi before promoting this candidate. Older downloads without the
`ssh_enrollment=boot` manifest field are unsuitable for this procedure.
