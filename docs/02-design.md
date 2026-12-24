# corp-breach-lab: functional and technical design

Author: Safa Kara · Version 1 · 23 December 2026

## Revision history

| Version | Date | Change |
| --- | --- | --- |
| 1 | 23 Dec 2026 | First version |

## Purpose

This document turns the scope and threat model ([doc 1](01-analysis-scope-threat-model.md)) into a buildable design: what the lab must do, what it is made of, and how the parts connect.

## Functional requirements

What the lab must be able to do. Each requirement traces back to a success criterion (SC) in doc 1.

| ID | Requirement | Traces to |
| --- | --- | --- |
| FR-01 | The whole company starts with `docker compose up -d` and stops with `docker compose down` | SC 1 |
| FR-02 | The network has four segments: attacker, DMZ, internal, management | Doc 1 assets |
| FR-03 | All traffic between segments passes through one firewall container | SC 2 |
| FR-04 | The firewall can switch between a weak baseline rule set and a hardened rule set | SC 5 |
| FR-05 | The company website (DVWA) is reachable from the attacker segment through the reverse proxy | S1–S3 |
| FR-06 | The website reads its data from a database in the internal segment | S2, S7 |
| FR-07 | An employee host with SSH runs in the internal segment | S5, S6, S8 |
| FR-08 | Wazuh collects logs from every target container and from the firewall | SC 4 |
| FR-09 | Suricata inspects all traffic that crosses the firewall | S1–S4, S7 |
| FR-10 | Every scenario S1–S10 has its own detection rule, stored in the repo | SC 4 |
| FR-11 | Caldera can run S4–S9 as one automated chain | Doc 1 threat model |
| FR-12 | The Wazuh dashboard is reachable from my own PC, and nothing else is | Doc 1 risks |

## Non-functional requirements

| ID | Requirement |
| --- | --- |
| NFR-01 | The running lab uses at most 16 GB of RAM |
| NFR-02 | No lab container can reach my home network or the internet after the build |
| NFR-03 | An alert appears in Wazuh within 5 minutes of each attack step |
| NFR-04 | The repo holds no real secrets; lab passwords are fake and documented as such |
| NFR-05 | All images are pinned to a version, never `latest` |
| NFR-06 | A full rebuild from nothing takes under 15 minutes on my PC |

## Architecture

```mermaid
flowchart LR
    subgraph ATT["Attacker segment 10.10.0.0/24"]
        kali["attacker (Kali tools)"]
        caldera["Caldera server"]
    end
    subgraph DMZ["DMZ 10.20.0.0/24"]
        proxy["reverse proxy\nnginx + ModSecurity"]
        web["company website\nDVWA"]
    end
    subgraph INT["Internal 10.30.0.0/24"]
        db["database\nMariaDB"]
        emp["employee host\nSSH"]
    end
    subgraph MGT["Management 10.40.0.0/24"]
        wazuh["Wazuh\nmanager, indexer, dashboard"]
    end
    fw{{"firewall\nnftables + Suricata"}}

    kali --- fw
    caldera --- fw
    fw --- proxy
    proxy --- web
    fw --- db
    fw --- emp
    fw --- wazuh
```

Every segment is its own Docker network marked `internal: true`, so Docker gives it no route to the outside world. The firewall container is the only container connected to all four networks. Every other container sets its default route to the firewall, so traffic between segments has to pass through it.

## Network plan

| Segment | Docker network | Subnet | Firewall address |
| --- | --- | --- | --- |
| Attacker ("internet") | `net-attacker` | 10.10.0.0/24 | 10.10.0.254 |
| DMZ | `net-dmz` | 10.20.0.0/24 | 10.20.0.254 |
| Internal | `net-internal` | 10.30.0.0/24 | 10.30.0.254 |
| Management | `net-mgmt` | 10.40.0.0/24 | 10.40.0.254 |

## Components

