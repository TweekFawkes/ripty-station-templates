# Ripty Headquarters on Google Cloud

## Welcome

<walkthrough-tutorial-duration duration="10"></walkthrough-tutorial-duration>

This tutorial puts a Ripty Headquarters on one Compute Engine VM. The script `deploy.sh` makes a
firewall rule and an Ubuntu 24.04 LTS VM (e2-small, 2 GB of memory). The VM runs Ripty's one-line
installer with your license key at its first boot. You do not need ssh.

You need:

- A Google Cloud project with billing on.
- Your Ripty license key. The portal copied it when you chose Deploy to Google Cloud, and you can
  copy it again from your Licenses page.

Choose **Start**.

## Pick the project

<walkthrough-project-setup billing="true"></walkthrough-project-setup>

Set the project for this terminal and turn on the Compute Engine API:

```bash
gcloud config set project <walkthrough-project-id/>
gcloud services enable compute.googleapis.com
```

If `gcloud` says it has no credentialed account, run `gcloud auth login` and follow the link it
prints. Cloud Shell opens a repository it does not know in a temporary session, which does not
carry your sign-in.

## Check the plan

Print the `gcloud` commands the script would run. This makes nothing and asks for no key:

```bash
bash deploy.sh --dry-run
```

Read the output. There is one firewall rule for ports 7103, 12197, 12199, 80 and 443 (the console,
its API, the Station channel and HTTPS) and one VM with its user data. The license key shows as
`RIPTY_LICENSE_KEY_REDACTED` in this output.

Useful options, all optional:

- `--zone us-central1-a` is the default. Pick the zone nearest to you.
- `--machine-type e2-small` is the default, 2 GB of memory. Use an x86_64 type with at least 2 GB.
- `--allowed-cidr 0.0.0.0/0` is who may reach Headquarters. Stations dial port 12199 from wherever
  they run, so a narrower range must include them, and the HTTPS certificate needs 443 open to the
  Internet.
- `--name ripty-hq` is the VM name. Use another name for a second Headquarters in the same project.

## Create Headquarters

Run the script, with any options you chose. It asks for the license key and hides what you type:

```bash
bash deploy.sh
```

Paste the key (the portal copied it to your clipboard) and press Enter. The script creates the
firewall rule and the VM, then prints the VM's name, external IP address and console URL.

## Sign in

The VM needs a few minutes to download Ripty, install it and start it. Open the console URL the
script printed, `http://<external IP>:7103/`. When the page answers, choose **Sign in with your
license key**, paste the key and choose a password. If it does not answer after ten minutes:

- Wait a little longer: the first start unpacks about 330 MB and installs Python packages.
- Read the install log on the VM. A project's default network usually has an ssh rule already. If
  yours has none, add a firewall rule for `tcp:22` from your own address to the `ripty-hq` tag.
  Then:

```bash
gcloud compute ssh ripty-hq --zone us-central1-a --command 'sudo cat /var/log/ripty-install.log'
```

- If the script stopped before it made the VM (a zone with no free capacity, for example), run it
  again, with `--zone` set to another zone if you like. No delete is needed then. The script keeps
  a firewall rule that already exists.

## Clean up

Once Headquarters answers, remove the license key from the VM's metadata. Headquarters keeps its
own copy of the key under `/etc/ripty`:

```bash
gcloud compute instances remove-metadata ripty-hq --zone us-central1-a --keys user-data
```

To remove Headquarters later, delete the VM and its firewall rule:

```bash
gcloud compute instances delete ripty-hq --zone us-central1-a
gcloud compute firewall-rules delete ripty-hq-ports
```

<walkthrough-conclusion-trophy></walkthrough-conclusion-trophy>

Your Headquarters is running on Google Cloud.
