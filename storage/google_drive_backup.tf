# Native TrueNAS Cloud Sync owns only the additional encrypted transfer tasks.
# The operator creates the Google Drive credential in TrueNAS so its OAuth
# material never enters OpenTofu state.

variable "google_drive_credential_id" {
  description = "ID of the Google Drive Cloud Sync credential created in TrueNAS. OAuth material stays outside OpenTofu."
  type        = number
  default     = null
  nullable    = true

  validation {
    condition = (
      var.google_drive_credential_id == null || (
        var.google_drive_crypt_password != null &&
        var.google_drive_crypt_salt != null &&
        length(var.google_drive_source_paths) == 4 &&
        alltrue([
          for key in ["garage", "longhorn", "immich_media", "borgwarehouse"] : contains(keys(var.google_drive_source_paths), key)
        ])
      )
    )
    error_message = "A Google Drive credential ID requires all four source paths and both ephemeral crypt inputs; provide the complete protected input set together."
  }
}

variable "google_drive_source_paths" {
  description = "Private TrueNAS ZFS dataset mount paths for Garage, Longhorn backups, Immich media and BorgWarehouse. Keep production paths in protected input files."
  type        = map(string)
  default     = {}
  nullable    = false

  validation {
    condition = alltrue([
      for key, path in var.google_drive_source_paths :
      contains(["garage", "longhorn", "immich_media", "borgwarehouse"], key) && startswith(path, "/mnt/") && path != "/mnt"
    ])
    error_message = "Use only the garage, longhorn, immich_media, and borgwarehouse source keys with absolute paths below /mnt/."
  }
}

variable "google_drive_crypt_password" {
  description = "Dedicated rclone crypt password. Ephemeral and sensitive; keep in independent recovery custody."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
  nullable    = true

  validation {
    condition     = var.google_drive_crypt_password == null || length(trimspace(var.google_drive_crypt_password)) >= 32
    error_message = "Supply at least 32 characters for the Google Drive crypt password."
  }
}

variable "google_drive_crypt_salt" {
  description = "Dedicated rclone crypt salt. Ephemeral and sensitive; keep in independent recovery custody."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
  nullable    = true

  validation {
    condition     = var.google_drive_crypt_salt == null || length(trimspace(var.google_drive_crypt_salt)) >= 32
    error_message = "Supply at least 32 characters for the Google Drive crypt salt."
  }
}

variable "google_drive_offsite_enabled" {
  description = "Enable the additional Google Drive copies only after separate approval, plan review, and a tested independent restore."
  type        = bool
  default     = false
  nullable    = false

  validation {
    condition     = !var.google_drive_offsite_enabled || var.google_drive_credential_id != null
    error_message = "Set up the complete disabled Google Drive task configuration before enabling transfers."
  }
}

locals {
  google_drive_task_policy = {
    garage = {
      folder = "AgenticHomelab/garage"
      hour   = "04"
    }
    longhorn = {
      folder = "AgenticHomelab/longhorn"
      hour   = "05"
    }
    immich_media = {
      folder = "AgenticHomelab/immich-media"
      hour   = "06"
    }
    borgwarehouse = {
      folder = "AgenticHomelab/borgwarehouse"
      hour   = "07"
    }
  }

  google_drive_tasks = var.google_drive_credential_id == null ? {} : {
    for key, path in var.google_drive_source_paths : key => {
      path   = path
      folder = local.google_drive_task_policy[key].folder
      hour   = local.google_drive_task_policy[key].hour
    }
  }
}

resource "truenas_cloudsync_task" "google_drive_offsite" {
  for_each = local.google_drive_tasks

  description = "Encrypted Google Drive offsite copy (${each.key})"
  path        = each.value.path
  credentials = var.google_drive_credential_id

  attributes = jsonencode({
    folder = each.value.folder
  })

  direction     = "PUSH"
  transfer_mode = "COPY"
  enabled       = var.google_drive_offsite_enabled

  # Stagger the additive copies after the existing overnight local backup work.
  schedule = {
    minute = "00"
    hour   = each.value.hour
    dom    = "*"
    month  = "*"
    dow    = "*"
  }

  # Cloud Sync takes a temporary ZFS snapshot for a stable filesystem view.
  # Encrypt content while retaining native file names for recovery inspection.
  snapshot            = true
  encryption          = true
  filename_encryption = false

  # Write-only provider inputs; neither value is persisted in OpenTofu state.
  encryption_password   = var.google_drive_crypt_password
  encryption_salt       = var.google_drive_crypt_salt
  encryption_wo_version = 1

  include               = []
  exclude               = []
  follow_symlinks       = false
  create_empty_src_dirs = false
  transfers             = 4
  bwlimit               = []
  pre_script            = ""
  post_script           = ""

  lifecycle {
    prevent_destroy = true
  }
}
