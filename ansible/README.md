# Ansible — bifrost, tailnet members & the MikroTik router

Manages the non-Kubernetes machines: **bifrost** (Hetzner VM running headscale,
the tailnet coordination server) and **yggdrasil** (offsite backup mini-PC).
Servers are provisioned by `terraform/hetzner.tf`; ansible does OS config only.

## Running

From the nix dev shell (needs `bao` for the OIDC secret fetch):

```sh
task ansible:plan          # dry run (--check --diff), like tofu plan
task ansible:deploy        # full playbook (fetches OIDC creds from OpenBao itself)
task ansible:upgrade       # full apt upgrade + autoremove (manual reboot may be needed)
task ansible:ping          # connectivity check
task ansible:preauth-key   # mint a headscale preauth key on bifrost
task ansible:mikrotik-plan # dry run of the router config
task ansible:mikrotik      # apply the router config, refresh backups/mikrotik.rsc.sops
```

Or manually:

```sh
cd ansible
export HEADSCALE_OIDC_CLIENT_ID=$(bao kv get -field=client_id secret/zitadel/headscale-credentials)
export HEADSCALE_OIDC_CLIENT_SECRET=$(bao kv get -field=client_secret secret/zitadel/headscale-credentials)
ansible-playbook playbooks/site.yaml
```

bifrost is addressed as `headscale.kirillorlov.pro` (resolves to its pinned
hcloud primary IP; fall back to `tofu output bifrost_ipv4` if DNS is broken).
SSH runs on port **22320** (set by cloud-init before first boot; must match
`local.bifrost_ssh_port` in terraform).

## Tailnet preauth key (one-time setup)

All infrastructure joins with a single long-lived reusable preauth key stored
in OpenBao — ansible (Taskfile) and manual joins read it from there. Create it
once (after the first `deploy` has created the `infra` user):

```sh
bao kv put secret/headscale authkey=$(ssh -p 22320 root@headscale.kirillorlov.pro \
  'headscale preauthkeys create --reusable --expiration 87600h \
     --user $(headscale users list --name infra -o json-line | grep -o "\"id\":[0-9]*" | cut -d: -f2)')
```

The same value goes into `talos/talenv.sops.yaml` as `TAILSCALE_AUTHKEY` for
the Talos nodes. Rotation: mint a new key, `bao kv put` it, update
talenv.sops.yaml — already-registered nodes are unaffected (the key is only
used at first registration).

## Headscale day-2 commands (on bifrost)

```sh
headscale nodes list
headscale nodes approve-routes --identifier <id> --routes <routes>   # approve advertised subnet routes (never pod CIDRs 10.244.x — see TS_ROUTES in talos/talconfig.yaml)
```

Humans log in via Zitadel OIDC (no preauth keys); infrastructure registers
under the `infra` user (created by the playbook).

## Runbook: joining yggdrasil to the tailnet (one-time, manual)

yggdrasil is a mini-PC at a friend's home behind their Fritz!Box. Until it's on
the tailnet, ansible cannot reach it — the only path is the existing Cloudflare
WARP / cloudflared SSH. Bootstrap it by hand:

1. Grab the shared preauth key: `bao kv get -field=authkey secret/headscale`

2. SSH to yggdrasil over the current WARP path and run:

   ```sh
   curl -fsSL https://tailscale.com/install.sh | sh
   tailscale up --login-server=https://headscale.kirillorlov.pro --authkey=<key-from-step-1>
   tailscale status   # confirm it registered
   ```

3. Back here: add yggdrasil to `inventory/hosts.yaml` under `tailnet_members`
   with `ansible_host: yggdrasil.ts.kirillorlov.pro` (MagicDNS — your
   workstation is a tailnet member), then run the playbook — from now on it's
   managed over the tailnet.

4. In-cluster backup consumers (velero, CNPG, harbor) get repointed to
   `yggdrasil.ts.kirillorlov.pro` in Phase 3 — cloudflared on yggdrasil stays
   up until Phase 7.

## Freya (KubeVirt VM running hermes-agent)

`freya` is a Debian KubeVirt VM (`k3s-userapps/kubevirt-vms/freya-*.yaml`)
running hermes-agent, for Kirill's wife. (A first VM of this kind, `claw` /
hermes, was retired in December 2026.) Two things about it are deliberate:

- its root DataVolume is **RWX + Block**, and the VM sets
  `evictionStrategy: LiveMigrate`, so it live-migrates instead of being shut
  down when a node drains. This has to be set at creation: accessModes are
  immutable once the PVC is bound.
