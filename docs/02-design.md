# corp-breach-lab: functional and technical design

Author: Safa Kara · Version 2 · 29 December 2026

## Revision history

| Version | Date | Change |
| --- | --- | --- |
| 1 | 23 Dec 2026 | First version |
| 2 | 29 Dec 2026 | Updated to match what was built in v1: the `viewer` container and its `net-view` bridge ([ADR-003](decisions/ADR-003-viewer-local-browser-access.md)); custom `web.Dockerfile` and `db.Dockerfile`; Suricata as a container sharing the firewall's network with alerts forwarded to Wazuh; Wazuh run from its own pinned compose project and joined to `net-mgmt`. The nginx/ModSecurity proxy, the employee host and Caldera are designed but deferred to v2. The open questions from v1 are now answered. |

## Purpose

This document turns the scope and threat model ([doc 1](01-analysis-scope-threat-model.md)) into a buildable design: what the lab must do, what it is made of, and how the parts connect.

## Functional requirements

| ID | Requirement | Built in v1 |
| --- | --- | --- |
| FR-01 | The whole company starts with `docker compose up -d` and stops with `docker compose down` | Yes |
| FR-02 | The network has four segments: attacker, DMZ, internal, management | Yes |
| FR-03 | All traffic between segments passes through one firewall container | Yes |
| FR-04 | The firewall can switch between a weak baseline rule set and a hardened rule set | Yes |
| FR-05 | The company website (DVWA) is reachable from the attacker segment | Yes (direct; the planned proxy is v2) |
| FR-06 | The website reads its data from a database in the internal segment | Yes |
| FR-07 | An employee host with SSH runs in the internal segment | Deferred to v2 |
| FR-08 | Wazuh collects logs from the web container | Yes (web agent; fw/employee agents are v2) |
| FR-09 | Suricata inspects all traffic that crosses the firewall | Yes |
| FR-10 | Every built scenario has its own detection rule, stored in the repo | Yes (S1–S4, S7) |
| FR-11 | Caldera can run the post-exploitation chain | Deferred to v2 |
| FR-12 | The Wazuh dashboard is reachable from my own PC, and nothing else is | Yes (127.0.0.1 only) |

## Non-functional requirements

| ID | Requirement | Status |
| --- | --- | --- |
| NFR-01 | The running lab uses at most 16 GB of RAM | Holds on 32 GB; formal measurement is future work |
| NFR-02 | No lab container can reach my home network or the internet after the build | Met (macvlan + `internal: true`) |
| NFR-03 | An alert appears in Wazuh after an attack step | Met |
| NFR-04 | The repo holds no real secrets; lab passwords are fake and documented as such | Met (`p@ssw0rd`, `SecretPassword` are fake lab values) |
| NFR-05 | All images are pinned to a version, never `latest` | Met (DVWA by digest, MariaDB 10.11, Suricata 8.0.9, Wazuh 4.14.1) |
| NFR-06 | A full rebuild from nothing takes under 15 minutes | Not formally timed |

## Architecture (as built)

```mermaid
flowchart LR
    subgraph ATT["Attacker 10.10.0.0/24"]
        kali["attacker<br/>10.10.0.10"]
        viewer["viewer (socat)<br/>10.10.0.20"]
    end
    subgraph DMZ["DMZ 10.20.0.0/24"]
        web["web · DVWA<br/>10.20.0.20"]
    end
    subgraph INT["Internal 10.30.0.0/24"]
        db["db · MariaDB<br/>10.30.0.10"]
    end
    subgraph MGT["Management 10.40.0.0/24"]
        wazuh["Wazuh manager/indexer/dashboard<br/>10.40.0.10"]
    end
    fw{{"fw · nftables + Suricata"}}

    kali --- fw
    viewer --- fw
    fw --- web
    fw --- db
    fw --- wazuh
    host["host PC"] -. net-view bridge .- viewer
    host -. loopback .- wazuh
```

Every segment is its own Docker network marked `internal: true` using the **macvlan** driver (see [ADR-002](decisions/ADR-002-macvlan-networks.md)), so Docker gives it no route to the outside world and Docker's own packet filter does not sit between segments. The firewall container is the only container connected to all four networks. Every other container sets its default route to the firewall, so traffic between segments has to pass through it.

## Network plan

| Segment | Docker network | Subnet | Firewall address |
| --- | --- | --- | --- |
| Attacker | `net-attacker` (macvlan) | 10.10.0.0/24 | 10.10.0.254 |
| DMZ | `net-dmz` (macvlan) | 10.20.0.0/24 | 10.20.0.254 |
| Internal | `net-internal` (macvlan) | 10.30.0.0/24 | 10.30.0.254 |
| Management | `net-mgmt` (macvlan) | 10.40.0.0/24 | 10.40.0.254 |
| Viewer ↔ host | `net-view` (bridge) | Docker-assigned | — (host-facing only) |

## Components (as built)

