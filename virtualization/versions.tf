terraform {
  required_version = ">= 1.11.0"

  required_providers {
    truenas = {
      source  = "truenas/truenas"
      version = "= 1.8.0"
    }
  }

  # This root has its own protected state key and native S3 lockfile.
  backend "s3" {
    encrypt      = true
    use_lockfile = true
  }
}
