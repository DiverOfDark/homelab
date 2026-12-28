#!/usr/bin/env bash
# Creates the VM `quasar-runner` on the workstation (quasar): a Debian 13 guest in the
# system libvirt, on its NAT network, that the `github_runner` role then turns into a
# GitHub Actions runner. Run once, as a member of the `libvirt` group; needs virsh,
# qemu-img, xorriso and curl. Removing the VM again:
#   virsh -c qemu:///system destroy quasar-runner
#   virsh -c qemu:///system undefine quasar-runner --nvram --remove-all-storage
set -euo pipefail

NAME=quasar-runner
VCPUS=${VCPUS:-16}
MEMORY_GIB=${MEMORY_GIB:-20}
# Thin: the file takes what the guest has written, and the role's fstrim after each job
# gives freed blocks back (discard=unmap below).
DISK_GIB=${DISK_GIB:-150}
# Fixed, so the DHCP reservation below and ansible's inventory can name the address.
MAC=52:54:00:71:75:61
IP=192.168.122.10
SSH_PORT=22320
SSH_KEY=${SSH_KEY:-$HOME/.ssh/id_rsa.pub}
# The image with the full kernel: `genericcloud` ships the cloud kernel.
IMAGE_URL=https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-amd64.qcow2
IMAGE=${IMAGE:-}

export LIBVIRT_DEFAULT_URI=qemu:///system
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if virsh dominfo "$NAME" >/dev/null 2>&1; then
  echo "$NAME already exists" >&2
  exit 1
fi

if [ -z "$IMAGE" ]; then
  IMAGE=$work/debian.qcow2
  curl -fsSL -o "$IMAGE" "$IMAGE_URL"
fi

# Root disk: the cloud image, grown to its full size (cloud-init grows the filesystem).
cp "$IMAGE" "$work/disk.qcow2"
qemu-img resize "$work/disk.qcow2" "${DISK_GIB}G"
virsh vol-create-as default "$NAME.qcow2" "${DISK_GIB}G" --format qcow2
virsh vol-upload --pool default "$NAME.qcow2" "$work/disk.qcow2"

# cloud-init: the login ansible uses, and sshd on the port the base role keeps it on.
cat >"$work/meta-data" <<META
instance-id: $NAME
local-hostname: $NAME
META
cat >"$work/user-data" <<USER
#cloud-config
users:
  - name: diverofdark
    groups: [sudo]
    shell: /bin/bash
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    ssh_authorized_keys:
      - $(cat "$SSH_KEY")
write_files:
  - path: /etc/ssh/sshd_config.d/10-port.conf
    content: |
      Port $SSH_PORT
runcmd:
  - systemctl restart ssh
USER
xorriso -as mkisofs -quiet -volid cidata -joliet -rock \
  -o "$work/seed.iso" "$work/user-data" "$work/meta-data"
virsh vol-create-as default "$NAME-seed.iso" "$(stat -c %s "$work/seed.iso")" --format raw
virsh vol-upload --pool default "$NAME-seed.iso" "$work/seed.iso"

if ! virsh net-dumpxml default | grep -q "$MAC"; then
  virsh net-update default add ip-dhcp-host \
    "<host mac='$MAC' name='$NAME' ip='$IP'/>" --live --config
fi

pool=$(virsh pool-dumpxml default | sed -n 's|.*<path>\(.*\)</path>.*|\1|p')
cat >"$work/domain.xml" <<XML
<domain type='kvm'>
  <name>$NAME</name>
  <memory unit='GiB'>$MEMORY_GIB</memory>
  <vcpu>$VCPUS</vcpu>
  <os firmware='efi'>
    <type arch='x86_64' machine='q35'>hvm</type>
    <firmware>
      <feature enabled='no' name='secure-boot'/>
    </firmware>
  </os>
  <features><acpi/><apic/></features>
  <!-- The host's CPU as it is, svm included: the jobs start QEMU VMs of their own. -->
  <cpu mode='host-passthrough' check='none' migratable='off'/>
  <clock offset='utc'/>
  <devices>
    <disk type='file' device='disk'>
      <driver name='qemu' type='qcow2' discard='unmap'/>
      <source file='$pool/$NAME.qcow2'/>
      <target dev='vda' bus='virtio'/>
    </disk>
    <disk type='file' device='cdrom'>
      <driver name='qemu' type='raw'/>
      <source file='$pool/$NAME-seed.iso'/>
      <target dev='sda' bus='sata'/>
      <readonly/>
    </disk>
    <interface type='network'>
      <mac address='$MAC'/>
      <source network='default'/>
      <model type='virtio'/>
    </interface>
    <console type='pty'/>
    <rng model='virtio'><backend model='random'>/dev/urandom</backend></rng>
    <!-- Memory the guest frees goes back to the host, so an idle runner holds little. -->
    <memballoon model='virtio' freePageReporting='on'/>
  </devices>
</domain>
XML
virsh define "$work/domain.xml"
virsh autostart "$NAME"
virsh start "$NAME"
echo "started $NAME: ssh -p $SSH_PORT diverofdark@$IP"
