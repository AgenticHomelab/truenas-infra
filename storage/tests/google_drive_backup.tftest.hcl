# Offline only: no test creates a TrueNAS credential or connects to Google Drive.
mock_provider "truenas" {}

variables {
  datasets                     = {}
  static_nfs_exports           = {}
  snapshot_tasks               = {}
  truenas_api_key_file         = "/dev/null"
  truenas_api_endpoint         = "wss://nas.example.invalid/api/current"
  cloud_backup_webdav_url      = "https://backup.example.invalid/remote.php/dav/files/test/"
  cloud_backup_webdav_user     = "fixture-user"
  borgwarehouse_source_path    = "/mnt/fixture/borgwarehouse"
  cloud_backup_webdav_password = "synthetic-only-webdav-password"
  garage_crypt_password        = "synthetic-only-garage-crypt-password"
  garage_crypt_salt            = "synthetic-only-garage-crypt-salt-value"
}

run "google_drive_tasks_are_absent_by_default" {
  command = plan

  assert {
    condition = (
      length(truenas_cloudsync_task.google_drive_offsite) == 0 &&
      !truenas_cloudsync_task.cloud_backup.enabled &&
      !truenas_cloudsync_task.garage_offsite.enabled
    )
    error_message = "Google Drive tasks must not be planned without the operator-created credential ID, and existing WebDAV tasks stay disabled as configured."
  }
}

run "google_drive_tasks_are_encrypted_and_disabled" {
  command = plan

  variables {
    google_drive_credential_id = 67890
    google_drive_source_paths = {
      garage        = "/mnt/fixture/garage"
      longhorn      = "/mnt/fixture/longhorn"
      immich_media  = "/mnt/fixture/immich-media"
      borgwarehouse = "/mnt/fixture/borgwarehouse"
    }
    google_drive_crypt_password = "synthetic-only-drive-crypt-password"
    google_drive_crypt_salt     = "synthetic-only-drive-crypt-salt-value"
  }

  assert {
    condition = (
      length(truenas_cloudsync_task.google_drive_offsite) == 4 &&
      alltrue([
        for key, task in truenas_cloudsync_task.google_drive_offsite :
        !task.enabled &&
        task.direction == "PUSH" &&
        task.transfer_mode == "COPY" &&
        task.snapshot &&
        task.encryption &&
        !task.filename_encryption &&
        task.credentials == 67890 &&
        task.encryption_wo_version == 1 &&
        task.path == var.google_drive_source_paths[key] &&
        jsondecode(task.attributes).folder == ({
          garage        = "AgenticHomelab/garage"
          longhorn      = "AgenticHomelab/longhorn"
          immich_media  = "AgenticHomelab/immich-media"
          borgwarehouse = "AgenticHomelab/borgwarehouse"
        })[key] &&
        task.schedule.hour == ({ garage = "04", longhorn = "05", immich_media = "06", borgwarehouse = "07" })[key]
      ]) &&
      !truenas_cloudsync_task.cloud_backup.enabled &&
      !truenas_cloudsync_task.garage_offsite.enabled
    )
    error_message = "The four additive Google Drive copies must use the operator credential, COPY semantics, a temporary source snapshot, content encryption, visible filenames, staggered schedules, and stay disabled by default."
  }
}

run "explicit_google_drive_enable_does_not_enable_existing_destinations" {
  command = plan

  variables {
    google_drive_credential_id = 67890
    google_drive_source_paths = {
      garage        = "/mnt/fixture/garage"
      longhorn      = "/mnt/fixture/longhorn"
      immich_media  = "/mnt/fixture/immich-media"
      borgwarehouse = "/mnt/fixture/borgwarehouse"
    }
    google_drive_crypt_password  = "synthetic-only-drive-crypt-password"
    google_drive_crypt_salt      = "synthetic-only-drive-crypt-salt-value"
    google_drive_offsite_enabled = true
  }

  assert {
    condition = (
      alltrue([for task in values(truenas_cloudsync_task.google_drive_offsite) : task.enabled]) &&
      !truenas_cloudsync_task.cloud_backup.enabled &&
      !truenas_cloudsync_task.garage_offsite.enabled
    )
    error_message = "Enabling Google Drive must only enable the four Google Drive tasks and must leave existing destinations unchanged."
  }
}

run "reject_google_drive_credential_without_complete_private_inputs" {
  command = plan

  variables {
    google_drive_credential_id = 67890
    google_drive_source_paths = {
      garage = "/mnt/fixture/garage"
    }
    google_drive_crypt_password = "synthetic-only-drive-crypt-password"
    google_drive_crypt_salt     = "synthetic-only-drive-crypt-salt-value"
  }

  expect_failures = [var.google_drive_credential_id]
}

run "reject_enable_without_native_credential" {
  command = plan

  variables {
    google_drive_offsite_enabled = true
  }

  expect_failures = [var.google_drive_offsite_enabled]
}
