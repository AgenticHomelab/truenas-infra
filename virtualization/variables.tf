variable "truenas_ca_cert_path" {
  description = "Optional path to a locally trusted CA or server certificate bundle."
  type        = string
  default     = null
  nullable    = true
}

variable "truenas_api_endpoint" {
  description = "Hostname-verified TrueNAS WebSocket API endpoint supplied from protected operator configuration."
  type        = string
  nullable    = false

  validation {
    condition     = startswith(var.truenas_api_endpoint, "wss://")
    error_message = "Use a hostname-verified wss:// TrueNAS API endpoint."
  }
}

variable "truenas_api_key_file" {
  description = "Absolute path to the protected API key for the execution identity."
  type        = string
  nullable    = false

  validation {
    condition     = startswith(var.truenas_api_key_file, "/")
    error_message = "Provide an absolute path to the protected TrueNAS API key."
  }
}

variable "vm_name" {
  description = "Alphanumeric TrueNAS VM object name. The guest hostname remains github-runner-01."
  type        = string
  default     = "githubrunner01"
  nullable    = false

  validation {
    condition     = var.vm_name == "githubrunner01"
    error_message = "This root owns only the approved alphanumeric githubrunner01 TrueNAS VM."
  }
}

variable "vm_storage_dataset" {
  description = "Verified TrueNAS dataset name for VM storage."
  type        = string
  nullable    = false

  validation {
    condition     = var.vm_storage_dataset == "scratch/vm"
    error_message = "VM storage must use the verified scratch/vm dataset."
  }
}

variable "vm_network_bridge" {
  description = "Existing TrueNAS network bridge to which the runner NIC is attached."
  type        = string
  nullable    = false

  validation {
    condition     = length(trimspace(var.vm_network_bridge)) > 0
    error_message = "Provide the verified existing TrueNAS network bridge name."
  }
}

variable "vm_vcpus" {
  description = "Virtual CPU count; review against verified TrueNAS host capacity before apply."
  type        = number
  default     = 4

  validation {
    condition     = var.vm_vcpus >= 1 && floor(var.vm_vcpus) == var.vm_vcpus
    error_message = "vm_vcpus must be a positive whole number."
  }
}

variable "vm_memory_mib" {
  description = "Guest memory in MiB; review against verified TrueNAS host capacity before apply."
  type        = number
  default     = 16384

  validation {
    condition     = var.vm_memory_mib >= 1024 && floor(var.vm_memory_mib) == var.vm_memory_mib
    error_message = "vm_memory_mib must be a whole number of at least 1024 MiB."
  }
}

variable "vm_disk_gib" {
  description = "Logical guest disk size in GiB."
  type        = number
  default     = 100

  validation {
    condition     = var.vm_disk_gib >= 20 && floor(var.vm_disk_gib) == var.vm_disk_gib
    error_message = "vm_disk_gib must be a whole number of at least 20 GiB."
  }
}

variable "vm_running" {
  description = "Whether OpenTofu should keep the VM running. Leave false during initial device creation."
  type        = bool
  default     = false
}

variable "runner_display_password" {
  description = "Transient password used only when TrueNAS creates or updates the SPICE display device."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true

  validation {
    condition     = var.runner_display_password == null || length(trimspace(var.runner_display_password)) >= 8
    error_message = "Provide a display password of at least eight non-whitespace characters when creating or updating the display."
  }
}

variable "ubuntu_installer_iso_path" {
  description = "Optional TrueNAS path to the Ubuntu Server installer ISO during the initial OS install."
  type        = string
  default     = null
  nullable    = true

  validation {
    condition = var.ubuntu_installer_iso_path == null || (
      startswith(var.ubuntu_installer_iso_path, "/mnt/") &&
      !strcontains(var.ubuntu_installer_iso_path, "{") &&
      !strcontains(var.ubuntu_installer_iso_path, "}")
    )
    error_message = "The installer ISO path must be a TrueNAS /mnt path without braces."
  }
}
