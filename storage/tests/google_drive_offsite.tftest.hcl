# Offline only: the native mock never connects to TrueNAS or a remote backend.
mock_provider "truenas" {}

variables {
  datasets                     = {}
  static_nfs_exports           = {}
  snapshot_tasks               = {}
  truenas_api_key_file         = "/dev/null"
  truenas_api_endpoint         = "wss://nas.example.invalid/api/current"
  cloud_backup_webdav_url      = "https://backup.example.invalid/remote.php/dav/files/test/"
  cloud_backup_webdav_user     = "fixture-user"
  borgwarehouse_source_path    = "/mnt/fixture/csi-borg"
  immich_media_source_path     = "/mnt/fixture/csi-immich"
  longhorn_backup_source_path  = "/mnt/fixture/longhorn"
  cloud_backup_webdav_password = format("%s-%s", "offline", "test-only")
  garage_crypt_password        = join("-", ["offline", "only", "do", "not", "use", "crypt", "password"])
  garage_crypt_salt            = join("-", ["offline", "only", "do", "not", "use", "crypt", "salt"])
}

run "google_drive_offsite_is_inert_by_default" {
  command = plan

  variables {
    google_drive_offsite_enabled = false
    google_drive_credentials_id  = null
    google_drive_offsite_tasks = {
      borgwarehouse = {
        description = "Fixture BorgWarehouse Google Drive backup"
        path        = "/mnt/fixture/csi-borg"
        folder      = "/backups/truenas/borgwarehouse"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
      }
    }
  }

  assert {
    condition = alltrue([
      length(truenas_cloudsync_task.google_drive_offsite) == 0,
      truenas_cloudsync_task.cloud_backup.enabled,
      !truenas_cloudsync_task.garage_offsite.enabled,
      length(truenas_cloudsync_task.immich_media_offsite) == 0,
      length(truenas_cloudsync_task.longhorn_backup_offsite) == 0,
    ])
    error_message = "Google Drive tasks must remain inert while google_drive_offsite_enabled is false and google_drive_credentials_id is null, and existing WebDAV defaults must remain intact."
  }
}

