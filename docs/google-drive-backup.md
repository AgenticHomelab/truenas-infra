# Google Drive offsite backup migration

This guide documents the hybrid Google Drive Cloud Sync design in
`storage/google_drive_offsite.tf` and the two-phase cutover from legacy
Hetzner Nextcloud/WebDAV offsite backups. It contains no private dataset paths,
hostnames, live credential IDs, OAuth secrets, or recovery keys.

## Hybrid model and `truenas/truenas` v1.11.0 schema decision

Google Drive offsite backups intentionally separate OAuth credential lifecycle
from task management:

- **TrueNAS owns the Google Drive OAuth credential natively:** A one-time
  TrueNAS Web UI **Log in to Provider** flow creates and refreshes the Google
  Drive OAuth token natively inside TrueNAS. This avoids creating a custom
  Google Cloud OAuth app, avoids publishing public Branding/privacy URLs, keeps
  zero Google OAuth secrets in OCI Vault or OpenTofu state, and prevents
  `access_token` drift in `tofu plan`.
- **OpenTofu owns all Cloud Sync tasks declaratively:** `storage/google_drive_offsite.tf`
  accepts the non-secret numeric credential ID via `google_drive_credentials_id`
  (`number`, default `null`) and wires it directly into
  `truenas_cloudsync_task.google_drive_offsite[*].credentials` (which the
  `truenas/truenas` `1.11.0` schema defines as `type = number`, `required = true`).
- **Why `data.truenas_cloudsync_credentials` is intentionally NOT used:**
  Although `truenas/truenas` `1.11.0` exposes a `truenas_cloudsync_credentials`
  data source (lookup by `name`), its schema returns `provider_config` as a
  computed sensitive string ("JSON document of provider settings, as returned by
  the API"). OpenTofu persists data-source attributes into state even when
  marked `sensitive = true`, which would pull the live Google OAuth token into
  state and drift whenever TrueNAS refreshes the short-lived `access_token`.
  Passing the non-secret numeric ID via `google_drive_credentials_id` ensures
  OpenTofu never reads, writes, or drifts on Google OAuth tokens.
- **Write-only task encryption and structured bandwidth limits:**
  - `truenas_cloudsync_task` sets `encryption_password` and `encryption_salt`
    as write-only attributes reusing the existing ephemeral Garage rclone crypt
    pair (`garage_crypt_password`, `garage_crypt_salt`), triggered by
    `encryption_wo_version` (`google_drive_encryption_wo_version`), so crypt
    secrets never enter state or Git.
  - `bwlimit` is a list of `{ time = "HH:MM", bandwidth = <bytes_per_second> }`
    objects (matching the TrueNAS middleware API rather than rclone's CLI
    `"00:00,8M"` string syntax).

## One-time TrueNAS UI OAuth bootstrap

Perform the one-time Google Drive OAuth login in the TrueNAS Web UI before
enabling declarative tasks in OpenTofu:

1. **Create the credential in the TrueNAS Web UI:**
   - Open **Credentials → Backup Credentials → Cloud Sync Credentials → Add**.
   - Set **Name** (for example `Google Drive Offsite`) and select **Provider:
     Google Drive**.
   - Click **Log in to Provider**, sign in with the Google account that owns
     the 5 TB storage plan, grant Drive access, and save the credential.
   - TrueNAS stores the OAuth refresh/access tokens internally and refreshes
     expiring access tokens automatically.
2. **Read the non-secret numeric credential ID without printing tokens:**
   - On TrueNAS, query **only** the `id` and `name` fields (never omit
     `select`, so `provider` tokens and legacy WebDAV passwords are never
     printed to terminal output or logs):

     ```sh
     midclt call cloudsync.credentials.query '[]' '{"select": ["id", "name"]}'
     ```

   - Record the positive integer `id` corresponding to the new Google Drive
     credential.
3. **Configure private noncredential inputs (`homelab-secrets`):**
   - Set `google_drive_credentials_id = <id>` in the private
     `config/truenas/storage.tfvars` file (never commit live credential IDs to
     public `truenas-infra`).
   - Validation in `storage/google_drive_offsite.tf` fails closed if
     `google_drive_offsite_enabled = true` and `google_drive_offsite_tasks` is
     non-empty while `google_drive_credentials_id` is `null` or not a positive
     integer.
4. **Run a locked, refreshing plan before applying:**
   - Supply the existing required `storage/` runtime inputs (TrueNAS API key,
     retained Phase 1 legacy WebDAV password, and the ephemeral Garage rclone
     crypt pair) plus the private `config/truenas/storage.tfvars` overlay. No
     Google Drive OAuth environment variables or OCI Vault secrets are needed.
   - Run `tofu -chdir=storage plan` with native S3 locking enabled and confirm:
     - Legacy Hetzner `truenas_cloudsync_task.cloud_backup` and
       `truenas_cloudsync_task.garage_offsite` are updated in-place to
       `enabled = false` (never destroyed in Phase 1).
     - Zero `truenas_cloudsync_credentials` resources are created or modified
       for Google Drive.
     - The intended `truenas_cloudsync_task.google_drive_offsite[...]` entries
       are created with `credentials = <id>`.
     - Existing datasets, static NFS exports, and native snapshot tasks show
       zero unexpected changes.
5. **Re-authorizing later (if ever revoked):**
   - Normal `access_token` refreshes happen transparently inside TrueNAS with
     zero OpenTofu plan drift.
   - If Google ever revokes the refresh token, re-run **Log in to Provider** on
     the *same* existing Cloud Sync credential in the TrueNAS Web UI so its
     numeric ID stays unchanged and OpenTofu requires no changes.

## Shared OAuth client rate-limit expectations

TrueNAS's built-in **Log in to Provider** uses the shared TrueNAS/rclone OAuth
client rather than a private Google Cloud project client:

- **API query/metadata throttling:** Per-second Google Drive API query quotas
  are shared across users of the built-in OAuth client. On datasets with very
  large file counts, directory listings and metadata checks may encounter
  transient `403`/`429` rate-limit responses; rclone's built-in pacer retries
  these with exponential backoff, which can extend initial seed duration.
- **Mitigations built into the declarative tasks:** Keep per-task `transfers`
  modest (default `4`, or lower to `2` during heavy initial seeds), cap per-task
  bandwidth via `bwlimit`, stagger overnight schedules so tasks do not contend
  simultaneously, and stage initial multi-TB seeds sequentially.
- **Future escape hatch:** If sustained shared-client throttling ever becomes an
  operational bottleneck, the operator can switch only the UI-managed TrueNAS
  credential to a dedicated Google Cloud OAuth client without changing its
  numeric ID or modifying OpenTofu task state.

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
