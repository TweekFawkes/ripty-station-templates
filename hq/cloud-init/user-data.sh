#!/bin/bash
# Ripty Headquarters, installed at the VM's first boot with the one-line installer.
#
# Put your license key between the single quotes of the next line (replace the whole placeholder)
# and paste this script wherever the cloud takes user data. On DigitalOcean that is "Advanced
# options, Add initialization scripts"; any cloud-init VM takes it as user data. The key is a secret
# until the VM is up: the cloud keeps this script with the VM, so do not share a filled-in copy.
#
# The VM must be x86_64 Ubuntu 22.04 or later with at least 2 GiB of memory and outbound Internet
# access. Open TCP 7103, 12197, 12199, 80 and 443 to the networks that should reach Headquarters.
# The install takes a few minutes. Its log is /var/log/ripty-install.log. When it is done, open
# http://<the VM's public IP>:7103/ and choose "Sign in with your license key".
LICENSE_KEY='@@RIPTY_LICENSE_KEY@@'
(umask 077; : >>/var/log/ripty-install.log)
exec >>/var/log/ripty-install.log 2>&1
echo "ripty-install: start $(date -u +%Y-%m-%dT%H:%M:%SZ)"
case "$LICENSE_KEY" in
  '' | '@@'*)
    echo "ripty-install: the license key was not put into this script"
    exit 2
    ;;
esac
if ! [[ $LICENSE_KEY =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "ripty-install: the license key may only hold letters, digits, '.', '_' and '-'"
  exit 2
fi
set -o pipefail
curl -fsSL --retry 5 --retry-delay 10 --retry-connrefused https://activation.ripty.io/install.sh | bash -s -- "$LICENSE_KEY"
STATUS=$?
echo "ripty-install: installer exit $STATUS"
exit $STATUS
