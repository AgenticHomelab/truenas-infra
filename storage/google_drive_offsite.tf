# Declarative per-dataset encrypted Google Drive PUSH/SYNC tasks using a
# hybrid credential model: TrueNAS natively creates and refreshes the Google
# Drive OAuth credential via a one-time UI "Log in to Provider" login, while
# OpenTofu references only its non-secret numeric credential ID and manages
# all Cloud Sync tasks declaratively.
#
# Opt-in via var.google_drive_offsite_enabled (default false) so public
# offline plans remain inert by default. Because OpenTofu never manages or
# reads the Google Drive credential resource, zero OAuth secrets enter Git,
# OCI Vault, or OpenTofu state, and native access_token refreshes cause zero
# plan drift. Encryption reuses the existing ephemeral write-only Garage crypt
# pair.

variable "google_drive_offsite_enabled" {
  description = "Enable the declarative Google Drive offsite backup tasks referencing the UI-managed TrueNAS credential ID."
  type        = bool
  default     = false
  nullable    = false
}

variable "google_drive_credentials_id" {
  description = "Non-secret numeric ID of the existing UI-managed TrueNAS Google Drive Cloud Sync credential (obtained after one-time 'Log in to Provider' via midclt call cloudsync.credentials.query). Required when google_drive_offsite_enabled is true and at least one task is configured."
  type        = number
  default     = null
  nullable    = true

  validation {
    condition = (
      var.google_drive_credentials_id == null ||
      (
        var.google_drive_credentials_id >= 1 &&
        floor(var.google_drive_credentials_id) == var.google_drive_credentials_id
      )
    )
    error_message = "When supplied, google_drive_credentials_id must be a positive integer."
  }

  validation {
    condition = (
      !(var.google_drive_offsite_enabled && length(var.google_drive_offsite_tasks) > 0) ||
      var.google_drive_credentials_id != null
    )
    error_message = "When google_drive_offsite_enabled is true and google_drive_offsite_tasks is non-empty, google_drive_credentials_id must be set to the positive integer ID of the UI-managed TrueNAS Google Drive Cloud Sync credential."
  }
}

variable "google_drive_encryption_wo_version" {
  description = "Write-only version trigger for rclone crypt inputs on Google Drive tasks. Increment when rotating the shared crypt pair."
  type        = number
  default     = 1
  nullable    = false

  validation {
    condition     = var.google_drive_encryption_wo_version >= 1 && floor(var.google_drive_encryption_wo_version) == var.google_drive_encryption_wo_version
    error_message = "google_drive_encryption_wo_version must be a positive integer."
  }
}

variable "google_drive_offsite_tasks" {
  description = "Per-dataset encrypted Google Drive PUSH/SYNC tasks. Private source dataset mount paths belong in homelab-secrets."
  type = map(object({
    description = string
    path        = string
    folder      = string
    enabled     = optional(bool, true)
    schedule = object({
      minute = string
      hour   = string
      dom    = string
      month  = string
      dow    = string
    })
    transfers = optional(number, 4)
    bwlimit = optional(list(object({
      time      = string
      bandwidth = optional(number)
    })), [])
    exclude = optional(list(string), [])
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for task in values(var.google_drive_offsite_tasks) :
      length(trimspace(task.description)) > 0
    ])
    error_message = "Every Google Drive task must have a non-empty description."
  }

  validation {
    condition = alltrue([
      for task in values(var.google_drive_offsite_tasks) :
      startswith(task.path, "/mnt/") &&
      length(task.path) > length("/mnt/") &&
      !endswith(task.path, "/") &&
      !strcontains(task.path, "..")
    ])
    error_message = "Every Google Drive task path must be a canonical absolute TrueNAS mount path under /mnt/ without trailing slash or parent traversal."
  }

  validation {
    condition = alltrue([
      for task in values(var.google_drive_offsite_tasks) :
      startswith(task.folder, "/") &&
      length(trimspace(task.folder)) > 1 &&
      !endswith(task.folder, "/") &&
      !strcontains(task.folder, "..")
    ])
    error_message = "Every Google Drive task folder must target a non-root absolute path (for example /backups/truenas/<name>) without trailing slash or parent traversal."
  }

  validation {
    condition = (
      length(distinct([for task in values(var.google_drive_offsite_tasks) : task.folder])) ==
      length(var.google_drive_offsite_tasks)
    )
    error_message = "Every Google Drive task must use a unique destination folder so concurrent SYNC tasks cannot overwrite one another."
  }

  validation {
    condition = alltrue([
      for task in values(var.google_drive_offsite_tasks) :
      task.transfers >= 1 && task.transfers <= 64 && floor(task.transfers) == task.transfers
    ])
    error_message = "Every Google Drive task transfers value must be an integer between 1 and 64."
  }

  validation {
    condition = alltrue([
      for task in values(var.google_drive_offsite_tasks) : alltrue([
        length(trimspace(task.schedule.minute)) > 0,
        length(trimspace(task.schedule.hour)) > 0,
        length(trimspace(task.schedule.dom)) > 0,
        length(trimspace(task.schedule.month)) > 0,
        length(trimspace(task.schedule.dow)) > 0,
      ])
    ])
    error_message = "Every Google Drive task schedule must define non-empty minute, hour, dom, month, and dow fields."
  }

  validation {
    condition = alltrue(flatten([
      for task in values(var.google_drive_offsite_tasks) : [
        for rule in task.bwlimit : (
          can(regex("^([01][0-9]|2[0-3]):[0-5][0-9]$", rule.time)) &&
          (rule.bandwidth == null || (rule.bandwidth > 0 && floor(rule.bandwidth) == rule.bandwidth))
        )
      ]
    ]))
    error_message = "Every Google Drive bwlimit rule must use 24-hour HH:MM time and either null (unlimited) or a positive integer bandwidth in bytes per second."
  }
}

resource "truenas_cloudsync_task" "google_drive_offsite" {
  for_each = var.google_drive_offsite_enabled ? var.google_drive_offsite_tasks : {}

  description = each.value.description
  path        = each.value.path
  credentials = var.google_drive_credentials_id

  attributes = jsonencode({
    folder = each.value.folder
  })

  # A successful SYNC removes destination files absent from the source.
  # It is not atomic across multi-file databases; keep native snapshots and
  # isolated recovery testing separate from Cloud Sync execution status.
  direction     = "PUSH"
  transfer_mode = "SYNC"
  enabled       = each.value.enabled

  schedule = each.value.schedule

  # TrueNAS snapshots the source before transfer for a point-in-time filesystem view.
  # Content is encrypted with rclone crypt while retaining visible filenames.
  snapshot            = true
  encryption          = true
  filename_encryption = false

  # Reuses the existing ephemeral write-only Garage crypt pair; values never enter state.
  encryption_password   = var.garage_crypt_password
  encryption_salt       = var.garage_crypt_salt
  encryption_wo_version = var.google_drive_encryption_wo_version

  include               = []
  exclude               = each.value.exclude
  follow_symlinks       = false
  create_empty_src_dirs = false
  transfers             = each.value.transfers
  bwlimit               = each.value.bwlimit
  pre_script            = ""
  post_script           = ""
}
