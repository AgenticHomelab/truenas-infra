# Garage backup protection

This guide describes the reusable desired-state boundaries implemented in
`storage/garage_backup.tf`. It does not include private infrastructure
addresses, encryption material, recovery commands for a live system or
evidence of a successful production restoration.

## Ownership and safeguards

The native TrueNAS application owns the Garage configuration, engine-specific
metadata database, bucket identity, data layout and mutable application state.
OpenTofu declares only a bounded native snapshot policy and optional
encrypted Cloud Sync tasks. Do not import the application's mutable dataset
or manage its lifecycle as a replaceable OpenTofu resource.

The additive `garage_backup` snapshot policy defaults to disabled and
uses `prevent_destroy`. Preserve the accepted protected activation inputs
when recovering an existing execution root; do not substitute public defaults. Existing snapshot-task maps must be supplied in
full from protected inputs: never replace the production map with an empty
or Garage-only map. The transfer has a *separate* enable switch and cannot
be enabled without the snapshot-policy switch.

## Crypt and offsite transfer

The legacy Garage Cloud Sync task reuses the existing WebDAV credential by
reference and is separate from the BorgWarehouse task in
`storage/cloud_backup.tf`. During Phase 1 of the Google Drive migration, both
legacy WebDAV tasks remain preserved in state with `prevent_destroy = true` and
are paused declaratively (`enabled = false`) while replacement encrypted
Google Drive tasks run from `storage/google_drive_offsite.tf` against a
one-time UI-managed TrueNAS Google Drive credential referenced only by its
non-secret numeric ID (`google_drive_credentials_id`; see
[Google Drive offsite backup migration](google-drive-backup.md)). The approved
Garage rclone crypt password and salt are ephemeral, sensitive runtime inputs
and never enter Git or state. The optional WebDAV user-data tasks and the
declarative Google Drive tasks reuse this same pair; enabling them expands its
decryption scope rather than creating a second key pair. Keep the pair in
independent recovery custody that survives complete NAS loss, and verify that
the custodian can retrieve it without TrueNAS.

The transfer is an encrypted PUSH with SYNC semantics. A completed SYNC
removes destination files absent from the source. It is **not atomic**:
interruption can leave a mixed view of engine-specific metadata DB/journal
files and data blocks, and can overwrite the previous offsite recovery point.
Content encryption does not make the copy transactionally consistent; file
paths may remain visible when filename encryption is off.

## Optional user-data copies (proposal)

`storage/user_data_offsite.tf` defines separately controlled Immich-media and
Longhorn-backup copies to dedicated existing Nextcloud folders. The task
resources use `count = 0` while their input flags are false, so the default
plan creates no new Cloud Sync task records. Source paths come only from the
private storage inputs; BorgWarehouse remains unchanged.

If separately approved, the two tasks reuse this same ephemeral Garage
crypt pair rather than creating another key. This reduces key-management
burden but expands that pair's decryption scope to the additional datasets.
They use the same PUSH/SYNC mechanics and therefore inherit the deletion and
partial-update caveats above. The draft schedule staggers Garage at 05:00,
Immich at 06:00 and Longhorn at 07:00 Helsinki, after the observed daily
backup window and without starting the two new copies alongside Garage. These
are candidates, not an approved production schedule. Before activation, confirm
current destination headroom, key custody and acceptance of the initial
full-copy load. After a successful copy, use selective isolated recovery
verification as available; exhaustive restore testing and immutable storage
are not activation prerequisites.

## Approval and verification gates

1. Confirm the original three independent OpenTofu S3 backend keys,
   native locks, state lineages, selected resource identities and complete
   protected root inputs. Offline validation is not proof of live equivalence.
2. Independently verify source ownership, destination access/capacity,
   encryption-key recovery custody and an isolated restore destination.
3. Require separately approved locked, refreshing plans before native
   snapshot creation or enabling offsite transfer. Do not run apply, import,
   state migration or force-unlock as part of source publication.
4. Stage the snapshot policy before considering the separate transfer
   activation. Inspect the complete plan and the unchanged existing task
   maps and credentials at each gate.
5. Require an independently checked, isolated restoration with application
   integrity validation before claiming the offsite copy is recoverable.
   Object replication, ZFS snapshots, encrypted copies and successful
   restorations are different assurance levels.

An unverified successful transfer is never proof of restoration safety.
Retain original data, native tasks, state and off-host recovery credentials
until a separately approved rollback and retirement plan is accepted.