- no cluster-admin ServiceAccount disk — the agent has no access to the
  cluster.

Endpoints: `freya-api` LoadBalancer on `192.168.179.22`
(:22 → guest :22320, :8642 API, :9119 WebUI), Ingresses `freya.kirillorlov.pro`
(API) and `freya-ui.kirillorlov.pro` (dashboard).

Bootstrap tailscale (one-time):

1. Get preauth key: `bao kv get -field=authkey secret/headscale`

2. `ssh diverofdark@192.168.179.22` from the LAN — works from first boot with
   the cloud-init key. (cloud-init sets no password, so `virtctl console` is a
   dead end; keep sshd on :22 so the Service's :22 -> :22 hop never breaks.)

3. Inside the VM:
   ```sh
   curl -fsSL https://tailscale.com/install.sh | sh
   tailscale up --login-server=https://headscale.kirillorlov.pro --authkey=<key>
   tailscale status
   ```

4. Install hermes-agent in `~/.hermes` (app-managed) — do
   this *before* the playbook: the `hermes` role edits `~/.hermes/.env` and
   fails if it doesn't exist yet. Give freya its **own** Telegram bot token /
   API key: Telegram allows one reader per bot token.

5. `ansible-playbook playbooks/site.yaml --limit freya` — base hardening +
   tailscale + the `hermes` role (caddy, `hermes-dashboard` user unit), which
   runs on the `hermes_vms` group.

Check migratability once it is running:

```sh
kubectl get vmi freya -n kubevirt-vms -o jsonpath='{.status.conditions}' | jq
# LiveMigratable must be True; then:
virtctl migrate freya -n kubevirt-vms
```

## quasar-runner (GitHub Actions runner VM on the workstation)

`quasar-runner` is a Debian VM in the workstation's libvirt (16 vCPUs, 20 GiB, a
150 GiB thin disk) that runs appbahn-dev's CI jobs next to the cluster's runners
(`k3s-userapps/github-runner/scale-sets.yaml`). It is not a cluster node: while
the workstation is off, the cluster and its upgrades do not notice.

- **Same label.** The runner is registered with the label `appbahn-dev`, the
  scale set's name. GitHub gives a queued job to whichever runner is free, so
  the workflows name nothing new, and jobs wait for the cluster's runners while
  the VM is off.
- **One job per start.** `github-runner.service` runs
  `/usr/local/sbin/github-runner-job`: a privileged dind container and the
  runner container next to it, as in a pod of the `dind-sidecar` profile, with
  `/dev/kvm`. The runner ends after its job (`run.sh --once`), the script
  removes the containers and volumes, and systemd starts the next one.
- **The Nix store stays.** The volume `gha-nix` keeps `/nix/store` and its
  database between jobs, so a job downloads only what the one before did not
  have: the binary cache is reached over the tailnet at 35 to 50 MB/s, and a
  check job's store is 28 GiB. Above 70 GiB the volume is removed whole.
  `docker volume rm gha-nix` between jobs is always safe.
- **Cluster services.** The jobs name the binary cache and the object store by
  their `*.svc.cluster.local` names. The VM accepts the tailnet's routes
  (`--accept-routes`), which carry the service network, and docker gives the
  jobs' containers the cluster's CoreDNS as resolver.
- **Secrets.** `/etc/github-runner/env` holds what the runner pods get from the
  Secrets `attic-ci` and `ci-reports`; `task ansible:deploy` reads them from the
  cluster. `/etc/github-runner/registration` holds the runner's own
  credentials. A job can read both, as it can in a runner pod.

Create it (once, on the workstation), then configure it:

```sh
ansible/roles/github_runner/create-vm.sh
task ansible:deploy -- --limit quasar-runner
```

Day 2, on the workstation:

```sh
virsh -c qemu:///system shutdown quasar-runner   # free its CPU and memory; ends a running job
ssh -p 22320 diverofdark@192.168.122.10 sudo touch /etc/github-runner/paused   # no new jobs; the running one ends by itself (rm to resume)
virsh -c qemu:///system start quasar-runner
ssh -p 22320 diverofdark@192.168.122.10 journalctl -fu github-runner
```

The VM starts with the workstation (`virsh autostart`). GitHub removes a runner
that was offline for 14 days: delete the files in
`/etc/github-runner/registration` and run the playbook again, which registers
it anew.

## MikroTik (hAP be³, the LAN router at 192.168.178.1)

`playbooks/mikrotik.yaml` + `roles/mikrotik` configure the router through its
API (api-ssl, port 8729); no ansible code runs on the router. The role owns:

