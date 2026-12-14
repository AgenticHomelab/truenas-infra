# Offline only: the native mock never connects to TrueNAS or a backend.
mock_provider "truenas" {}

variables {
  truenas_api_endpoint      = "wss://nas.example.invalid/api/current"
  truenas_api_key_file      = "/dev/null"
  vm_storage_dataset        = "scratch/vm"
  vm_network_bridge         = "test-bridge"
  ubuntu_installer_iso_path = "/mnt/scratch/vm/ubuntu-26.04.1-live-server-amd64.iso"
}

run "runner_uses_verified_storage_and_host_resources" {
  command = plan

  assert {
    condition = alltrue([
      truenas_zvol.runner.name == "scratch/vm/github-runner-01",
      truenas_zvol.runner.volsize == 100 * 1024 * 1024 * 1024,
      truenas_zvol.runner.sparse,
      !truenas_zvol.runner.force_destroy,
      truenas_vm.runner.name == "githubrunner01",
      truenas_vm.runner.vcpus == 4,
      truenas_vm.runner.memory == 16384,
      truenas_vm.runner.autostart,
      !truenas_vm.runner.running,
      jsondecode(truenas_vm_device.runner_disk.attributes).path == "/dev/zvol/scratch/vm/github-runner-01",
      jsondecode(truenas_vm_device.runner_network.attributes).nic_attach == "test-bridge",
      jsondecode(truenas_vm_device.runner_display.attributes).dtype == "DISPLAY",
      jsondecode(truenas_vm_device.runner_display.attributes).type == "SPICE",
      jsondecode(truenas_vm_device.runner_display.attributes).bind == "127.0.0.1",
      jsondecode(truenas_vm_device.runner_display.attributes).web,
      !contains(keys(jsondecode(truenas_vm_device.runner_display.attributes)), "password"),
      truenas_vm_device.runner_display.attributes_secrets_wo == null,
      truenas_vm_device.runner_display.attributes_secrets_wo_version == 5,
      truenas_vm_device.runner_display.order == 1003,
      jsondecode(truenas_vm_device.ubuntu_installer[0].attributes).path == "/mnt/scratch/vm/ubuntu-26.04.1-live-server-amd64.iso",
    ])
    error_message = "The runner must use the verified dataset, bridge, display, approved sizing, and installer path."
  }
}

run "reject_other_storage_datasets" {
  command = plan

  variables {
    vm_storage_dataset = "pool/scratch/vm"
  }

  expect_failures = [var.vm_storage_dataset]
}
