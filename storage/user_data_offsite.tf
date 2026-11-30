# Optional, separately enabled offsite file copies for high-value user data.
# These task flags default off; activation requires current quota/key-custody review.
# CSI owns the source datasets; this root owns only the Cloud Sync task records.

variable "immich_media_source_path" {
  description = "Private path to the existing Immich media CSI dataset; never declare the child dataset as a managed ZFS resource."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = (
      !var.immich_media_offsite_enabled ||
      (var.immich_media_source_path != null && startswith(var.immich_media_source_path, "/mnt/"))
    )
    error_message = "When Immich offsite is enabled, provide the exact private local mount path for its existing media dataset."
  }
}

variable "longhorn_backup_source_path" {
  description = "Private path to the existing Longhorn backup-target dataset; this task does not own or change the dataset or NFS export."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = (
      !var.longhorn_backup_offsite_enabled ||
      (var.longhorn_backup_source_path != null && startswith(var.longhorn_backup_source_path, "/mnt/"))
    )
    error_message = "When Longhorn offsite is enabled, provide the exact private local mount path for the existing backup target."
  }
}

variable "immich_media_offsite_enabled" {
  description = "Create the task only after approval of Nextcloud capacity, existing crypt-key reuse and the first full media transfer."
  type        = bool
  default     = false
  nullable    = false
}

variable "longhorn_backup_offsite_enabled" {
  description = "Create the task only after approval of Nextcloud capacity, existing crypt-key reuse and the initial full backup-target copy."
  type        = bool
  default     = false
  nullable    = false
}

resource "truenas_cloudsync_task" "immich_media_offsite" {
  count       = var.immich_media_offsite_enabled ? 1 : 0
  description = "Immich media encrypted offsite copy"
  path        = var.immich_media_source_path
  credentials = truenas_cloudsync_credentials.cloud_backup.id

  attributes = jsonencode({
    folder = "/backups/truenas/immich-media"
  })

  direction     = "PUSH"
  transfer_mode = "SYNC"
  enabled       = true
  schedule = {
    minute = "0"
    hour   = "06"
    dom    = "*"
    month  = "*"
    dow    = "*"
  }

  # TrueNAS snapshots the source before running hooks; this is filesystem-level,
  # not a paired Immich/PostgreSQL application-consistency guarantee.
  snapshot = true
  # Reuse the existing Garage crypt pair; this extends its recovery scope to Immich.
  encryption            = true
  filename_encryption   = false
  encryption_password   = var.garage_crypt_password
  encryption_salt       = var.garage_crypt_salt
  encryption_wo_version = 1

  include               = []
  exclude               = []
  follow_symlinks       = false
  create_empty_src_dirs = false
  transfers             = 4
  bwlimit               = []
  pre_script            = ""
  post_script           = ""

}

resource "truenas_cloudsync_task" "longhorn_backup_offsite" {
  count       = var.longhorn_backup_offsite_enabled ? 1 : 0
  description = "Longhorn backup target encrypted offsite copy"
  path        = var.longhorn_backup_source_path
  credentials = truenas_cloudsync_credentials.cloud_backup.id

  attributes = jsonencode({
    folder = "/backups/truenas/longhorn"
  })

  direction     = "PUSH"
  transfer_mode = "SYNC"
  enabled       = true
  schedule = {
    minute = "0"
    hour   = "07"
    dom    = "*"
    month  = "*"
    dow    = "*"
  }

  # Copy the complete backupstore as files. It must be rehydrated to a supported
  # NFS/S3 BackupTarget and tested before being treated as recoverable Longhorn data.
  snapshot = true
  # Reuse the existing Garage crypt pair; this expands its scope to the Longhorn archive.
  encryption            = true
  filename_encryption   = false
  encryption_password   = var.garage_crypt_password
  encryption_salt       = var.garage_crypt_salt
  encryption_wo_version = 1

  include               = []
  exclude               = []
  follow_symlinks       = false
  create_empty_src_dirs = false
  transfers             = 4
  bwlimit               = []
  pre_script            = ""
  post_script           = ""

}
