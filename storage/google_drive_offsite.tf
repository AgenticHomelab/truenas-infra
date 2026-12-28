# Declarative Google Drive Cloud Sync credential and per-dataset encrypted
# PUSH/SYNC tasks. Opt-in via var.google_drive_offsite_enabled (default false)
# so public offline plans remain inert by default.
#
# All OAuth credentials use ephemeral runtime inputs passed to the pinned
# truenas/truenas v1.11.0 provider's write-only provider_secrets_wo attribute,
# so client_id, client_secret and token never enter OpenTofu state or Git.
# Encryption reuses the existing ephemeral write-only Garage crypt pair.

variable "google_drive_offsite_enabled" {
  description = "Enable the declarative Google Drive Cloud Sync credential and configured offsite backup tasks."
  type        = bool
  default     = false
  nullable    = false
}

variable "google_drive_client_id" {
  description = "Google Cloud OAuth 2.0 client ID for TrueNAS Cloud Sync. Ephemeral, sensitive, supplied at runtime from OCI Vault; never persisted in state or Git."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
  nullable    = true

  validation {
    condition = (
      (!var.google_drive_offsite_enabled && var.google_drive_client_id == null) ||
      (var.google_drive_client_id != null && length(trimspace(var.google_drive_client_id)) > 0)
    )
    error_message = "When Google Drive offsite backups are enabled (or when supplied), google_drive_client_id must be a non-empty string."
  }
}

variable "google_drive_client_secret" {
  description = "Google Cloud OAuth 2.0 client secret for TrueNAS Cloud Sync. Ephemeral, sensitive, supplied at runtime from OCI Vault; never persisted in state or Git."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
  nullable    = true

  validation {
    condition = (
      (!var.google_drive_offsite_enabled && var.google_drive_client_secret == null) ||
      (var.google_drive_client_secret != null && length(trimspace(var.google_drive_client_secret)) > 0)
    )
    error_message = "When Google Drive offsite backups are enabled (or when supplied), google_drive_client_secret must be a non-empty string."
  }
}

variable "google_drive_token" {
  description = "JSON-formatted Google Drive OAuth token generated via rclone authorize \"drive\" (must contain access_token and refresh_token). Ephemeral, sensitive, supplied at runtime from OCI Vault; never persisted in state or Git."
  type        = string
  sensitive   = true
  ephemeral   = true
  default     = null
  nullable    = true

  validation {
    condition = (
      (!var.google_drive_offsite_enabled && var.google_drive_token == null) ||
      try(
        length(trimspace(tostring(jsondecode(var.google_drive_token).access_token))) > 0 &&
        length(trimspace(tostring(jsondecode(var.google_drive_token).refresh_token))) > 0,
        false
      )
    )
    error_message = "When Google Drive offsite backups are enabled (or when supplied), google_drive_token must be a valid JSON object containing non-empty access_token and refresh_token strings."
  }
}

variable "google_drive_team_drive" {
  description = "Optional Google Shared Drive (Team Drive) ID. Leave empty to target My Drive."
  type        = string
  default     = ""
  nullable    = false

  validation {
    condition     = var.google_drive_team_drive == "" || can(regex("^[A-Za-z0-9_-]+$", var.google_drive_team_drive))
    error_message = "google_drive_team_drive must be empty (for My Drive) or a valid Shared Drive alphanumeric identifier."
  }
}

variable "google_drive_credentials_wo_version" {
  description = "Write-only version trigger for Google Drive OAuth secrets in provider_secrets_wo. Increment when rotating OAuth credentials."
  type        = number
  default     = 1
  nullable    = false

  validation {
    condition     = var.google_drive_credentials_wo_version >= 1 && floor(var.google_drive_credentials_wo_version) == var.google_drive_credentials_wo_version
    error_message = "google_drive_credentials_wo_version must be a positive integer."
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

resource "truenas_cloudsync_credentials" "google_drive_offsite" {
  count = var.google_drive_offsite_enabled ? 1 : 0

  name = "Google Drive Offsite"

  provider_config = jsonencode(merge(
    {
      type = "GOOGLE_DRIVE"
    },
    var.google_drive_team_drive != "" ? { team_drive = var.google_drive_team_drive } : {}
  ))

  # Write-only overlay supported by truenas/truenas v1.11.0:
  # OAuth credentials are merged over provider_config on apply and never
  # persisted in OpenTofu state or read back on refresh.
  provider_secrets_wo = jsonencode({
    client_id     = var.google_drive_client_id
    client_secret = var.google_drive_client_secret
    token         = var.google_drive_token
  })
  provider_secrets_wo_version = var.google_drive_credentials_wo_version

  lifecycle {
    prevent_destroy = true
  }
}

resource "truenas_cloudsync_task" "google_drive_offsite" {
  for_each = var.google_drive_offsite_enabled ? var.google_drive_offsite_tasks : {}

  description = each.value.description
  path        = each.value.path
  credentials = truenas_cloudsync_credentials.google_drive_offsite[0].id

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
