provider "truenas" {
  endpoint = var.truenas_api_endpoint
  api_key  = trimspace(file(pathexpand(var.truenas_api_key_file)))
  ca_cert  = var.truenas_ca_cert_path
}

resource "truenas_zvol" "runner" {
  name          = "${var.vm_storage_dataset}/github-runner-01"
  volsize       = var.vm_disk_gib * 1024 * 1024 * 1024
  sparse        = true
  force_destroy = false
}

resource "truenas_vm" "runner" {
  name        = var.vm_name
  description = "Disposable Ubuntu GitHub Actions runner host managed by AgenticHomelab."
  memory      = var.vm_memory_mib
  vcpus       = var.vm_vcpus
  bootloader  = "UEFI"
  autostart   = true
  running     = var.vm_running
  time        = "UTC"
}

resource "truenas_vm_device" "runner_disk" {
  vm = truenas_vm.runner.id

  attributes = jsonencode({
    dtype = "DISK"
    path  = "/dev/zvol/${truenas_zvol.runner.name}"
    type  = "VIRTIO"
  })

  order = var.ubuntu_installer_iso_path == null ? 1000 : 1001
}

resource "truenas_vm_device" "runner_network" {
  vm = truenas_vm.runner.id

  attributes = jsonencode({
    dtype      = "NIC"
    type       = "VIRTIO"
    nic_attach = var.vm_network_bridge
  })

  order = 1002
}

resource "truenas_vm_device" "runner_display" {
  vm = truenas_vm.runner.id

  attributes = jsonencode({
    dtype      = "DISPLAY"
    type       = "SPICE"
    resolution = "1024x768"
    bind       = "127.0.0.1"
    web        = true
  })

  attributes_secrets_wo         = jsonencode({ password = var.runner_display_password })
  attributes_secrets_wo_version = 1
  order                         = 1003
}

resource "truenas_vm_device" "ubuntu_installer" {
  count = var.ubuntu_installer_iso_path == null ? 0 : 1

  vm = truenas_vm.runner.id

  attributes = jsonencode({
    dtype = "CDROM"
    path  = var.ubuntu_installer_iso_path
  })

  order = 1000
}

output "runner_vm_name" {
  description = "Name of the managed VM."
  value       = truenas_vm.runner.name
}

output "runner_zvol_name" {
  description = "Fully qualified ZVOL path for the VM disk."
  value       = truenas_zvol.runner.name
}
