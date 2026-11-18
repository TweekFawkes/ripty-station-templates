# Ripty Headquarters templates

Four ways to create a Ripty Headquarters in your own cloud account without making a VM by hand or
logging in over SSH. Each one takes your **license key** as its one required input, boots an x86_64
Ubuntu VM with 2 GiB of memory, and runs the one-line installer as root:

```
curl -fsSL https://activation.ripty.io/install.sh | bash -s -- '<your license key>'
```

When the install is done (a few minutes: the first start unpacks about 330 MB and installs Python
packages), open the console URL, `http://<the VM's public IP>:7103/`, and choose **Sign in with your
license key**. Nothing else is needed: no SSH, no generated password.

These are not the Station templates. The Station templates under `deploy/<group>/` join a Station to
an existing Headquarters (inputs: its address, a one-day join token and pins). These install
Headquarters itself, with the license key, which is long-lived. No file here holds a key.

| Template | Files | Key input |
| --- | --- | --- |
| AWS CloudFormation | `aws/ripty-hq.yaml` | Parameter `LicenseKey` (`NoEcho`) |
| Azure ARM ("Deploy to Azure") | `azure/azuredeploy.json` | Parameter `licenseKey` (`securestring`) |
| Google Cloud Shell | `gcp/deploy.sh`, `gcp/tutorial.md` | Hidden prompt, or `RIPTY_LICENSE_KEY` |
| User data (DigitalOcean, any cloud-init VM) | `cloud-init/user-data.sh` | The placeholder, below |

`hq-templates.json` is the manifest (the same entry shape as the Station manifests). The Console's
Add Station wizard never lists these files: its catalog reads only `deploy/*/station-templates.json`.

## What each one makes

- **Size**: x86_64 with 2 GiB of memory or more. The Ripty binary is linux-x64 only, so there are no
  Graviton or Ampere sizes. AWS `t3.small`, Azure `Standard_B2als_v2` (4 GiB; see below), Google
  Cloud `e2-small`, DigitalOcean `s-1vcpu-2gb`. Disk: 30 GiB on AWS, Azure and Google Cloud (a droplet has its own).
- **Image**: Ubuntu 24.04 LTS (AWS: the public SSM parameter
  `/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id`).
- **Ports** the console role binds, all opened to `AllowedCidr` (default: anyone): TCP **7103** (the
  console), **12197** (its API) and **12199** (the Station channel; Stations dial it from wherever they
  run). Also TCP **80** and **443**: a first install on a public IPv4 address names Headquarters
  `https://<a-b-c-d>.sslip.io/` and Caddy orders its certificate over 443, and 80 serves the `www`
  Meeting Site and an own-domain certificate (Settings, Domains). Plain HTTP on 7103 stays open as a
  fallback. SSH (22) stays **closed**, except on a DigitalOcean droplet, which has no firewall unless
  you add one.
- **Role**: the installer's default (`all`): Headquarters with a Home Station beside it. The Meeting
  Sites' own ports (8080, 8000) are not opened by these templates; open them in the cloud's firewall
  if you want the Home Station's other Meeting Sites reachable from outside.
- **Output**: `ConsoleUrl` (AWS), `consoleUrl` (Azure), a printed `Console URL` (Google Cloud). On
  DigitalOcean the droplet's address is on its page.
- **Install log**: `/var/log/ripty-install.log` on the VM (every template writes it there).

### AWS: `aws/ripty-hq.yaml`

Parameters: `LicenseKey` (first, required, hidden), `InstanceType` (default `t3.small`; x86_64 types
only), `AllowedCidr` (default `0.0.0.0/0`), `KeyName` and `SshCidr` (optional; there is no SSH rule
unless both are set), `VpcId` and `SubnetId` (optional; both empty means the account's default VPC;
an account with no default VPC sets both; CloudFormation refuses a stack with only one), `ImageId` (the SSM parameter above). The instance asks for
IMDSv2 (`HttpTokens: required`, hop limit 1). Output: `ConsoleUrl`, `InstanceId`, `PublicIp`.

Do not update the stack after Canonical moves the SSM parameter: CloudFormation would replace the
instance, and Headquarters keeps its data on the disk.

### Azure: `azure/azuredeploy.json`

Parameters: `licenseKey` (`securestring`, required), `vmSize` (default `Standard_B2als_v2`), `allowedCidr`
(default `*`), `location` (default the resource group's), `adminPassword` (a `securestring` that
defaults to `[newGuid()]`, so the form asks for nothing else; nobody needs it, because Headquarters
is set up with the license key and the network security group keeps port 22 closed). Output:
`consoleUrl`, `vmName`, `publicIpAddress`.

`vmSize` offers `Standard_B2als_v2` (AMD, 2 vCPUs, 4 GiB), `Standard_B2ls_v2` (Intel, 2 vCPUs, 4 GiB),
`Standard_B2s_v2` (Intel, 2 vCPUs, 8 GiB) and `Standard_D2s_v5`. Not the B-series v1 sizes
(`Standard_B1ms`, 2 GiB, and the rest): Microsoft announced their retirement for 2028-11-15, and a
subscription made since July 2026 cannot deploy them (`NotAvailableForSubscription`). The v2 B-series
has no 2 GiB size (its 1 GiB sizes are too small), so the smallest choice is 4 GiB.