- IP services: telnet, ftp, plain api and the bandwidth-test server off; ssh,
  www, winbox and api-ssl answer the LAN only.
- DNS: the router forwards to Pi-hole and ignores the Speedport's resolvers. A
  netwatch probe picks the resolvers on every run: Pi-hole while it answers,
  public ones while it does not.
- DHCP for the LAN: pool, options, fixed leases. Clients get Pi-hole and the
  router as resolvers and the router as time server. Lease host names become
  `<name>.lan` on the router only.
- The second WiFi network's wired side: its bridge, subnet (192.168.180.0/24)
  and DHCP server. See "The WiFi network without ad blocking".
- Pi-hole itself, as a container with its own LAN address (192.168.178.2):
  image, settings, volumes. See below.
- MikroDash, a dashboard for the router, as a second container
  (192.168.178.3). See below.
- The read-only groups for the status page widget and for MikroDash.
- The backup: every run stores `/export show-sensitive`, encrypted with sops,
  in `backups/mikrotik.rsc.sops` (rewritten only when the config changed).

Everything else (WiFi, firewall, addresses) is still the router's own config
and is covered by the export only.

### Pi-hole on the router

- **Settings** are environment variables in `roles/mikrotik/defaults/main.yaml`
  and show as read-only in the web UI. Changing one restarts the container
  (about 15 s without the primary resolver; clients fall back to the router).
- **Local DNS records** are written by external-dns through the API, as before.
- **Storage**: everything is on the microSD card in the router's USB port
  (`usb1/pihole`): the image, `/etc/pihole` (settings file, gravity), the
  query database and the logs. Query history survives a reboot and is kept
  for 91 days.
- **Without the card** Pi-hole does not start. The router's netwatch probe
  then moves DNS to public resolvers: the internet keeps working, without ad
  blocking and without internal names. Pi-hole retries every 10 s and comes
  back by itself once the card is there (tested by unmounting the card).
  Nothing is written to the router's flash meanwhile. That is why the image
  is on the card too: with the image on flash and only the data on the card,
  Pi-hole keeps running without the card and writes its database and logs to
  folders the router creates on its flash.
- **Not in the repo**: adlists, allow/deny domains, groups and clients. They
  live in `usb1/pihole/etc` on the card and are lost with it; export them
  with Pi-hole's Teleporter (Settings, Teleporter) after changing them.
- **Upgrades**: Renovate bumps `mikrotik_pihole_version`; merging that changes
  nothing until `task ansible:mikrotik` runs. The role then stops the
  container, the router pulls the new image, and the role starts it again and
  waits for its health check.
- **Running the role while Pi-hole is down**: the Taskfile reads passwords from
  OpenBao by name, and that name only resolves to the LAN through Pi-hole. The
  router therefore carries its own record for `openbao.kirillorlov.pro`; if
  even that fails, add `192.168.179.12 openbao.kirillorlov.pro` to
  `/etc/hosts` for the run.
- Tailnet devices use Pi-hole through its LAN address and the subnet routes
  (`inventory/group_vars/headscale.yaml`); the container has no tailnet
  address.

### The WiFi network without ad blocking

A second WiFi name, `<main name>-Unfiltered`, with the same passphrase. A
device joins it when it must see ads (games that reward watching them) and
gets no blocking there; nothing is set per device.

- **How**: the network has its own bridge and subnet, 192.168.180.0/24. Pi-hole
  has that subnet as a client in its group `AD`, which has no blocklist. The
  devices get Pi-hole and 1.1.1.1 as resolvers, never the router: Pi-hole
  only knows a client that asks it directly, and a query forwarded by the
  router looks like the router's own and is blocked like everyone else's.
- **It is a family network, not a guest network**: it reaches the LAN and the
  cluster, and mDNS (printing, casting) is repeated between the two networks.
  The router's management services do not answer it.
- **Not in the repo**, two pieces made by hand:
  1. The WiFi network on the router, like the main one (WiFi is covered by
     the export only):
     `/interface wifi network add comment="unfiltered: no ad blocking" ssid=<name> labels=2ghz,5ghz,6ghz mlo=no mode=ap security.authentication-types=wpa2-psk,wpa3-psk security.passphrase=<passphrase> security.ft=no datapath.bridge=bridge-unfiltered`
  2. In Pi-hole's web UI (Groups, Clients): client `192.168.180.0/24` in group
     `AD`. Without it the network is filtered like the main one. A restored
     Pi-hole starts without groups, so this has to be redone then.

