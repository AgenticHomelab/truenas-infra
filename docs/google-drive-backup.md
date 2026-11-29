# Google Drive offsite copy

The storage root can declare four additional native TrueNAS Cloud Sync tasks
in `storage/google_drive_backup.tf`. They copy the Garage dataset, Longhorn
backup files (including Vaultwarden's PVC backups), and the individual Immich
media and BorgWarehouse CSI datasets into separate folders in the operator's
Google Drive. Private source paths are supplied outside Git so each CSI child
dataset can receive its own temporary snapshot.

Tasks use `PUSH` with `COPY`, a temporary source ZFS snapshot, rclone crypt
content encryption, and visible filenames. `COPY` retains remote-only files,
but overwrites a remote file with the same name; it does not by itself promise
point-in-time retention. Keep existing backup destinations enabled and
unchanged until an isolated Google Drive restore has been demonstrated.

## Protected inputs and activation

The operator first creates and authorizes a Google Drive Cloud Sync credential
in the TrueNAS UI. OpenTofu receives only that credential's numeric ID, not its
OAuth token or client secret. The complete protected input set is:

- `google_drive_credential_id`: ID of the TrueNAS-native Google Drive credential.
- `google_drive_source_paths`: private `garage`, `longhorn`, `immich_media`,
  and `borgwarehouse` ZFS dataset mount paths. Confirm the CSI handles and
  current used bytes, and supply each CSI child dataset itself rather than its
  shared parent so its temporary snapshot covers the selected application data.
- `google_drive_crypt_password` and `google_drive_crypt_salt`: independent
  recovery values, each at least 32 characters. They are sensitive ephemeral
  inputs and are not written to OpenTofu state.
- `google_drive_offsite_enabled`: remains `false` until the transfer plan,
  Drive capacity, key custody and initial copy are approved.

Without a credential ID no Google Drive task is planned. Supplying the ID
requires all four source paths and both crypt values together. Creating the
tasks leaves them disabled. The schedules are staggered from 04:00 through
07:00 TrueNAS-local time; confirm they follow the corresponding local backup
jobs before activation.

## Recovery gates

1. Review a locked, refreshing OpenTofu plan from the existing storage state and
   verify that it only adds the four disabled tasks. Do not migrate state or
   change existing WebDAV tasks, Longhorn backup coverage, snapshots or
   destinations.
2. Keep the crypt password and salt in independent recovery custody outside
   TrueNAS and Google Drive. Loss of either value prevents decryption.
3. Start with a small non-production source and verify Google Drive copy,
   decrypt, and isolated restore. Then check application integrity and, for
   Immich, restore media together with its CNPG database. Test Vaultwarden from
   a copied Longhorn backup before relying on the Drive copy.
4. Retain current destinations until those isolated recovery tests pass and a
   separate operator approves any later destination retirement.

No credential, plan against production state, apply or transfer is authorized
by this source change. Successful sync is not proof of an application restore.
