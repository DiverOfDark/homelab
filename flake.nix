{
  description = "Homelab development environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # Bumped independently of `nixpkgs` so talosctl/topf can track the
    # cluster's Talos version without dragging opentofu & co. along.
    nixpkgs-talos.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    peelbox = {
      url = "github:DiverOfDark/peelbox";
      flake = false;
    };
  };

  outputs = { self, nixpkgs, nixpkgs-talos, flake-utils, peelbox }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = import nixpkgs { inherit system; config.allowUnfree = true; };
        talosPkgs = import nixpkgs-talos { inherit system; };
        peelboxPkg = pkgs.rustPlatform.buildRustPackage {
          pname = "peelbox";
          version = "0.4.0";
          src = peelbox;
          cargoLock.lockFile = "${peelbox}/Cargo.lock";
          nativeBuildInputs = [ pkgs.pkg-config pkgs.protobuf ];
          buildInputs = [ pkgs.openssl pkgs.oniguruma ];
          OPENSSL_NO_VENDOR = 1;
          RUSTONIG_SYSTEM_LIBONIG = 1;
          doCheck = false;
        };
      in {
        packages.peelbox = peelboxPkg;
        packages.packer = pkgs.packer;

        devShells.default = pkgs.mkShell {
          name = "homelab";
          packages = [
            # Infrastructure as Code
            pkgs.opentofu
            pkgs.packer

            # Kubernetes
            pkgs.kubectl
            pkgs.kubectx
            pkgs.kubernetes-helm
            talosPkgs.talosctl
            talosPkgs.topf
            pkgs.argocd
            pkgs.k9s
            pkgs.krew
            pkgs.kubescape

            # Networking & service mesh
            pkgs.cilium-cli
            pkgs.hubble

            # Secrets & certs
            pkgs.sops
            pkgs.age
            pkgs.ssh-to-age
            pkgs.openbao
            pkgs.cmctl

            # Backup
            pkgs.velero

            # Cloud providers
            pkgs.hcloud

            # Config management (bifrost/yggdrasil VMs). ansible-core lives in
            # a python env together with mitogen so the mitogen_linear
            # strategy plugin (ansible/ansible.cfg) can import it — a separate
            # pkgs.ansible would not see mitogen's libs. Playbooks use only
            # ansible.builtin modules; the one exception is the mikrotik role,
            # which needs community.routeros (taken from the `ansible` bundle)
            # and its RouterOS API client, librouteros.
            (pkgs.python3.withPackages (ps: with ps; [ ansible-core ansible mitogen librouteros ]))

            # Container tooling
            peelboxPkg

            # Task runner
            pkgs.go-task

            # Renovate triage agent (.github/renovate-agent/agent.py); it also uses
            # kubectl and python3 from above
            pkgs.gh
            pkgs.claude-code

            # Utilities
            pkgs.jq
            pkgs.yq
            pkgs.dos2unix
            pkgs.pre-commit
          ];
          shellHook = ''
            # Talos: configs generated and applied by TOPF (talos/topf.yaml);
            # `task talos:talosconfig` writes this file.
            export TALOSCONFIG=$PWD/talos/talosconfig

            # OpenTofu — state is now stored as tfstate.sops (SOPS + age) committed in the repo.
            # The same age key used for Talos (secret/talos/config) is reused.
            export BAO_ADDR=https://openbao.kirillorlov.pro
            export TF_VAR_openbao_token=`bao kv get -field=token secret/openbao/terraform`

            # Hetzner Cloud — hcloud CLI + packer work out of the box
            # (empty until secret/hcloud is seeded; silenced so shell entry stays clean)
            export HCLOUD_TOKEN=`bao kv get -field=token secret/hcloud 2>/dev/null || true`
            # Mitogen strategy plugin for ansible (see ansible/ansible.cfg):
            # the plugin dir lives in the nix store, so resolve it at shell
            # entry. If this export is empty, ansible fails with "unknown
            # strategy mitogen_linear" — fallback: ANSIBLE_STRATEGY=linear.
            export ANSIBLE_STRATEGY_PLUGINS=$(python3 -c 'import ansible_mitogen.plugins.strategy as s, os; print(os.path.dirname(s.__file__))' 2>/dev/null || true)

            # SSH pubkey for hcloud_ssh_key.admin — a tofu variable rather than a
            # vault data source so the deprecated data.vault_kv_secret_v2 isn't
            # needed (the value is public anyway; only the token stays ephemeral)
            export TF_VAR_admin_ssh_public_key=`bao kv get -field=ssh_public_key secret/hcloud 2>/dev/null || true`

            # Secrets consumed by regular (state-persisted) tofu resource
            # attributes can't use ephemeral vault reads — export them as
            # TF_VARs instead, retiring the deprecated data.vault_kv_secret_v2
            # sources. Missing secrets resolve to empty (plan/apply will then
            # prompt or fail loudly on the specific variable).
            tfvar() { bao kv get -field="$2" "secret/$1" 2>/dev/null || true; }
            export TF_VAR_cloudflare_api_token=$(tfvar cloudflare api_token)
            export TF_VAR_google_oauth_client_id=$(tfvar google/oauth client_id)
            export TF_VAR_google_oauth_client_secret=$(tfvar google/oauth client_secret)
            export TF_VAR_mailgun_user=$(tfvar mailgun user)
            export TF_VAR_mailgun_password=$(tfvar mailgun password)
            export TF_VAR_twilio_sid=$(tfvar twilio sid)
            export TF_VAR_twilio_token=$(tfvar twilio token)
            export TF_VAR_twilio_sender_number=$(tfvar twilio sender_number)
            export TF_VAR_dockerhub_username=$(tfvar dockerhub username)
            export TF_VAR_dockerhub_pat=$(tfvar dockerhub pat)
            export TF_VAR_github_pat=$(tfvar github pat)
            export TF_VAR_quay_username=$(tfvar quay username)
            export TF_VAR_quay_token=$(tfvar quay token)

            # kube-apiserver OIDC (Zitadel) trusts tokens minted for the Headlamp
            # OIDC client, so its client_id is the apiserver's oidc-client-id.
            # talos/control-plane/50-oidc.yaml.tpl reads HEADLAMP_OIDC_CLIENT_ID
            # from the environment when TOPF renders the control plane configs.
            # Written to OpenBao by
            # terraform/zitadel.tf (`tofu apply`), which needs a healthy cluster
            # and therefore runs AFTER `task talos:apply` in the CI pipeline — so
            # on the very first rollout the secret doesn't exist yet. Fall back to
            # a non-empty placeholder in that window: an empty oidc-client-id with
            # oidc-issuer-url set makes the API server refuse to start, whereas a
            # bogus-but-non-empty audience just leaves OIDC inert (real tokens
            # rejected, PKI/ServiceAccount auth unaffected) until the next apply
            # picks up the real value.
            export HEADLAMP_OIDC_CLIENT_ID=$(tfvar zitadel/headlamp-credentials client_id)
            export HEADLAMP_OIDC_CLIENT_ID=''${HEADLAMP_OIDC_CLIENT_ID:-headlamp-oidc-pending}

            # Fetch the age key used for all SOPS (Talos configs + terraform/tfstate.sops).
            # Safe for local dev (falls back to empty if bao not logged in).
            export SOPS_AGE_KEY=$(bao kv get -field=age_key secret/talos/config 2>/dev/null || true)

            # ArgoCD
            export ARGOCD_SERVER=argo.kirillorlov.pro

            # Krew / virtctl
            export KREW_ROOT="''${KREW_ROOT:-$HOME/.krew}"
            export PATH="''${KREW_ROOT}/bin:$PATH"
            if ! kubectl krew list 2>/dev/null | grep -q virt; then
              kubectl krew install virt
            fi
            alias virtctl="kubectl virt"

            # Aliases
            alias k=kubectl
            alias t=tofu
            alias ta=talosctl

            # Shell completions
            source <(kubectl completion bash)
            source <(talosctl completion bash)
            source <(hcloud completion bash)

            echo ""
            echo "Homelab dev shell ready."
            echo "  IaC:        tofu, packer, topf"
            echo "  Kubernetes: kubectl, kubectx, helm, talosctl, argocd, k9s, kubescape"
            echo "  Network:    cilium, hubble"
            echo "  Secrets:    sops, age, bao, cmctl"
            echo "  Backup:     velero"
            echo "  Cloud:      hcloud, ansible"
            echo "  Container:  peelbox"
            echo "  Task:       go-task"
            echo "  Agent:      claude, gh"
            echo "  Utils:      yq, dos2unix, pre-commit"
            echo ""
          '';
        };
      }
    );
}
