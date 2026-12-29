# Private noncredential inputs for the public TrueNAS source

The TrueNAS resource implementation remains in this repository. Approved
production-specific endpoint and Cloud Backup values are held in the private
`AgenticHomelab/homelab-secrets` repository. Existing root inputs include:

- `config/truenas/storage.tfvars`: `truenas_api_endpoint`,
  `cloud_backup_webdav_url`, `cloud_backup_webdav_user`,
  `borgwarehouse_source_path`, Phase 1 WebDAV disable switches
  (`borgwarehouse_webdav_enabled`, `garage_offsite_enabled`,
  `immich_media_offsite_enabled`, `longhorn_backup_offsite_enabled`), and
  declarative Google Drive offsite task definitions
  (`google_drive_offsite_enabled`, `google_drive_credentials_id`,
  `google_drive_offsite_tasks`).
- `config/truenas/identities.tfvars`: `truenas_api_endpoint`.

The new virtualization root's inputs belong in
`config/truenas/virtualization.tfvars`: `truenas_api_endpoint`,
`truenas_api_key_file`, `vm_storage_dataset`, `vm_network_bridge`,
`ubuntu_installer_iso_path`, and any reviewed resource-size overrides. Add this
private map after its noncredential values are verified against the live
TrueNAS host.

The runner VM's host inventory and repository-level registrations belong in
`config/truenas/github-runner-inventory.yml` and
`config/truenas/github-runner-instances.yml`. These files contain private
network/repository metadata and environment-variable names only; registration
token values remain transient controller environment values.

The ACME root already accepts its API hostname and protected provider endpoint
as runtime inputs. None of the existing roots changes its OCI S3 backend,
resource address, provider version, or native lock policy here.

Example for an **explicitly authorized**, protected operator/runner checkout:

```sh
tofu -chdir=storage plan \
  -var-file=/approved/private/checkout/config/truenas/storage.tfvars
```

Existing complete protected root-specific tfvars, Vault-selected password,
API key files, independent S3 backend selectors and execution identities must
remain supplied independently. Preserve the approved Garage activation flags
and independently held crypt inputs as part of the complete storage inputs.
Do not log, commit or redistribute credential values. Sensitive provider configuration, including the legacy WebDAV credential, may
be present in protected state; sensitivity marking alone does not prevent
persistence. The Garage crypt password and salt (`encryption_password`,
`encryption_salt`) use ephemeral inputs and write-only provider fields so they
never enter Git or state. The Google Drive OAuth credential uses a hybrid model:
TrueNAS creates and refreshes it natively via a one-time UI "Log in to Provider"
login, and OpenTofu references only its non-secret numeric ID
(`google_drive_credentials_id`) so zero Google OAuth secrets exist in Git, OCI
Vault, or OpenTofu state. See
[Google Drive backup migration](google-drive-backup.md) for the one-time UI
bootstrap and Phase 2 Hetzner retirement checklist. OCI Vault stays the authority for
stable credentials. The private source does not trigger live reconciliation.

The operator workstation uses the public ACME and identities roots and is the
intended execution owner for the new virtualization root. Hermes uses the
public storage root. Operator-reported acceptance confirmed
matching original backends and lineages and locked, refreshing no-change
plans for all three roots. Former private repositories are historical archives. Recover from current
repository history, original backend selectors and independently protected
inputs, not an old checkout.

Any future source switch requires complete private inputs, the existing
credential authorities and original backend and lock settings, with a
reviewed rollback and independent recovery path. Off-host restoration and
Vaultwarden recovery-copy retrieval remain unverified. Apply, import,
credential rotation and state migration require separate authorization.