run "phase1_hybrid_cutover_pauses_webdav_and_enables_seven_google_drive_tasks" {
  command = plan

  variables {
    borgwarehouse_webdav_enabled    = false
    garage_offsite_enabled          = false
    immich_media_offsite_enabled    = false
    longhorn_backup_offsite_enabled = false

    google_drive_offsite_enabled = true
    google_drive_credentials_id  = 42

    google_drive_offsite_tasks = {
      borgwarehouse = {
        description = "BorgWarehouse encrypted Google Drive offsite backup"
        path        = "/mnt/fixture/csi-borg"
        folder      = "/backups/truenas/borgwarehouse"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        transfers = 4
        bwlimit = [
          {
            time      = "00:00"
            bandwidth = 8388608
          }
        ]
      }
      dataset_two = {
        description = "Dataset two encrypted Google Drive offsite backup"
        path        = "/mnt/fixture/backups/dataset-two"
        folder      = "/backups/truenas/dataset-two"
        schedule = {
          minute = "30"
          hour   = "03"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        transfers = 4
        bwlimit = [
          {
            time      = "00:00"
            bandwidth = 8388608
          }
        ]
      }
      dataset_three = {
        description = "Dataset three encrypted Google Drive offsite backup"
        path        = "/mnt/fixture/csi-dataset-three"
        folder      = "/backups/truenas/dataset-three"
        schedule = {
          minute = "0"
          hour   = "04"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        transfers = 4
        bwlimit = [
          {
            time      = "00:00"
            bandwidth = 8388608
          }
        ]
      }
      dataset_four = {
        description = "Dataset four encrypted Google Drive offsite backup"
        path        = "/mnt/fixture/csi-dataset-four"
        folder      = "/backups/truenas/dataset-four"
        schedule = {
          minute = "30"
          hour   = "04"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        transfers = 4
        bwlimit = [
          {
            time      = "00:00"
            bandwidth = 8388608
          }
        ]
      }
      garage = {
        description = "Garage encrypted Google Drive offsite backup"
        path        = "/mnt/fixture/apps/garage"
        folder      = "/backups/truenas/garage"
        schedule = {
          minute = "0"
          hour   = "05"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        bwlimit = [
          {
            time      = "00:00"
            bandwidth = 8388608
          }
        ]
        exclude = ["*.tmp"]
      }
      immich_media = {
        description = "Immich media encrypted Google Drive offsite backup"
        path        = "/mnt/fixture/csi-immich"
        folder      = "/backups/truenas/immich-media"
        schedule = {
          minute = "0"
          hour   = "06"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        bwlimit = [
          {
            time      = "00:00"
            bandwidth = 8388608
          }
        ]
      }
      longhorn_backup = {
        description = "Longhorn backup target encrypted Google Drive offsite backup"
        path        = "/mnt/fixture/longhorn"
        folder      = "/backups/truenas/longhorn"
        schedule = {
          minute = "0"
          hour   = "07"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        transfers = 2
        bwlimit = [
          {
            time      = "00:00"
            bandwidth = 8388608
          }
        ]
      }
    }
  }

  assert {
    condition = alltrue([
      # Legacy Hetzner WebDAV tasks are paused while preserved in state.
      !truenas_cloudsync_task.cloud_backup.enabled,
      !truenas_cloudsync_task.garage_offsite.enabled,
      length(truenas_cloudsync_task.immich_media_offsite) == 0,
      length(truenas_cloudsync_task.longhorn_backup_offsite) == 0,

      # All seven per-dataset Google Drive tasks reference the UI-managed credential ID directly
      # (no Google Drive truenas_cloudsync_credentials resource is created by OpenTofu).
      length(truenas_cloudsync_task.google_drive_offsite) == 7,
      alltrue([
        for key, task in truenas_cloudsync_task.google_drive_offsite : alltrue([
          task.credentials == 42,
          task.direction == "PUSH",
          task.transfer_mode == "SYNC",
          task.enabled == true,
          task.snapshot == true,
          task.encryption == true,
          task.filename_encryption == false,
          task.encryption_wo_version == 1,
          length(task.bwlimit) == 1,
          task.bwlimit[0].time == "00:00",
          task.bwlimit[0].bandwidth == 8388608,
        ])
      ]),
      jsondecode(truenas_cloudsync_task.google_drive_offsite["borgwarehouse"].attributes).folder == "/backups/truenas/borgwarehouse",
      jsondecode(truenas_cloudsync_task.google_drive_offsite["dataset_two"].attributes).folder == "/backups/truenas/dataset-two",
      jsondecode(truenas_cloudsync_task.google_drive_offsite["dataset_three"].attributes).folder == "/backups/truenas/dataset-three",
      jsondecode(truenas_cloudsync_task.google_drive_offsite["dataset_four"].attributes).folder == "/backups/truenas/dataset-four",
      jsondecode(truenas_cloudsync_task.google_drive_offsite["garage"].attributes).folder == "/backups/truenas/garage",
      jsondecode(truenas_cloudsync_task.google_drive_offsite["immich_media"].attributes).folder == "/backups/truenas/immich-media",
      jsondecode(truenas_cloudsync_task.google_drive_offsite["longhorn_backup"].attributes).folder == "/backups/truenas/longhorn",
      truenas_cloudsync_task.google_drive_offsite["borgwarehouse"].schedule.hour == "02",
      truenas_cloudsync_task.google_drive_offsite["garage"].schedule.hour == "05",
      truenas_cloudsync_task.google_drive_offsite["garage"].exclude == tolist(["*.tmp"]),
      truenas_cloudsync_task.google_drive_offsite["immich_media"].schedule.hour == "06",
      truenas_cloudsync_task.google_drive_offsite["longhorn_backup"].schedule.hour == "07",
      truenas_cloudsync_task.google_drive_offsite["longhorn_backup"].transfers == 2,
    ])
    error_message = "Phase 1 hybrid cutover must pause legacy Hetzner WebDAV tasks without removing them and wire all seven encrypted, throttled Google Drive tasks to the UI-managed credential ID."
  }
}

run "google_drive_supports_rotation_version_and_per_task_overrides" {
  command = plan

  variables {
    google_drive_offsite_enabled       = true
    google_drive_credentials_id        = 7
    google_drive_encryption_wo_version = 3
    google_drive_offsite_tasks = {
      garage = {
        description = "Garage encrypted Google Drive offsite backup"
        path        = "/mnt/fixture/apps/garage"
        folder      = "/backups/truenas/garage"
        enabled     = false
        schedule = {
          minute = "0"
          hour   = "05"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
      }
    }
  }

  assert {
    condition = alltrue([
      truenas_cloudsync_task.google_drive_offsite["garage"].credentials == 7,
      truenas_cloudsync_task.google_drive_offsite["garage"].encryption_wo_version == 3,
      truenas_cloudsync_task.google_drive_offsite["garage"].enabled == false,
      truenas_cloudsync_task.google_drive_offsite["garage"].transfers == 4,
      length(truenas_cloudsync_task.google_drive_offsite["garage"].bwlimit) == 0,
    ])
    error_message = "Credential ID reference, write-only crypt rotation version, default transfers, and per-task enabled override must propagate cleanly."
  }
}

run "reject_missing_credentials_id_when_enabled_with_tasks" {
  command = plan

  variables {
    google_drive_offsite_enabled = true
    google_drive_credentials_id  = null
    google_drive_offsite_tasks = {
      borgwarehouse = {
        description = "Fixture BorgWarehouse Google Drive backup"
        path        = "/mnt/fixture/csi-borg"
        folder      = "/backups/truenas/borgwarehouse"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
      }
    }
  }

  expect_failures = [var.google_drive_credentials_id]
}

run "reject_non_positive_credentials_id" {
  command = plan

  variables {
    google_drive_offsite_enabled = true
    google_drive_credentials_id  = 0
    google_drive_offsite_tasks = {
      borgwarehouse = {
        description = "Fixture BorgWarehouse Google Drive backup"
        path        = "/mnt/fixture/csi-borg"
        folder      = "/backups/truenas/borgwarehouse"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
      }
    }
  }

  expect_failures = [var.google_drive_credentials_id]
}

run "reject_non_integer_credentials_id" {
  command = plan

  variables {
    google_drive_offsite_enabled = false
    google_drive_credentials_id  = 1.5
  }

  expect_failures = [var.google_drive_credentials_id]
}

run "reject_invalid_google_drive_source_path" {
  command = plan

  variables {
    google_drive_offsite_tasks = {
      invalid_path = {
        description = "Invalid source path"
        path        = "/var/tmp/not-a-mount"
        folder      = "/backups/truenas/invalid"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
      }
    }
  }

  expect_failures = [var.google_drive_offsite_tasks]
}

run "reject_root_google_drive_destination_folder" {
  command = plan

  variables {
    google_drive_offsite_tasks = {
      root_folder = {
        description = "Invalid root destination"
        path        = "/mnt/fixture/dataset"
        folder      = "/"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
      }
    }
  }

  expect_failures = [var.google_drive_offsite_tasks]
}

run "reject_duplicate_google_drive_destination_folders" {
  command = plan

  variables {
    google_drive_offsite_tasks = {
      first = {
        description = "First task"
        path        = "/mnt/fixture/first"
        folder      = "/backups/truenas/shared"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
      }
      second = {
        description = "Second task colliding on destination folder"
        path        = "/mnt/fixture/second"
        folder      = "/backups/truenas/shared"
        schedule = {
          minute = "0"
          hour   = "03"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
      }
    }
  }

  expect_failures = [var.google_drive_offsite_tasks]
}

run "reject_invalid_bwlimit_schedule_entry" {
  command = plan

  variables {
    google_drive_offsite_tasks = {
      bad_bwlimit = {
        description = "Invalid bwlimit time"
        path        = "/mnt/fixture/dataset"
        folder      = "/backups/truenas/dataset"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        bwlimit = [
          {
            time      = "25:99"
            bandwidth = 8388608
          }
        ]
      }
    }
  }

  expect_failures = [var.google_drive_offsite_tasks]
}

run "reject_non_positive_bwlimit_bandwidth" {
  command = plan

  variables {
    google_drive_offsite_tasks = {
      zero_bwlimit = {
        description = "Zero bandwidth limit"
        path        = "/mnt/fixture/dataset"
        folder      = "/backups/truenas/dataset"
        schedule = {
          minute = "0"
          hour   = "02"
          dom    = "*"
          month  = "*"
          dow    = "*"
        }
        bwlimit = [
          {
            time      = "00:00"
            bandwidth = 0
          }
        ]
      }
    }
  }

  expect_failures = [var.google_drive_offsite_tasks]
}
