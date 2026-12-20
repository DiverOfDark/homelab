# Summary
This is configuration for my homelab. 
It is a multi-master Kubernetes cluster with high availability.

## Network

Internet comes in over Telekom fibre into the Speedport 7, which only feeds the MikroTik.
The MikroTik routes the LAN, hands out DHCP leases and serves time; Pi-hole runs on it as a container and answers DNS, with the router itself as the second resolver.
The router is configured from `ansible/roles/mikrotik`; its full config export is in `backups/mikrotik.rsc.sops`.

| IP                                | Description                                                                                                                                                                                  |
|-----------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 192.168.2.0/24                    | Transfer network between the Speedport and the MikroTik (double NAT)                                                                                                                         |
| 192.168.2.1                       | Speedport 7 (Telekom FTTH, built-in ONT), upstream of the MikroTik                                                                                                                           |
| 192.168.178.0/23                  | LAN, routed by the MikroTik                                                                                                                                                                  |
| 192.168.178.1                     | MikroTik hAP be³ router (default gateway, WiFi)                                                                                                                                              |
| 192.168.178.2                     | Pi-hole (DNS for the LAN), a container on the MikroTik                                                                                                                                       |
| 192.168.178.3                     | MikroDash (router dashboard), a container on the MikroTik                                                                                                                                    |
| 192.168.178.4                     | Alfheimr (spare, was the Pi-hole host)                                                                                                                                                       |
| 192.168.178.5 - 192.168.178.9     | *Reserved for unknown future usages*                                                                                                                                                         |
| 192.168.178.10 - 192.168.178.19   | Kubernetes nodes. I doubt I’ll ever have more than 10 physical k8s nodes at home                                                                                                             |
| 192.168.178.20                    | Voron 2.4r2 3d-printer                                                                                                                                                                       |
| 192.168.178.21                    | Quasar (workstation), fixed DHCP lease; `quasar.kirillorlov.pro`                                                                                                                             |
| 192.168.178.100 - 192.168.178.254 | DHCP for devices (served by MikroTik). When I tried to count my smart bulbs and other IoT devices which loves to connect to wifi – I could get up to 50. Probably 150 is future-proof enough. |
| 192.168.179.2                     | Virtual IP (talos) for master nodes                                                                                                                                                          |
| 192.168.179.3 - 192.168.179.10    | *Reserved for unknown future usages*                                                                                                                                                         |
| 192.168.179.11 - 192.168.179.255  | Virtual IPs for K8s services (MetalLB, layer 2)                                                                                                                                              |
| 192.168.180.0/24                  | WiFi network without ad blocking (routed to the LAN; DHCP .10-.254 by MikroTik)                                                                                                              |

## Hardware

| Node name    | IP                     | Roles   | Device            | CPU                      | RAM  | Storage                 |
|--------------|------------------------|---------|-------------------|--------------------------|------|-------------------------|
| Alfheimr     | 192.168.178.4          | Spare   | HP T620           | AMD GX-415 4*1.5Ghz core | 16Gb | 8GB SDIO                |
| Asgard       | 192.168.178.11         | Master  | Asrock Z690 RS    | i5 12400 6*4.4Ghz core   | 64GB | 256GB SSD + 1024GB NVME |
| Yggdrasil    | Offsite                | Backups | ThinkCenter M710q | i3 6100T 4*3.2GHz core   | 16GB | 1024GB SSD              |
| Niflheimr    | 192.168.178.12         | Master  | Firebat AM02      | N100 4*3.4Ghz cores      | 16GB | 512GB SSD + 512GB NVME  |
| Jotunheimr   | 192.168.178.13         | Master  | SOYO M2PLUS       | N100 4*3.4Ghz cores      | 16GB | 512GB SSD + 512GB NVME  |
| Muspelheimr  | 192.168.178.14         | Worker  | SOYO M2PLUS       | N100 4*3.4Ghz cores      | 16GB | 512GB SSD + 512GB NVME  |
