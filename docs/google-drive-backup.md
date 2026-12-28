# Google Drive offsite backup migration

This guide documents the declarative Google Drive Cloud Sync design in
`storage/google_drive_offsite.tf` and the two-phase cutover from legacy
Hetzner Nextcloud/WebDAV offsite backups. It contains no private dataset paths,
hostnames, OAuth secrets, or recovery keys.

## Provider schema and state sensitivity (`truenas/truenas` v1.11.0)

The pinned `truenas/truenas` `1.11.0` provider exposes write-only secret
overlays on both resources:

- `truenas_cloudsync_credentials`:
  - `provider_config` (required JSON, marked sensitive) holds only non-secret
    metadata (`{"type":"GOOGLE_DRIVE"}` plus optional `"team_drive"`).
  - `provider_secrets_wo` (write-only JSON, never stored in state or read back
    on refresh) merges the ephemeral OAuth fields (`client_id`,
    `client_secret`, `token`) onto `provider_config` during create and whenever
    `provider_secrets_wo_version` (`google_drive_credentials_wo_version`) is
    incremented.
- `truenas_cloudsync_task`:
  - `encryption_password` and `encryption_salt` are write-only and reuse the
    existing ephemeral Garage rclone crypt pair (`garage_crypt_password`,
    `garage_crypt_salt`), triggered by `encryption_wo_version`
    (`google_drive_encryption_wo_version`).
  - `bwlimit` is a list of `{ time = "HH:MM", bandwidth = <bytes_per_second> }`
    objects (matching the TrueNAS middleware API rather than rclone's CLI
    `"00:00,8M"` string syntax).

Because both OAuth credentials and rclone crypt inputs use `ephemeral = true`
variables with write-only provider attributes, none of those secret values are
persisted in OpenTofu state or committed to Git.

## Zero-UI Google Drive OAuth bootstrap

Configure the Google Drive credential entirely through OCI Vault and OpenTofu
without creating or editing credentials in the TrueNAS Web UI:

1. **Create a dedicated Google Cloud OAuth 2.0 Desktop client:**
   - In Google Cloud Console, enable the **Google Drive API**.
   - Configure the OAuth consent screen and publish the app to **Production**
     (apps left in *Testing* mode expire refresh tokens after 7 days).
   - Create an **OAuth client ID** of type **Desktop app** and record its
     `client_id` and `client_secret`. Using a dedicated OAuth client avoids
     shared-client rate limiting during multi-TB backups.
2. **Mint the OAuth token locally with `rclone`:**
   - Run on a trusted operator workstation (never on CI or in shared logs):

     ```sh
     rclone authorize "drive" "<client_id>" "<client_secret>"
     ```

   - Complete the browser consent flow using the Google account that owns the
     5 TB storage plan.
   - Capture the JSON token blob printed between the `--->` and `<---` markers
     and verify it contains both `access_token` and `refresh_token`.
3. **Store OAuth material in OCI Vault (never in Git):**
   - Create/update dedicated OCI Vault secrets for `google_drive_client_id`,
     `google_drive_client_secret`, and `google_drive_token` (plus any scoped
     IAM read grant required by the approved execution host).
   - Retain independent off-host recovery custody for the OAuth client details
     and the shared rclone crypt password/salt pair.
4. **Run a locked, refreshing plan before applying:**
   - Export the three ephemeral runtime inputs only inside the execution
     process (`TF_VAR_google_drive_client_id`,
     `TF_VAR_google_drive_client_secret`, `TF_VAR_google_drive_token`) alongside
     existing required `storage/` runtime variables and the private
     `config/truenas/storage.tfvars` overlay from `homelab-secrets`.
   - Run `tofu -chdir=storage plan` with native S3 locking enabled and confirm:
     - Legacy Hetzner `truenas_cloudsync_task.cloud_backup` and
       `truenas_cloudsync_task.garage_offsite` are updated in-place to
       `enabled = false` (never destroyed in Phase 1).
     - `truenas_cloudsync_credentials.google_drive_offsite[0]` and the intended
       `truenas_cloudsync_task.google_drive_offsite[...]` entries are created.
     - Existing datasets, static NFS exports, and native snapshot tasks show
       zero unexpected changes.
5. **Rotate OAuth credentials later:**
   - Update the OCI Vault secret(s), increment
     `google_drive_credentials_wo_version`, and review/apply the resulting plan.

