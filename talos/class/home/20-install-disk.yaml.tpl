# System disk by stable wwid (`installDiskWwid` in topf.yaml), never by
# device name: with install wipe a wrong disk is a wiped Ceph OSD.
apiVersion: v1alpha1
kind: UnattendedInstallConfig
provisioning:
  diskSelector:
    match: disk.wwid == {{ .Node.Data.installDiskWwid | quote }}