**The Deploy to Azure button cannot prefill a parameter from the URL.** The link carries only the
template's address: the Azure portal's custom deployment page opens a form and the customer fills the
parameters in. Microsoft documents no query-string prefill (checked 2026-11-14; the only way to
change what the form shows is to change the template's own defaults). So the portal copies the key to
the clipboard and the customer pastes it into **License key**.

### Google Cloud: `gcp/deploy.sh` and `gcp/tutorial.md`

Run in Cloud Shell (the tutorial walks through it). The script reads the key from `RIPTY_LICENSE_KEY`
or a hidden prompt, uses the gcloud default project, makes a firewall rule `ripty-hq-ports` for the
network tag `ripty-hq`, then an `e2-small` Ubuntu 24.04 instance `ripty-hq`. The installer goes in
**user-data** metadata (cloud-init runs it once), not `startup-script` metadata, which would run at
every boot. `--dry-run` prints the `gcloud` commands with the key hidden. Options: `--project`,
`--zone` (default `us-central1-a`), `--machine-type`, `--allowed-cidr`, `--network`, `--subnet`,
`--name`. It prints the console URL.

### User data: `cloud-init/user-data.sh`

A bash script for DigitalOcean's **Advanced options, Add initialization scripts**, or any cloud-init
VM's user data. It has one placeholder for the key:

```
LICENSE_KEY='@@RIPTY_LICENSE_KEY@@'
```

The placeholder is `@@RIPTY_LICENSE_KEY@@`, written once in the file, between the single quotes. A
tool that fills the script replaces that whole token (the portal does it in the browser) and nothing
else; a script that still holds the token, or an empty value, exits 2 and says so in the log.

## Where they are hosted

For each beta version `X.Y.Z` (`tools/beta_release.py publish-templates`, run by `/beta-release`):

- S3 bucket `ripty-connector-templates` (us-east-1), public read:

  ```
  https://ripty-connector-templates.s3.us-east-1.amazonaws.com/hq/<version>/<cloud>/<file>
  ```

  for example `.../hq/<version>/aws/ripty-hq.yaml`, `.../azure/azuredeploy.json`,
  `.../gcp/deploy.sh`, `.../gcp/tutorial.md`, `.../cloud-init/user-data.sh`; and this `README.md` at
  `.../hq/<version>/README.md`.
- The public repository `TweekFawkes/ripty-station-templates`, under `hq/`, at tag `v<version>`
  (`hq/gcp/deploy.sh`, ...). The `hq` files go to the bucket only after that tag is pushed, because the
  Cloud Shell link clones it.

## Launch URLs

`<version>` is the beta version, `<encoded template URL>` is the bucket URL above, percent-encoded.
None holds the license key: it is long-lived, and URLs land in history and logs.

- **AWS quick-create**, stack name `ripty-hq`, region `us-east-1`:

  ```
  https://console.aws.amazon.com/cloudformation/home?region=us-east-1#/stacks/quickcreate?templateURL=<encoded URL of hq/<version>/aws/ripty-hq.yaml>&stackName=ripty-hq
  ```

- **Deploy to Azure**:

  ```
  https://portal.azure.com/#create/Microsoft.Template/uri/<encoded URL of hq/<version>/azure/azuredeploy.json>
  ```

  The Azure portal reads the template from the browser, so the bucket answers its origin (CORS:
  `ensure-template-cors`).
- **Google Cloud Shell** (repository, tag, workspace, tutorial):

  ```
  https://shell.cloud.google.com/cloudshell/editor?cloudshell_git_repo=https://github.com/TweekFawkes/ripty-station-templates&cloudshell_git_branch=v<version>&cloudshell_workspace=hq/gcp&cloudshell_tutorial=tutorial.md
  ```

- **DigitalOcean droplet create** (image, size, region):

  ```
  https://cloud.digitalocean.com/droplets/new?image=ubuntu-24-04-x64&size=s-1vcpu-2gb&region=nyc3
  ```

  DigitalOcean's create page takes no user data from the URL. The customer pastes the filled script
  under **Advanced options, Add initialization scripts**.

## The key in the VM's user data (accepted for v1)

Every template keeps the key in the instance's user data. That is readable on the VM through the
instance metadata service (IMDSv2 on AWS, where the template requires tokens) and in the stack or
deployment parameters of your own account (`NoEcho` and `securestring` hide it in the consoles, not
from someone who can read the instance's metadata). Today's one-line command puts it in shell history
and `ps` as well. Once Headquarters answers you can remove it from the cloud's copy (Google Cloud:
`gcloud compute instances remove-metadata ripty-hq --keys user-data`); Headquarters keeps its own
copy of the key under `/etc/ripty`.

## Before a version carries these

A Headquarters made from these templates leaves SSH closed (AWS, Azure) and Azure's VM password is
one nobody knows, so it is usable only on a beta that carries the license-key sign-in on the
Headquarters sign-in page. The templates go public with the first `/beta-release` after that sign-in
merged; until then nothing links to them.
