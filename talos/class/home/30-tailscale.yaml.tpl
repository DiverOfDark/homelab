# Tailnet membership. All four home nodes advertise the same route set
# (consistency by choice):
#  * their OWN LAN IP as /32: midgard (edge) reaches each home node's
#    kubelet/vxlan address directly through that node's own tailscaled,
#    no intermediate hop, no SNAT (traffic terminates on the advertising
#    node). The /32s are more specific than the /23, so node-to-node
#    traffic never detours through another node's subnet route. Home
#    node IPs stay on LAN, so intra-home cluster traffic
#    (Ceph/etcd/pods) never rides WG.
#  * LAN /23 + MetalLB /24 for device access (phones/laptops reach
#    pihole, internal Traefik LB, etc.). Tailscale HA subnet routing is
#    active/passive: one router active at a time, failover on node loss.
#  * the service CIDR so tailnet devices can curl services directly.
# No pod CIDRs (10.244.x/24) here: midgard accepts routes, and with pod CIDRs
# routed over tailscale its WireGuard tried peers' cilium_host IPs (10.244.x.y)
# as direct endpoints, which themselves routed over tailscale: a loop that
# broke the Cilium overlay midgard<->niflheimr (the elected primary) and half
# of midgard's DNS. Pod traffic between nodes goes over Cilium's VXLAN;
# services stay on 10.96.0.0/12.
# TS_AUTHKEY is the first entry of this list, added by the SOPS-encrypted
# all/60-tailscale-authkey.yaml. TS_AUTH_ONCE keeps later boots from
# re-authing with a possibly-expired key. Approve routes in headscale:
# `headscale nodes approve-routes` (or headplane).
# muspelheimr is the canary node for tailscale extension rollouts: upgrade
# it first, verify registration + direct LAN peering, then the others.
apiVersion: v1alpha1
kind: ExtensionServiceConfig
name: tailscale
environment:
  - TS_AUTH_ONCE=true
  - TS_ACCEPT_DNS=false
  - TS_EXTRA_ARGS=--login-server=https://headscale.kirillorlov.pro
  - TS_ROUTES={{ .Node.IP }}/32,192.168.178.0/23,192.168.179.0/24,10.96.0.0/12