| Container | Image | Segment | Address | Role |
| --- | --- | --- | --- | --- |
| `fw` | custom `fw.Dockerfile`: Debian 13-slim + nftables | all four | .254 | Router + firewall; Suricata shares its network |
| `web` | custom `web.Dockerfile`: DVWA pinned by digest + iproute2 + Wazuh agent | DMZ | 10.20.0.20 | Vulnerable website |
| `db` | custom `db.Dockerfile`: MariaDB 10.11 + iproute2 | Internal | 10.30.0.10 | Fake customer database |
| `attacker` | alpine 3.22 | Attacker | 10.10.0.10 | Manual attacks |
| `viewer` | custom `viewer.Dockerfile`: alpine + socat | Attacker + `net-view` | 10.10.0.20 | Local browser access, loopback-only ([ADR-003](decisions/ADR-003-viewer-local-browser-access.md)) |
| `suricata` | jasonish/suricata 8.0.9 | `network_mode: service:fw` | — | Network IDS on all routed traffic |
| Wazuh manager / indexer / dashboard | wazuh 4.14.1 (own compose project) | Management | 10.40.0.10 | SIEM |

"Custom" images get their own Dockerfile because a container that routes through the firewall needs `iproute2` to set its default route, and the web container also carries the Wazuh agent. Each custom container sets `ip route replace default via <segment>.254` in its entrypoint and is given the `NET_ADMIN` capability.

**Deferred to v2:** the nginx + ModSecurity reverse proxy, the employee SSH host, and the MITRE Caldera server.

## Firewall rules

The lab runs in two states. The baseline is deliberately weak so the attacks can succeed first; the hardened set is what the testrapport proves.

| From | To | Baseline (weak) | Hardened |
| --- | --- | --- | --- |
| Attacker | DMZ | All ports | Web port 80 only |
| Attacker | Internal, management | Blocked | Blocked |
| DMZ | Internal | All ports | `web` → `db` port 3306 only |
| DMZ | Attacker | All ports | Blocked (no egress) |
| DMZ | Management | Wazuh 1514, 1515 | Wazuh 1514, 1515 |
| Internal | DMZ | All ports | Blocked (replies allowed via `ct state`) |

Both rule sets live in the repo as nftables files (`firewall/baseline.nft`, `firewall/hardened.nft`) and are baked into the `fw` image, so a rule change needs `docker compose up -d --build fw`. Switch at runtime with `docker compose exec fw nft -f /etc/firewall/<mode>.nft`. Note: the rule files use `delete table inet lab` to swap cleanly, and avoid `flush ruleset`, which would wipe Docker's own DNS rules inside the container.

## Logging flow

1. The Wazuh agent in `web` sends the Apache access log, process and file-integrity events to the manager on 1514.
2. Suricata on `fw` writes alerts to `eve.json` in a named volume (`suricata-logs`).
3. The Wazuh manager mounts that volume **read-only** and ingests `eve.json` via a `<localfile>` block.
4. The manager applies the default rules plus my own Suricata rules; alerts land in the indexer and show on the dashboard. One attack therefore appears from two sensors — the web agent and Suricata.

## Repo structure

```
corp-breach-lab/
  docker-compose.yml
  images/            fw.Dockerfile, web.Dockerfile, db.Dockerfile, viewer.Dockerfile
  firewall/          baseline.nft, hardened.nft
  detection/suricata/ local.rules (sid 1000001–1000004)
  wazuh/             docker-compose.override.yml, suricata-localfile.xml
  docs/              these documents, decisions, testrapport, evidence
```

## Design trade-offs

| Decision | Why | Cost |
| --- | --- | --- |
| One firewall container as the only route | Realistic segmentation and one place to watch and block | Every container needs `NET_ADMIN` + a route at start |
| macvlan networks | Docker's own filter was dropping cross-segment traffic before `fw` saw it | macvlan can't publish ports to the host → needed the `viewer` |
| `viewer` (socat) for browser access | Browse DVWA without weakening isolation | One extra container, the single host↔lab opening, scoped to loopback |
| Suricata sharing the firewall's network | Sees every routed packet at the chokepoint | Recreating `fw` means recreating `suricata` too |
| Wazuh agent inside the web image | FIM and process monitoring must run on the host they watch | Custom web image instead of the plain DVWA image |
| DVWA **Impossible** for the S2 fix | Prepared statements are the correct SQLi fix; no extra container | The planned WAF proxy moves to v2 |

## Open questions (now answered)

- Does Suricata see traffic on all firewall interfaces inside WSL2? **Yes** — sharing `fw`'s network with `--af-packet` on `eth0`/`eth1` catches the attacks; each alert appears once per interface it crosses.
- Can containers set their default route without extra privileges? **No** — `NET_ADMIN` is required, and is granted per container.
- How to set `vm.max_map_count=262144` in WSL2? Run `wsl -d docker-desktop sysctl -w vm.max_map_count=262144` each session before starting Wazuh (it resets on Docker restart).
- Which DVWA image? The project's own `ghcr.io/digininja/dvwa` image, pinned by digest.
- Which Wazuh version? **4.14.1**, single-node, pinned.
