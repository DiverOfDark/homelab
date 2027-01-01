# Workers accept only trustd server certificates that carry the trustd key
# usage. Needs every control plane on Talos 1.15+, which issues them.
{{- if eq .Node.Role "worker" }}
machine:
  features:
    trustdCheckExtKeyUsage: true
{{- end }}