| Container | Image (pinned in phase 2) | Segment | Address | Listens on | Role |
| --- | --- | --- | --- | --- | --- |
| `fw` | Custom: Debian + nftables + Suricata + Wazuh agent | All four | .254 | — | Router, firewall, network IDS |
| `proxy` | Custom: nginx + ModSecurity with OWASP CRS | DMZ | 10.20.0.10 | 80 | Front door of the website |
| `web` | Custom: DVWA + Wazuh agent | DMZ | 10.20.0.20 | 80 (proxy only) | Vulnerable company website |
| `db` | MariaDB | Internal | 10.30.0.10 | 3306 | Fake customer data |
| `employee` | Custom: Debian + OpenSSH + Wazuh agent | Internal | 10.30.0.20 | 22 | Employee machine |
| `wazuh-manager` | Wazuh official | Management | 10.40.0.10 | 1514, 1515 | Receives and analyses logs |
| `wazuh-indexer` | Wazuh official | Management | 10.40.0.11 | 9200 (internal only) | Stores alerts |
| `wazuh-dashboard` | Wazuh official | Management | 10.40.0.12 | 443, published on 127.0.0.1 only | Where I see the alerts |
| `attacker` | Kali rolling + nmap, sqlmap, hydra | Attacker | 10.10.0.10 | — | Manual attacks |
| `caldera` | MITRE Caldera | Attacker | 10.10.0.20 | 8888 (attacker segment only) | Automated attack chain |

"Custom" images get their own Dockerfile in the repo, because the Wazuh agent has to run inside the containers it watches.

## Firewall rules

The lab runs in two states. The baseline is deliberately weak so the attacks can succeed first; the hardened set is what the testrapport proves.

| From | To | Baseline (weak) | Hardened |
| --- | --- | --- | --- |
| Attacker | DMZ | All ports | Proxy port 80 only |
| Attacker | Internal, management | Blocked | Blocked |
| DMZ | Internal | All ports | `web` to `db` port 3306 only |
| DMZ, internal | Attacker | All ports | Blocked (no egress) |
| Internal | DMZ | All ports | Blocked |
| All targets | Management | Wazuh ports 1514, 1515 | Wazuh ports 1514, 1515 |
| Management | Anything | Blocked | Blocked |

Both rule sets live in the repo as nftables files. Switching between them is one script: `fw-mode baseline` or `fw-mode hardened`.

## Logging flow

1. Wazuh agents in `fw`, `web` and `employee` send host logs, process events and file integrity changes to `wazuh-manager` on port 1514.
2. Suricata on `fw` writes its alerts to `eve.json`; the agent on `fw` forwards them.
3. nftables logs every dropped packet; the agent on `fw` forwards those too.
4. `wazuh-manager` applies the default rules plus my own rules from `detection/rules/`.
5. Alerts land in `wazuh-indexer` and show up on the dashboard.

## Repo structure

```
corp-breach-lab/
  docker-compose.yml
  images/            Dockerfiles for fw, proxy, web, employee
  firewall/          nftables rule sets: baseline and hardened
  detection/rules/   my Wazuh and Suricata rules, one per scenario
  attacks/           scripts and Caldera profiles per scenario
  tests/             isolation and routing tests
  docs/              these documents, decisions and the testrapport
  .github/workflows/ CI checks
```

## CI checks

GitHub Actions runs on every push, all with free tools:

| Check | Tool | Fails the build when |
| --- | --- | --- |
| Compose file is valid | `docker compose config` | The file has errors |
| Dockerfiles follow best practice | hadolint | A Dockerfile has a serious finding |
| Images have no critical known vulnerabilities | Trivy | A custom image has a critical CVE with a fix available |
| No secrets committed | gitleaks | Something looks like a real credential |

DVWA is vulnerable on purpose, so Trivy findings in the `web` image are logged but don't fail the build.

## Design trade-offs

| Decision | Why | Cost |
| --- | --- | --- |
| One firewall container as the only route | Realistic segmentation and one place to watch traffic | Every container needs a route set at start, which needs the `NET_ADMIN` capability |
| Wazuh agents inside the containers | File integrity and process monitoring need to run on the host they watch | Custom images instead of plain official ones |
| Wazuh single-node setup | Fits the memory budget | No high availability, which is out of scope anyway |
| DVWA instead of OWASP Juice Shop | Its SQL injection and command injection match S2 and S3 directly | Older PHP app; fine for a lab |

## Open questions

- [ ] Does Suricata see traffic on all four firewall interfaces inside Docker Desktop's WSL2 network? To prove with a prototype in phase 2.
- [ ] Can the containers set their default route to the firewall without extra privileges, or is `NET_ADMIN` unavoidable?
- [ ] Wazuh needs `vm.max_map_count=262144`. How to set it persistently in Docker Desktop's WSL2 VM?
- [ ] Which DVWA image is maintained: the project's own image, or a build from its repo?
- [ ] Which Wazuh version to pin?