## Upload pacing (750 GiB / 24h limit)

Google Drive enforces an account-wide upload cap of **750 GiB per rolling 24
hours**. Exceeding it causes `userRateLimitExceeded` failures until the rolling
window resets.

- Configure per-task `bwlimit` using bytes per second:
  - `8388608` B/s (`8 MiB/s`) caps a single continuous task at **675 GiB / 24h**,
    leaving headroom below 750 GiB.
  - `4194304` B/s (`4 MiB/s`) caps a single continuous task at **337.5 GiB / 24h**
    when two large tasks may overlap during an initial multi-TB seed.
- Stagger task schedules across the overnight window after local backups finish,
  and stage initial multi-TB uploads sequentially (set `enabled = false` on
  lower-priority tasks or trigger initial runs one at a time) so overlapping
  first-time seeds do not exceed 750 GiB combined.
- Steady-state incremental runs transfer only daily deltas and normally finish
  well within their scheduled slot even with `bwlimit` enabled.

## Google Drive trash, quota, and recovery semantics

- **Trash counts against quota:** `PUSH` + `SYNC` removes destination files
  deleted or replaced on TrueNAS. By default, Google Drive moves deleted files
  into **Trash** for 30 days, and trashed items continue consuming the 5 TB
  quota until emptied or auto-purged. Keep comfortable quota headroom on
  high-churn datasets (such as Borg repositories, Garage blocks, and Longhorn
  backup blocks) and review Drive Trash if quota climbs unexpectedly.
- **Non-atomic SYNC semantics:** Every task snapshots its source ZFS dataset
  (`snapshot = true`) before transfer for a point-in-time filesystem view, but
  a `SYNC` transfer is not atomic across multi-file databases and can overwrite
  a prior offsite recovery point if interrupted.
- **Content encryption:** `encryption = true` with `filename_encryption = false`
  encrypts file contents via rclone crypt while keeping directory layout visible
  for targeted recovery inspection. Reusing `garage_crypt_password` and
  `garage_crypt_salt` keeps one shared recovery key pair across all offsite
  tasks; independent off-NAS custody of that pair is mandatory.
- **Verification boundary:** A passing OpenTofu plan/apply or a `SUCCESS` Cloud
  Sync run does not prove recoverability. Perform selective isolated decryption
  and restore checks before declaring offsite disaster recovery verified.

## Phase 2 Hetzner retirement checklist

Phase 1 intentionally keeps `truenas_cloudsync_credentials.cloud_backup`,
`truenas_cloudsync_task.cloud_backup`, and `truenas_cloudsync_task.garage_offsite`
in OpenTofu state with `lifecycle { prevent_destroy = true }` while pausing
transfers (`enabled = false`). Execute Phase 2 in a separate reviewed change
only after all prerequisites pass:

1. **Confirm full Google Drive seeding:** All active Google Drive Cloud Sync
   tasks have completed initial `PUSH`/`SYNC` runs with `SUCCESS` and no
   persistent rate-limit or auth errors.
2. **Verify isolated decryption and restore:** Pull a representative encrypted
   sample from Google Drive using the independently held rclone crypt password
   and salt (without relying on TrueNAS) and validate decrypted data integrity.
3. **Confirm monitoring coverage:** Hermes daily fleet health reflects the
   Google Drive tasks and 5 TB payload estimate without stale Hetzner alerts.
4. **Remove legacy Hetzner resources declaratively (separate PR):**
   - Remove `prevent_destroy = true` and the legacy WebDAV resources/variables
     from `storage/cloud_backup.tf`, `storage/garage_backup.tf`, and
     `storage/user_data_offsite.tf` (keeping the local `garage_backup` native
     ZFS snapshot policy intact).
   - Remove legacy WebDAV entries from `homelab-secrets/config/truenas/storage.tfvars`.
   - Review a locked, refreshing `tofu -chdir=storage plan` verifying that
     *only* the legacy Hetzner WebDAV credential/tasks are destroyed and all
     Google Drive tasks, datasets, NFS exports, and snapshot tasks remain
     unchanged.
5. **Decommission Hetzner account and secrets:**
   - Apply the reviewed Phase 2 plan.
   - Revoke the Hetzner Nextcloud WebDAV application password, retire the
     associated OCI Vault secret and IAM grant in a scoped OCI change, and
     cancel the Hetzner Storage Share subscription.
