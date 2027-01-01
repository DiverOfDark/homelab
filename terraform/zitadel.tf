# OpenBao (Vault-compatible) provider
provider "vault" {
  address          = "https://openbao.kirillorlov.pro"
  token            = var.openbao_token
  skip_child_token = true
}

# Read Zitadel service account key from OpenBao
ephemeral "vault_kv_secret_v2" "zitadel_key" {
  mount = "secret"
  name  = "zitadel/terraform-token"
}

# Zitadel provider using JWT service account key from OpenBao
provider "zitadel" {
  domain           = "auth.kirillorlov.pro"
  jwt_profile_json = ephemeral.vault_kv_secret_v2.zitadel_key.data["sa_jwt_key"]
}

# The zitadel provider has no write-only attributes, so these secrets sit in
# regular state-persisted arguments — they come in as TF_VARs from OpenBao
# (exported by flake.nix) instead of deprecated vault data sources.
variable "google_oauth_client_id" {
  description = "Google OAuth client id (OpenBao secret/google/oauth; exported by flake.nix)"
  type        = string
}

variable "google_oauth_client_secret" {
  description = "Google OAuth client secret (OpenBao secret/google/oauth; exported by flake.nix)"
  type        = string
  sensitive   = true
}

variable "mailgun_user" {
  description = "Mailgun SMTP user (OpenBao secret/mailgun; exported by flake.nix)"
  type        = string
}

variable "mailgun_password" {
  description = "Mailgun SMTP password (OpenBao secret/mailgun; exported by flake.nix)"
  type        = string
  sensitive   = true
}

variable "twilio_sid" {
  description = "Twilio SID (OpenBao secret/twilio; exported by flake.nix)"
  type        = string
  sensitive   = true
}

variable "twilio_token" {
  description = "Twilio token (OpenBao secret/twilio; exported by flake.nix)"
  type        = string
  sensitive   = true
}

variable "twilio_sender_number" {
  description = "Twilio sender number (OpenBao secret/twilio; exported by flake.nix)"
  type        = string
}

resource "zitadel_project" "homelab" {
  name   = "Homelab"
  org_id = var.zitadel_org_id
}

# --- Google Identity Provider ---



resource "zitadel_org_idp_google" "google" {
  org_id              = var.zitadel_org_id
  name                = "Google"
  client_id           = var.google_oauth_client_id
  client_secret       = var.google_oauth_client_secret
  scopes              = ["openid", "profile", "email"]
  is_linking_allowed  = true
  is_creation_allowed = false
  is_auto_creation    = false
  is_auto_update      = true
  auto_linking        = "AUTO_LINKING_OPTION_EMAIL"
}

# --- OIDC Applications ---

