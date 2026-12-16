# GitHub Actions runner VM

The `virtualization/` OpenTofu root owns the disposable TrueNAS VM object
`githubrunner01`, with Ubuntu guest hostname `github-runner-01`, its disk and
network and SPICE display devices. The display is bound to loopback and uses
TrueNAS web access for the installation console. TrueNAS requires a display
password; pass it through the ephemeral `TF_VAR_runner_display_password`
environment variable when creating or rotating the display. The provider
accepts it through a write-only attribute, so OpenTofu does not store it in
the plan or state. Set the same environment variable for both plan and apply;
unset it after applying. To rotate the password, set a new transient value and
increment `attributes_secrets_wo_version` in the display resource.

The Ansible role in
`ansible/` installs Docker and the official GitHub Actions Runner, and
registers one or more service-backed runner instances. Runner installation
and work directories are separate for each instance. Guest addresses, SSH
settings, TrueNAS API inputs, backend configuration and personal-repository
URLs belong in protected operator inputs, not this repository.

## Managed CI prerequisites

The role declares a curated set of general runner prerequisites rather than
capturing the guest's installed-package inventory. `build-essential` provides
GNU Make, GCC, G++, and C library headers for jobs that build cgo code or use
Go's race detector. `python3` supports common CI and container-acceptance
utilities. The role installs the Ubuntu 26.04 x86-64 native libraries and
fonts used by headless Chromium, while GitHub Actions continues to install
project-specific Go/Node versions, npm dependencies, and browser binaries.
The browser package list is based on the Ubuntu 26.04 Chromium dependency set
for [Playwright 1.65.2](https://github.com/microsoft/playwright/blob/v1.65.2/packages/playwright-core/src/server/registry/nativeDeps.ts);
review it when the runner OS or browser tooling changes.

The runner service account remains a non-root account in the `docker` group;
the role does not grant it sudo access. The Docker group allows control of the
Docker daemon and must only be assigned to repositories trusted to execute on
this runner.

Playwright's [`--with-deps` option](https://playwright.dev/docs/browsers#install-system-dependencies)
runs the Linux package manager and requires root privileges even when its
packages are already present. Ansible provisioning does not make that command
safe to run from an unprivileged CI job. Keep OS dependency installation in
Ansible and use the project's Playwright command to install only its browser
binaries in CI. Do not grant the runner service account apt or general sudo
privileges for browser setup.

The proposed allocation is 4 vCPU, 16384 MiB RAM and a 100 GiB logical ZVOL.
The ZVOL is sparse, so physical use grows with guest writes. Confirm available
host CPU/RAM, free pool space, the exact `scratch/vm` dataset and a supported
network bridge from live TrueNAS state before planning or applying. TrueNAS
requires alphanumeric VM object names, as described in the
[VM settings reference](https://www.truenas.com/docs/scale/25.10/scaleuireference/virtualmachinesscreens/).
The object is named `githubrunner01`.
The guest hostname and verified VM disk path remain `github-runner-01` and
`scratch/vm/github-runner-01`; the dataset is mounted at `/mnt/scratch/vm`.
Adjust the resource inputs if the capacity check requires it. This root has a
separate S3 backend key and native state lock; do not reuse another TrueNAS
root's state.

## Provision and install Ubuntu

1. Prepare the virtualization root's independent backend file from
   `virtualization/backend.hcl.example` and the complete protected
   `homelab-secrets/config/truenas/virtualization.tfvars` variable file. Set
   `vm_storage_dataset = "scratch/vm"` and
   `vm_network_bridge` to the verified existing bridge. Keep the provider API
   key in its existing protected file path.
2. The Ubuntu Server 26.04.1 LTS amd64 installer is
   `ubuntu-26.04.1-live-server-amd64.iso`. Its SHA-256 is
   `cc8a95cde20f6ced61a322420de00f10cc3c90ced545daa46cb9c1a117f1d927`, as
   listed in Ubuntu's [official SHA256SUMS](https://releases.ubuntu.com/26.04/SHA256SUMS).
   Download the ISO and checksum file from
   [Ubuntu releases](https://releases.ubuntu.com/26.04/), then verify the
   filename's entry before upload:

   ```sh
   grep 'ubuntu-26.04.1-live-server-amd64.iso$' SHA256SUMS | sha256sum --check
   ```

   The TrueNAS Web UI supports upload under **Virtual Machines → Installation
   Media → Upload New Image File**; save it in `/mnt/scratch/vm/`. See the
   [TrueNAS VM installation-media guide](https://www.truenas.com/docs/scale/25.10/scaleuireference/virtualmachinesscreens/).
   Set `ubuntu_installer_iso_path` to
   `/mnt/scratch/vm/ubuntu-26.04.1-live-server-amd64.iso`. The file must be
   uploaded before applying a plan that attaches it. Keep the VM's first apply
   stopped (`vm_running = false`) so its disk and devices can be attached
   before the VM starts.
3. Initialize and review the plan with the original protected backend and
   provider inputs. Save plans outside Git and keep them protected:

   ```sh
   tofu -chdir=virtualization init \
     -backend-config=/approved/private/virtualization.backend.hcl
   tofu -chdir=virtualization plan \
     -var-file=/approved/private/virtualization.tfvars \
     -out=/approved/private/github-runner.tfplan
   ```

   Apply only the reviewed plan after the required infrastructure approval:

   ```sh
   tofu -chdir=virtualization apply /approved/private/github-runner.tfplan
   ```

4. Start the stopped VM in TrueNAS, open its console, and install Ubuntu Server
   26.04. Use the existing LAN's DHCP, create the operator's administrative
   account, set the hostname to `github-runner-01`, install OpenSSH Server, and
   add the operator's public SSH key.
   Record the assigned guest address in the private Ansible inventory and
   verify the guest's SSH host-key fingerprint from the console before adding
   it to the controller's `known_hosts`. Shut down the guest after installation.
5. Set `ubuntu_installer_iso_path = null` and apply the reviewed change to
   detach the installer. Then set `vm_running = true` and apply the reviewed
   change to start the guest under OpenTofu control. `autostart = true` keeps
   the VM configured to start at TrueNAS boot.

## Configure and register runners

The private `github-runner-inventory.yml` must define the `github_runner`
group and set `ansible_host`, `ansible_user`, and the protected SSH private-key
path. Check SSH host-key verification before running Ansible. From the
repository's `ansible/` directory:

```sh
ansible-playbook -i /approved/private/config/truenas/github-runner-inventory.yml \
  github-runner.yml --syntax-check
```

Runner registrations default to the organization entry in
`ansible/group_vars/all.yml`. Put the full desired instance list in the
protected `github-runner-instances.yml` and pass it with `--extra-vars
@/approved/private/config/truenas/github-runner-instances.yml`. Each instance
declares a unique `name`, `scope_type` (`organization` or `repository`),
`owner`, optional `repository`, `labels`, and the name of its token environment
variable. Every instance must include the `homelab-ci` label.

Create a short-lived registration token in the corresponding GitHub
organization or repository Settings → Actions → Runners page. The token
expires after one hour. Enter it into the Ansible controller's environment
without putting it in a shell command, inventory, variable file or log, then
run the playbook:

```sh
read -rsp 'Organization runner registration token: ' GITHUB_RUNNER_AGENTICHOMELAB_TOKEN
export GITHUB_RUNNER_AGENTICHOMELAB_TOKEN
printf '\n'
ansible-playbook -i /approved/private/config/truenas/github-runner-inventory.yml \
  --extra-vars @/approved/private/config/truenas/github-runner-instances.yml \
  --ask-become-pass github-runner.yml
unset GITHUB_RUNNER_AGENTICHOMELAB_TOKEN
```

The playbook consumes the token only during the registration command and
suppresses that task's output. No PAT or long-lived GitHub credential is used.
Run the Ansible play again without a registration token to confirm
idempotence. Ansible prompts for the Ubuntu administrator's sudo password;
do not store it in the inventory or variable file.

An organization runner can serve the repositories permitted by the
organization's existing runner settings. Personal-account repositories need
separate repository-level instances. Add one list item per repository using
`scope_type: repository`, the repository owner and name, a unique runner name,
and a dedicated short-lived token environment variable. The organization
runner item must remain in the full desired list when overriding that list.
Jobs can select any configured runner with the standard self-hosted labels and
`homelab-ci`; this repository's manual smoke workflow demonstrates the label
selector without changing application workflows.

To remove an instance, first set its `state` to `absent` and add a
`removal_token_env` field. Generate a short-lived removal token in the same
GitHub scope, confirm the runner is idle, pass the token through that
controller environment variable, and run Ansible. The playbook stops and
uninstalls its service, deregisters the runner, and removes its install and
work directories. Remove the `absent` entry after the run. To change an
existing runner's registration scope or name, remove it first and then add the
new instance.

## Updates, troubleshooting and rebuilds

The runner version and official release SHA-256 are pinned in
`ansible/group_vars/all.yml`. GitHub may also update a running runner to a
required compatible release. For a reproducible update, schedule maintenance
while the runner is idle, verify the new x64 version and checksum in the official
[actions/runner release](https://github.com/actions/runner/releases), update
both variables together, review the diff, and run the Ansible playbook. It
downloads the package with checksum verification, replaces it in place, and
restarts each service while preserving its registration and distinct work
directory.

Useful checks on the VM:

```sh
sudo systemctl status docker
sudo docker run --rm hello-world
sudo systemctl list-units 'actions.runner.*.service'
sudo journalctl -u 'actions.runner.*.service' --since today
```

Runner diagnostic logs are under each installation directory's `_diag/`.
Check GitHub's runner status and the guest's outbound DNS/HTTPS connectivity
when a runner is offline. The VM requires outbound GitHub access; Ansible uses
the existing network and SSH route.

The VM, Docker images, caches and runner work directories are disposable and
have no dedicated backup or snapshot automation. For a rebuild, deregister
instances with short-lived removal tokens, destroy the reviewed OpenTofu
resources, recreate the VM from this root, repeat the Ubuntu install, and run
the same Ansible playbook. Do not retain or restore the old VM disk as part of
the normal rebuild.

## GitHub repository access and security settings

This deployment is approved to serve all current and future organization
repositories, public and private, plus the active repositories under the
operator's personal account. In the organization, configure the existing
**Default** self-hosted runner group for **All repositories** and enable public
repository access. Preserve the existing private repository access. This
applies to future organization repositories without maintaining a repository
allowlist.

Personal repositories use repository-level runner registrations. Enumerate the
operator's active repositories with the GitHub CLI, compare them to the
protected `github-runner-instances.yml`, and add one repository entry for each
missing registration. Archived historical repositories are not active CI
consumers. Continue to include the `homelab-ci` label and use a separate
short-lived token environment variable for each new scope.

Require approval for public repository fork pull-request workflows from **all
external contributors**. Keep fork pull-request workflows disabled for private
repositories, with secrets and write tokens unavailable. Verify these values
in each account's GitHub Actions settings or through the Actions permissions
API. Approval is separate from runner-group access.

The operator accepts that public workflows, including approved fork pull
requests, can execute untrusted repository code on the persistent VM and shared
Docker daemon. This deployment retains that shared architecture and does not
add repository-specific runner groups, network isolation, or ephemeral
workers. Jobs request the runner with
`runs-on: [self-hosted, linux, x64, homelab-ci]`.

For acceptance, dispatch the dedicated `Self-hosted runner smoke test` from
each required public and private repository. It verifies Linux x86-64, Docker
daemon access, and a `hello-world` container. The organization-level test must
use a repository allowed by the Default group.
