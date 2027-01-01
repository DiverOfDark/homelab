# Static LAN address of a home node; interface and VIP flag come from the
# node's `data` in topf.yaml.
apiVersion: v1alpha1
kind: LinkConfig
name: {{ .Node.Data.interface }}
addresses:
  - address: {{ .Node.IP }}/23
routes:
  - gateway: 192.168.178.1
    metric: 1024
---
apiVersion: v1alpha1
kind: ResolverConfig
nameservers:
  - address: 192.168.178.2
  - address: 192.168.178.1 # MikroTik: forwards to Pi-hole, public resolvers while it is down
{{- if .Node.Data.vip }}
---
# Kubernetes API VIP (the cluster endpoint), announced over L2.
apiVersion: v1alpha1
kind: Layer2VIPConfig
name: 192.168.179.2
link: {{ .Node.Data.interface }}
{{- end }}