resource "zitadel_application_oidc" "argocd" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "ArgoCD"
  redirect_uris               = ["https://argo.kirillorlov.pro/auth/callback"]
  post_logout_redirect_uris   = ["https://argo.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "grafana" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Grafana"
  redirect_uris               = ["https://grafana.kirillorlov.pro/login/generic_oauth"]
  post_logout_redirect_uris   = ["https://grafana.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "velero" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Velero"
  redirect_uris               = ["https://velero.kirillorlov.pro/login"]
  post_logout_redirect_uris   = ["https://velero.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "actual_budget" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Actual Budget"
  redirect_uris               = ["https://money.kirillorlov.pro/openid/callback"]
  post_logout_redirect_uris   = ["https://money.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "vaultwarden" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Vaultwarden"
  redirect_uris               = ["https://vaultwarden.kirillorlov.pro/identity/connect/oidc-signin"]
  post_logout_redirect_uris   = ["https://vaultwarden.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "readur" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Readur"
  redirect_uris               = ["https://readur.kirillorlov.pro/api/auth/oidc/callback", "https://readur.kirillorlov.pro/auth/callback"]
  post_logout_redirect_uris   = ["https://readur.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "forgejo" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Forgejo"
  redirect_uris               = ["https://git.kirillorlov.pro/user/oauth2/zitadel/callback"]
  post_logout_redirect_uris   = ["https://git.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "phos" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Phos"
  redirect_uris               = ["https://phos.kirillorlov.pro/api/auth/callback"]
  post_logout_redirect_uris   = ["https://phos.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "phos_android" {
  org_id                    = var.zitadel_org_id
  project_id                = zitadel_project.homelab.id
  name                      = "Phos Android"
  redirect_uris             = ["dev.phos.android://callback", "http://localhost:3000/callback"]
  post_logout_redirect_uris = ["dev.phos.android://callback", "http://localhost:3000"]
  response_types            = ["OIDC_RESPONSE_TYPE_CODE"]
  # Refresh Token grant required: the app requests offline_access and login
  # fails outright without it.
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE", "OIDC_GRANT_TYPE_REFRESH_TOKEN"]
  app_type                    = "OIDC_APP_TYPE_NATIVE"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_NONE"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "headscale" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Headscale"
  redirect_uris               = ["https://headscale.kirillorlov.pro/oidc/callback"]
  post_logout_redirect_uris   = ["https://headscale.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "headplane" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Headplane"
  redirect_uris               = ["https://headplane.kirillorlov.pro/admin/oidc/callback"]
  post_logout_redirect_uris   = ["https://headplane.kirillorlov.pro/admin"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

resource "zitadel_application_oidc" "headlamp" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.homelab.id
  name                        = "Headlamp"
  # Shared with the GitImage status UI (k3s-apps/gitimage.yaml) and AppBahn's UI
  # (k3s-apps/appbahn.yaml): the kube-apiserver accepts only this client_id as OIDC
  # audience, and both UIs forward their id_token the same way.
  redirect_uris = [
    "https://headlamp.kirillorlov.pro/oidc-callback",
    "https://gitimage.kirillorlov.pro/auth/callback",
    "https://appbahn.kirillorlov.pro/auth/callback",
  ]
  post_logout_redirect_uris   = ["https://headlamp.kirillorlov.pro"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

# --- Ceph Dashboard (OAuth2 via oauth2-proxy) ---
#
# Ceph 21's mgr image (Rocky 10 / EPEL 10) no longer ships python3-saml, so
# the old SAML2 app is gone. The dashboard's OAuth2 SSO trusts an access token
# handed to it by oauth2-proxy (k3s-apps/ceph-dashboard-sso.yaml) and maps
# Zitadel project roles onto dashboard roles, so the app lives in its own
# project: project_role_check makes Zitadel refuse login to anyone without a
# Ceph role, and the role key must match a dashboard system role name
# (administrator, read-only, block-manager, ...).
resource "zitadel_project" "ceph" {
  name                   = "Ceph"
  org_id                 = var.zitadel_org_id
  project_role_assertion = true
  project_role_check     = true
}

resource "zitadel_project_role" "ceph_administrator" {
  org_id       = var.zitadel_org_id
  project_id   = zitadel_project.ceph.id
  role_key     = "administrator"
  display_name = "Ceph administrator"
}

data "zitadel_human_users" "kirill" {
  org_id       = var.zitadel_org_id
  email        = "diverofdark@gmail.com"
  email_method = "TEXT_QUERY_METHOD_EQUALS"
}

resource "zitadel_user_grant" "kirill_ceph_administrator" {
  org_id     = var.zitadel_org_id
  project_id = zitadel_project.ceph.id
  user_id    = one(data.zitadel_human_users.kirill.user_ids)
  role_keys  = [zitadel_project_role.ceph_administrator.role_key]
}

resource "zitadel_application_oidc" "ceph_dashboard" {
  org_id                    = var.zitadel_org_id
  project_id                = zitadel_project.ceph.id
  name                      = "Ceph Dashboard"
  redirect_uris             = ["https://ceph.kirillorlov.pro/oauth2/callback"]
  post_logout_redirect_uris = ["https://ceph.kirillorlov.pro"]
  response_types            = ["OIDC_RESPONSE_TYPE_CODE"]
  # refresh tokens let oauth2-proxy renew the access token the dashboard reads
  grant_types      = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE", "OIDC_GRANT_TYPE_REFRESH_TOKEN"]
  app_type         = "OIDC_APP_TYPE_WEB"
  auth_method_type = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version          = "OIDC_VERSION_1_0"
  # The dashboard decodes the access token itself (roles from
  # urn:zitadel:iam:org:project:roles), so it must be a JWT carrying roles.
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  access_token_role_assertion = true
  id_token_role_assertion     = true
  id_token_userinfo_assertion = true
}

# --- Instance-wide OIDC token lifetimes ---

# Singleton instance settings (affects ALL apps, not just Phos). The idle
# expiration bounds how long an untouched phone can still refresh silently;
# bumped from Zitadel's 30d default to 90d. Access/id/refresh lifetimes are
# kept at the Zitadel defaults, just codified here.
resource "zitadel_default_oidc_settings" "default" {
  access_token_lifetime         = "12h0m0s"
  id_token_lifetime             = "12h0m0s"
  refresh_token_expiration      = "2160h0m0s" # 90d absolute
  refresh_token_idle_expiration = "2160h0m0s" # 90d idle (default was 720h/30d)
}

# --- Email Provider (Mailgun SMTP) ---

resource "zitadel_email_provider_smtp" "mailgun" {
  sender_address   = "auth@kirillorlov.pro"
  sender_name      = "Homelab Auth"
  tls              = true
  host             = "smtp.eu.mailgun.org:587"
  user             = var.mailgun_user
  password         = var.mailgun_password
  reply_to_address = "auth@kirillorlov.pro"
  description      = "Mailgun SMTP"
  set_active       = true
}

# --- SMS Provider (Twilio) ---

resource "zitadel_sms_provider_twilio" "twilio" {

  sid           = var.twilio_sid
  sender_number = var.twilio_sender_number
  token         = var.twilio_token
  set_active    = true
}

# --- LiteLLM (LLM gateway, k3s-apps/litellm.yaml) ---
#
# Its admin UI signs in through Zitadel. Anyone who can sign in becomes a
# LiteLLM user, so the app has its own project with project_role_check: only
# users granted a role here get past Zitadel at all. LiteLLM makes the user
# whose id is PROXY_ADMIN_ID its admin; that id is the Zitadel user id (the
# `sub` claim), handed over through OpenBao below.
resource "zitadel_project" "litellm" {
  name               = "LiteLLM"
  org_id             = var.zitadel_org_id
  project_role_check = true
}

resource "zitadel_project_role" "litellm_admin" {
  org_id       = var.zitadel_org_id
  project_id   = zitadel_project.litellm.id
  role_key     = "admin"
  display_name = "LiteLLM admin"
}

resource "zitadel_user_grant" "kirill_litellm_admin" {
  org_id     = var.zitadel_org_id
  project_id = zitadel_project.litellm.id
  user_id    = one(data.zitadel_human_users.kirill.user_ids)
  role_keys  = [zitadel_project_role.litellm_admin.role_key]
}

resource "zitadel_application_oidc" "litellm" {
  org_id                      = var.zitadel_org_id
  project_id                  = zitadel_project.litellm.id
  name                        = "LiteLLM"
  redirect_uris               = ["https://litellm.kirillorlov.pro/sso/callback"]
  post_logout_redirect_uris   = ["https://litellm.kirillorlov.pro/ui"]
  response_types              = ["OIDC_RESPONSE_TYPE_CODE"]
  grant_types                 = ["OIDC_GRANT_TYPE_AUTHORIZATION_CODE"]
  app_type                    = "OIDC_APP_TYPE_WEB"
  auth_method_type            = "OIDC_AUTH_METHOD_TYPE_BASIC"
  version                     = "OIDC_VERSION_1_0"
  access_token_type           = "OIDC_TOKEN_TYPE_JWT"
  id_token_userinfo_assertion = true
}

# The master key signs in to the API as admin and is what the LiteLLM tofu
# provider will use; the salt key encrypts credentials LiteLLM stores in its
# database and must never change once anything is stored. Both must start
# with "sk-". Consumed in-cluster by ESO (k3s-apps/litellm.yaml).
resource "random_password" "litellm_master_key" {
  length  = 48
  special = false
}

resource "random_password" "litellm_salt_key" {
  length  = 48
  special = false
}

resource "vault_kv_secret_v2" "litellm" {
  mount = "secret"
  name  = "litellm"

  data_json = jsonencode({
    master_key    = "sk-${random_password.litellm_master_key.result}"
    salt_key      = "sk-${random_password.litellm_salt_key.result}"
    admin_user_id = one(data.zitadel_human_users.kirill.user_ids)
  })
}

# --- Store all OIDC credentials in OpenBao ---

locals {
  zitadel_apps = {
    argocd            = zitadel_application_oidc.argocd
    grafana           = zitadel_application_oidc.grafana
    velero            = zitadel_application_oidc.velero
    actual_budget     = zitadel_application_oidc.actual_budget
    vaultwarden       = zitadel_application_oidc.vaultwarden
    readur            = zitadel_application_oidc.readur
    phos              = zitadel_application_oidc.phos
    phos_android      = zitadel_application_oidc.phos_android
    # Consumed in-cluster by ESO (k3s-userapps/forgejo/secrets.yaml)
    forgejo = zitadel_application_oidc.forgejo
    harbor            = zitadel_application_oidc.harbor
    # Consumed by ansible (roles/headscale) via `bao kv get secret/zitadel/headscale-credentials`
    headscale = zitadel_application_oidc.headscale
    # Consumed in-cluster by ESO (k3s-userapps/headplane/externalsecret.yaml)
    headplane = zitadel_application_oidc.headplane
    # Consumed in-cluster by ESO (k3s-apps/headlamp/externalsecret.yaml). The
    # client_id is ALSO fed to the kube-apiserver as its oidc-client-id (via
    # HEADLAMP_OIDC_CLIENT_ID exported from flake.nix -> talos/control-plane/50-oidc.yaml.tpl),
    # so `tofu apply` must run before regenerating Talos configs.
    headlamp = zitadel_application_oidc.headlamp
    # Consumed in-cluster by ESO (k3s-apps/ceph-dashboard-sso.yaml)
    ceph_dashboard = zitadel_application_oidc.ceph_dashboard
    # Consumed in-cluster by ESO (k3s-apps/litellm.yaml)
    litellm = zitadel_application_oidc.litellm
  }
}

resource "vault_kv_secret_v2" "zitadel_credentials" {
  for_each = local.zitadel_apps

  mount = "secret"
  name  = "zitadel/${each.key}-credentials"

  data_json = jsonencode({
    client_id     = each.value.client_id
    client_secret = each.value.client_secret
    issuer        = "https://auth.kirillorlov.pro"
    project_id    = zitadel_project.homelab.id

  })
}

