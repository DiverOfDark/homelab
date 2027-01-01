# TOPF does not set the hostname from `host` in topf.yaml by itself.
apiVersion: v1alpha1
kind: HostnameConfig
auto: "off"
hostname: {{ .Node.Host }}