### MikroDash on the router

[MikroDash](https://github.com/SecOps-7/MikroDash) is a live web dashboard for
the router: http://192.168.178.3/ (LAN only, plain HTTP).

- **Storage**: the image and its `/data` (accounts, the router connection,
  history) are on a microSD card in the router's USB port (`usb1`), not on the
  512 MB flash. The flash has no room to unpack an image next to Pi-hole's,
  and the history database is written constantly. Without the card the
  container does not start.
- **The card** holds both containers and was formatted once by hand. The
  command asks for confirmation, which only works in an interactive terminal
  on the router: `/disk format usb1 file-system=ext4 label=containers`. The
  role only makes sure it is not shared over SMB/DLNA, which is this model's
  default for any new disk.
- **Router access**: MikroDash logs in to the API as `mikrodash`, a user whose
  group allows `read,test,api` only. It cannot change the router; its pages
  that would are refused by RouterOS.
- **Set up in its web UI, not here**: the first administrator account (the
  first-run page asks for a setup code, which is in the router's log:
  `/log print where message~"Setup code"`) and the router connection: host
  `192.168.178.1`, port `8729`, TLS on, "Allow self-signed certificate", user
  `mikrodash`, password `mikrodash_password` from `secret/mikrotik`.
- **Upgrades**: Renovate bumps `mikrotik_mikrodash_version`; it takes effect
  when `task ansible:mikrotik` runs. The role removes the container and pulls
  the new image (about two minutes without the dashboard); `/data` stays.

Secrets are in OpenBao at `secret/mikrotik`: `ansible_password`,
`hugin_password`, `mikrodash_password` and `lease_macs` (JSON, lease name ->
MAC address; MACs stay out of this public repo). Pi-hole's web/API password is
`secret/pihole`.

### One-time bootstrap (already done; needed again after a reset)

As `admin` on the router. Passwords come from `secret/mikrotik`.

```
/user group add name=hugin policy=read,api,rest-api
/user group add name=mikrodash policy=read,test,api
/user add name=ansible group=full address=192.168.178.0/23 password=<ansible_password>
/user add name=hugin group=hugin address=192.168.178.0/23 password=<hugin_password>
/user add name=mikrodash group=mikrodash address=192.168.178.3 password=<mikrodash_password>
/user ssh-keys add user=ansible key="<your ssh public key>"
/certificate add name=homelab-ca common-name="hAP homelab CA" key-size=prime256v1 days-valid=3650 key-usage=key-cert-sign,crl-sign
/certificate sign homelab-ca
/certificate add name=router common-name=192.168.178.1 subject-alt-name=IP:192.168.178.1,DNS:router.lan key-size=prime256v1 days-valid=3650 key-usage=digital-signature,key-encipherment,tls-server
/certificate sign router ca=homelab-ca
/ip service set api-ssl certificate=router disabled=no
/certificate export-certificate homelab-ca file-name=homelab-ca
```

Then copy the CA into the repo, because ansible verifies the router against it:

```sh
scp ansible@192.168.178.1:homelab-ca.crt ansible/roles/mikrotik/files/router-ca.crt
```

The SSH key is only used for the export (`/export` has no API equivalent).

### Restoring the router

Not rehearsed on the real device; the steps follow from what an export
contains.

1. Decrypt the export:
   `sops decrypt --input-type json --output-type binary backups/mikrotik.rsc.sops > mikrotik.rsc`
2. Delete what an import cannot satisfy on an empty router, or it stops there:
   `certificate=router` on the `/ip service` line and the `/user ssh-keys`
   section. Users, their passwords and certificates are never part of an
   export.
3. Upload `mikrotik.rsc` (WinBox or WebFig, Files) and run
   `/system reset-configuration no-defaults=yes skip-backup=yes run-after-reset=mikrotik.rsc`.
   A new device answers on 192.168.88.1 with the login printed on its label.
4. Repeat the bootstrap above, commit the new `router-ca.crt`, then
   `task ansible:mikrotik`. That also recreates the Pi-hole container (the
   card has to be in the router and formatted, see MikroDash below); until
   it is up nothing answers on 192.168.178.2, so give the machine you run it
   from another resolver and the `/etc/hosts` line for OpenBao.
5. Pi-hole starts with the default adlist. external-dns restores the local
   DNS records on its next sync. Add the group and client for the unfiltered
   WiFi network again (see above).

On a different model the interface names differ; then start from the default
configuration instead, set the LAN address and WiFi by hand (both are in the
export), bootstrap, and let the role do the rest.
