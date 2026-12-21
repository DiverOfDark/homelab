# LiteLLM (k3s-apps/litellm.yaml): one key per app, so that usage is recorded
# per app and a key can be limited or revoked on its own. The gateway itself,
# its Zitadel sign-in and its master key are in zitadel.tf.
#
# Like the Zitadel, OpenBao and Harbor providers, this one talks to a service
# in the cluster: while LiteLLM is down, `tofu plan` fails.

provider "litellm" {
  api_base = "https://litellm.kirillorlov.pro"
  api_key  = "sk-${random_password.litellm_master_key.result}"
}

locals {
  # App name -> the models its key may call, by the names in the model_list
  # of k3s-apps/litellm.yaml. The app name is the key's alias in LiteLLM's UI
  # and metrics, and the OpenBao path below.
  litellm_app_keys = {
    trackhound      = ["cheapest-openai"]
    crier           = ["cheapest-openai"]
    hugin           = ["cheapest-openai"]
    voice-assistant = ["cheapest-openai", "voice-openai"]
    # Not apps in the cluster: Claude Code and Codex on a PC, each on its
    # own subscription. Read the key with
    # `bao kv get -field=key secret/litellm/<name>-key`.
    claude-code = ["anthropic/*"]
    codex       = ["gpt-*", "codex-*"]
    # The Renovate triage agents: Claude Code in CI, on the subscription token
    # from the CLAUDE_CODE_OAUTH_TOKEN secret. The key reaches their job pods
    # as LITELLM_KEY (k3s-userapps/github-runner/renovate-agent.yaml).
    renovate-agent = ["anthropic/*"]
  }

  # Keys whose requests and responses LiteLLM must not keep (it keeps them for
  # every other key: store_prompts_in_spend_logs in k3s-apps/litellm.yaml).
  # These are used by a person at a PC, so their prompts carry whatever that
  # person had open. Tokens, model and timing are still recorded.
  litellm_keys_without_stored_prompts = ["claude-code", "codex"]
}

# The key value is made here and not by LiteLLM, so that it survives a loss
# of LiteLLM's database: the next apply recreates the same key and no app
# needs a new Secret.
resource "random_password" "litellm_app_key" {
  for_each = local.litellm_app_keys

  length  = 48
  special = false
}

resource "litellm_key" "app" {
  for_each = local.litellm_app_keys

  key_alias = each.key
  key       = "sk-${random_password.litellm_app_key[each.key].result}"
  models    = each.value

  metadata = contains(local.litellm_keys_without_stored_prompts, each.key) ? {
    store_prompts_in_spend_logs = "false"
  } : null
}

# Consumed in-cluster by ESO, in each app's own ExternalSecret.
resource "vault_kv_secret_v2" "litellm_app_key" {
  for_each = local.litellm_app_keys

  mount = "secret"
  name  = "litellm/${each.key}-key"

  # Not litellm_key's own `key` attribute: it is write-only, so it is never in
  # state and reads back as null.
  data_json = jsonencode({
    key = "sk-${random_password.litellm_app_key[each.key].result}"
  })

  # No point handing out a key LiteLLM does not know yet.
  depends_on = [litellm_key.app]
}
