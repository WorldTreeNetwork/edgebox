#!/usr/bin/env bash
set -Eeuo pipefail

IMAGE_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
PROJECT_ROOT=$(cd -- "$IMAGE_DIR/../../.." && pwd)
export IMAGE_DIR PROJECT_ROOT
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
export WORK_DIR="$scratch/work" OUTPUT_DIR="$scratch/on builder"
export BASE_IMAGE_RELEASE=fixture BASE_IMAGE_ARCH=arm64 BASE_IMAGE_URL=https://example.invalid/base
export BASE_IMAGE_SHA256=fixture EDGEBOX_PROFILES=core
export EDGEBOX_SSH_PUBLIC_KEY=embedded-fixture
mkdir -p "$WORK_DIR" "$OUTPUT_DIR" "$scratch/received"
printf 'portable test image\n' > "$WORK_DIR/source.img"
printf '%s\n' "$WORK_DIR/source.img" > "$WORK_DIR/work-image.path"
bash "$IMAGE_DIR/phases/60-package-image.sh"
mv "$OUTPUT_DIR" "$scratch/removed-builder"
mv "$scratch/removed-builder/"* "$scratch/received/"
cd "$scratch/received"
image=edgebox-fixture-arm64.img.xz
sha256sum --check "$image.sha256"
grep -Fxq "image=$image" "$image.manifest"
grep -Fxq "image_sha256=$(awk '{print $1}' "$image.sha256")" "$image.manifest"
grep -Fxq 'ssh_enrollment=embedded' "$image.manifest"
# Nothing should reach even a local fixture when enrollment is private.
mkdir fake
printf '#!/bin/sh\ntouch sent\nexit 1\n' > fake/curl
chmod +x fake/curl
if PATH="$PWD/fake:$PATH" "$IMAGE_DIR/bin/publish-blob" "$image" 2>refusal; then exit 1; fi
grep -q 'boot-time owner enrollment' refusal
test ! -e sent
sed 's/ssh_enrollment=embedded/ssh_enrollment=boot/' "$image.manifest" > public
mv public "$image.manifest"
printf 'damaged' >> "$image"
if PATH="$PWD/fake:$PATH" "$IMAGE_DIR/bin/publish-blob" "$image" 2>refusal; then exit 1; fi
grep -q 'boot-time owner enrollment' refusal
test ! -e sent
if sha256sum --check "$image.sha256" >/dev/null 2>&1; then
  printf 'damaged artifact passed verification\n' >&2
  exit 1
fi
