# Blob Door integration evidence

Checked 2026-12-23 against Mjolnir e983365a, Recrypt d9e288d and this
checkout. Revalidate the host and Pi before installing a provider. This is
an integration record. The Edgebox application still has no personal storage
port or delegated file access.

## Which interface to use

| Interface            | Observed contract                                                                                                                      | Edgebox use                                                                       |
| -------------------- | -------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| Guest Blob Door      | Overlay PUT, GET and HEAD at `/storage/blob/b3/{hash}`. Any guest with a hash can read it. Separate guest-controlled `.obao`           | Legacy CI only. Never expose this port to browsers or use it for personal files   |
| Managed read gateway | Raw GET and HEAD plus `/storage/proof/v1/b3/{hash}?length=L&start=S&end=E`. Local test fixtures pass. Production is disabled           | Use the signed resolver and proof-aware client once qualified                     |
| Publication catalog  | Signed authority, release and head. Retained version URLs and withdrawal. Local journal tested, production journal authority undecided | Pin the namespace out of band and keep rollback checkpoints on persistent storage |
| Private reads        | Holder-bound profile proposed. No deployed grant path                                                                                  | Refuse until adopted. No fallback to legacy or public reads                       |

The storage key is the Bitcoin-base58 encoding of the 32-byte BLAKE3 root
of the stored bytes. Encryption happens above storage. For personal data the
stored bytes must be ciphertext. A trusted source must bind the root, length
and wrapped key. A hash or provider address is insufficient authorization.

## Downloads and recovery

Use one immutable pin for the operation. Split half-open byte ranges at 16 KiB
group boundaries, up to 16 MiB per proof. The final group may end at the
pinned length. Never round an access grant outward. Recrypt's proof-bearing
decryption API accepts at most 1 MiB per call. It can trim a requested slice
within an already authorized proof window. An ordinary HTTP range response
provides no proof.

A new whole-file transfer checks its journal on open, requests only missing
windows, and verifies the final root before atomically publishing. For a
signed release, check SHA-256 and release availability too. Keep the state
directory private. A writer with the same local identity can tamper with a
journal. Use fresh proofs for standalone partial output. Refuse a changed
release, rollback, invalid proof, missing authority or exhausted budget.
Never splice two versions of `latest`. Permanent URLs support ordinary
resume. A mutable alias requires a matching strong validator for resume.

## Durability boundaries

B2 remains the canonical store. A verified cache entry does not count as
a durable replica. Hold an explicit pin until a replacement is verified and
durable. Count independent failure domains, rejecting duplicate placement.
Deletion must invalidate serving and repair permission even after an offline
node returns. Withdraw a publication without deleting other owners' copies.
The production reclaim, offline grant and conflict policies have not been
qualified. Do not rely on this path for irreplaceable data.

## Pi resource gate

An SSH check of the configured `raspi` alias could not resolve its hostname.
The historically documented 192.168.0.90 address timed out. The current
device, available RAM, SSD mount and cgroup enforcement are unknown.

On the Mac the sparse sink measured 19.3 MB peak for a 4 GiB synthetic
transfer with one 16 MiB window. On isolated aarch64 Linux the 1 GiB index
repair added 556 KiB of sampled process RSS with a generated source. These
are reference measurements only. No minimum supported Pi configuration
has been established.

Before a pilot, confirm the Pi model, free memory under normal services,
cgroup enforcement, and that the approved SSD is mounted. Fail closed if
the mount is absent. Test with disposable ciphertext and one 1 MiB window.
Budget the data size, a 32-byte journal record per 16 KiB, a 64-byte index
pair per internal node, and space for repair. Measure peak memory, disk
writes, free space and restore time across power loss and disconnection.
Keep storage credentials out of the image, application routes and guests.

## Implementation references

- [Storage decision](https://github.com/WorldTreeNetwork/mjolnir/blob/e983365a/docs/decisions/0023-verified-blob-downloads.md)
- [CLI and state directory](https://github.com/WorldTreeNetwork/mjolnir/blob/e983365a/native/mjolnir_blob_cli/README.md)
- [Local and Linux qualification](https://github.com/WorldTreeNetwork/mjolnir/blob/e983365a/openspec/changes/add-verified-blob-downloads/evidence/linux-client.md)
- [Recrypt proof windows](https://github.com/identikey/recrypt/blob/d9e288d/crates/recrypt-core/src/hybrid/proof.rs)

## Signed release rehearsal

The `[publish.edgebox]` target expects exactly one image, portable checksum
and manifest produced by the image build. The isolated signing job must use
a trusted copy of the target configuration and accept only those three
artifacts from the builder. Never take a signer or service URL from a build.

```sh
mj publish plan edgebox --offline --non-interactive \
  -i "file:$CI_SIGNER_PATH" --namespace "$OWNER_NAMESPACE" \
  --authority "$AUTHORITY_RECORD" --version "$VERSION" \
  --build "$BUILD" --commit "$COMMIT"
```

Use a disposable identity for rehearsal. The plan signs locally. It cannot
move the public head. A production owner has yet to be provisioned. Follow
the [operator runbook](https://github.com/WorldTreeNetwork/mjolnir/blob/main/docs/runbooks/blob-production.md)
before enabling the signing job.
