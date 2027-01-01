# OIDC (Zitadel) end-to-end auth. Headlamp (and any kubectl context set
# up the same way) logs the user in against Zitadel and forwards the
# resulting id_token to the API server; these flags make the API server
# validate it and map it to a user for RBAC (see
# k3s-objects/oidc-admin-rbac.yaml). The audience is the Headlamp Zitadel
# client_id, read from the environment variable HEADLAMP_OIDC_CLIENT_ID
# (exported by flake.nix from OpenBao), so `tofu apply` (which creates the
# Zitadel app) must precede rendering, and topf must run inside the nix
# devshell with `bao` logged in. Rendering fails if the variable is empty:
# an empty audience with an issuer set makes the API server refuse to start.
# Additive: existing PKI / ServiceAccount auth is untouched, and if
# Zitadel is unreachable only OIDC logins fail (JWKS fetch is retried,
# startup is not blocked on k8s 1.36).
# Talos 1.14 rejects the --oidc-* flags; same settings as structured
# AuthenticationConfiguration. The email_verified rule reproduces what
# --oidc-username-claim=email enforced implicitly.
# The next line aborts the render when the variable is empty: templates have
# no `fail` function, but looking up a missing map key is an error.
{{- if not (env "HEADLAMP_OIDC_CLIENT_ID") }}{{ (dict).HEADLAMP_OIDC_CLIENT_ID_is_not_set__run_in_the_nix_devshell_with_bao_logged_in }}{{ end }}
apiVersion: v1alpha1
kind: KubeAuthenticationConfig
configuration:
  jwt:
    - issuer:
        url: https://auth.kirillorlov.pro
        audiences:
          # quoted: an unquoted numeric client_id becomes a YAML int and fails
          # Talos' typed validation of AuthenticationConfiguration
          - {{ env "HEADLAMP_OIDC_CLIENT_ID" | quote }}
      claimValidationRules:
        - expression: "claims.?email_verified.orValue(true) == true"
          message: email must be verified
      claimMappings:
        username:
          claim: email
          prefix: "oidc:"
