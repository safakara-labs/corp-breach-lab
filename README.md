# corp-breach-lab

A small fictional company network, built as code, attacked, detected and hardened — all on one PC, for €0, with evidence for every claim.

This project proves one full security loop: **build → attack → detect → harden → prove it fails on rerun.** Every segment of the network runs as a Docker container. One command builds the company; one command tears it down. A custom firewall is the only route between segments, so network monitoring has a single place to watch and a single place to block.

> This is a portfolio project and a deliberately vulnerable lab. The passwords in it are fake, every container is cut off from the internet and from any real network, and nothing here should be exposed to a real network.

**How I used AI:** I used AI as a guide while building this lab and to help write the documentation. I built the lab, ran every attack and took the screenshots myself.

---

## The breach in one picture

An outside attacker starts with no credentials and can reach only the company website. From there they work inward — break the web app, land a shell, pivot to the internal database, and steal the customer records — while two independent sensors watch every step. Then the firewall is switched from a weak **baseline** rule set to a strict **hardened** one, and the same attacks are run again to show what segmentation and egress control stop.

```mermaid
flowchart LR
    subgraph ATT["Attacker segment · 10.10.0.0/24"]
        kali["attacker<br/>10.10.0.10"]
        viewer["viewer / socat<br/>10.10.0.20"]
    end
    subgraph DMZ["DMZ · 10.20.0.0/24"]
        web["web · DVWA<br/>10.20.0.20"]
    end
    subgraph INT["Internal · 10.30.0.0/24"]
        db["db · MariaDB<br/>10.30.0.10"]
    end
    subgraph MGT["Management · 10.40.0.0/24"]
        wazuh["Wazuh manager<br/>10.40.0.10"]
    end

    fw{{"fw · nftables + Suricata<br/>.254 in every segment"}}

    kali --- fw
    viewer --- fw
    fw --- web
    fw --- db
    fw --- wazuh
    host["your PC<br/>127.0.0.1:8080 → DVWA<br/>127.0.0.1:443 → Wazuh"] -. bridge .- viewer
    host -. bridge .- wazuh
```

Every segment is a Docker network marked `internal: true` using the **macvlan** driver, so Docker gives it no route to the outside world and Docker's own packet filtering doesn't sit between segments. The `fw` container is the only container connected to all four networks, and every other container sets its default route to `fw`. That makes the firewall a true chokepoint: stop it, and the segments can't talk at all (proven in evidence `step6a`/`step6b`).

---

## What's inside

| Container | Image | Segment | Role |
| --- | --- | --- | --- |
| `fw` | custom: Debian + nftables + Suricata | all four (.254) | Router, firewall, network IDS |
| `web` | custom: DVWA (pinned by digest) + iproute2 + Wazuh agent | DMZ `10.20.0.20` | Vulnerable company website |
| `db` | custom: MariaDB 10.11 + iproute2 | Internal `10.30.0.10` | Fake customer database |
| `attacker` | alpine 3.22 | Attacker `10.10.0.10` | The outside attacker |
| `viewer` | custom: alpine + socat | Attacker `10.10.0.20` + bridge | Lets me browse DVWA from my PC without breaking isolation ([ADR-003](docs/decisions/ADR-003-viewer-local-browser-access.md)) |
| `suricata` | jasonish/suricata 8.0.9 | shares `fw`'s network | Watches all routed traffic |
| Wazuh (manager, indexer, dashboard) | wazuh 4.14.1 | Management `10.40.0.10` | SIEM — host and network detection |

Wazuh runs from its own compose project (the official single-node setup, version-pinned) and attaches to the lab's management network. See [Running the lab](#running-the-lab) for the start order and why it matters.

### The two firewall modes

The whole project turns on one idea: run the **same attack** under two guards and show the difference.

- **`baseline.nft`** — deliberately weak. Segments can talk to each other broadly, so the attacks succeed. This is the "before".
- **`hardened.nft`** — default-deny (`policy drop`). Only the exact flows the company needs are allowed:
  - attacker → web, port 80 only
  - web → db, port 3306 only
  - web → Wazuh, ports 1514/1515 only
  - everything else, including any outbound connection from the DMZ to the attacker, is dropped.

Switch at runtime with `docker compose exec fw nft -f /etc/firewall/<mode>.nft`. Both rule sets are baked into the `fw` image, so editing a `.nft` file means rebuilding (`docker compose up -d --build fw`).

---

## Results: attack → detect → harden

Five attack scenarios were run end to end, each in both firewall modes. Every row has a screenshot in [`docs/evidence/`](docs/evidence/).

| # | Technique (ATT&CK) | Attack (baseline) | Detected by | Hardened result | Evidence |
| --- | --- | --- | --- | --- | --- |
| **S1** | Network Service Discovery (T1046) | Port-scan the DMZ from the attacker | Suricata `sid:1000003` port-scan rule | Only port 80 is reachable in either mode; hardened **silently drops** the other knocks (scan crawls, no RST) instead of refusing them | `step21`, `step22` |
| **S2** | Exploit Public-Facing Application (T1190) | `1' UNION SELECT user,password FROM users -- -` dumps the whole password table | Suricata `sid:1000002` **and** Wazuh built-in rule `31103` | DVWA set to **Impossible** (prepared statements) returns nothing — an **application** fix, firewall unchanged | `step23`, `step24` |
| **S3** | Unix Shell (T1059.004) | Command injection on the ping page → reverse shell to the attacker (`www-data` on `10.20.0.20`) | Suricata `sid:1000004`: any DMZ → attacker-subnet connection | Hardened firewall drops the egress — the shell can't phone home (`exit=124`, timed out) | `step25`–`step32` |
| **S4** | Network Service Discovery (T1046) | From the web foothold, scan the internal net and find the DB on 3306 | Suricata `sid:1000003` on web → db traffic | Only port 3306 reachable; port 22 goes from "closed but reachable" to **filtered/dropped** | `step33`–`step35` |
| **S7** | Exfiltration Over Alternative Protocol (T1048) | Plant a PHP dumper on `web`, read `dvwa.users` over 3306, pipe it out to the attacker on 4444 | Egress to the attacker subnet trips `sid:1000004` (same egress control as S3) | Hardened firewall drops the exfil — **0 bytes** reach the attacker (`exit=124`) | `step36`–`step38` |

**The headline finding:** the `users` table stores unsalted MD5 hashes, so `admin` and `smithy` have the *identical* hash (`5f4dcc3b…` = "password"), and `gordonb`'s hash cracks to `abc123` with a single `md5sum` guess. Knowing only a leaked hash was enough to log in as `smithy`. The fix is a slow, salted hash (bcrypt or Argon2). This ties directly to S2 and S7.

### What "detection" and "hardening" each mean here

- **Detection fires in both modes.** A blocked attempt is still an attempt worth an alarm. In hardened mode the attack is stopped *and* still shows up in Wazuh.
- **Two independent sensors.** Wazuh reads the web server's own logs (host-based); Suricata reads the raw network traffic at the firewall. `step20` shows the same SQL-injection attack caught by both at once — Wazuh rule `31103` from `web`, plus Suricata alerts forwarded through the manager.
- **Hardening is layered.** S2 is fixed in the application (prepared statements). S1, S3, S4 and S7 are contained by the firewall (least-privilege segmentation and egress control). Neither alone would stop the whole chain.

---

## Running the lab

**Requirements:** Docker Desktop (tested on 4.51 / Engine 28.5.2) on Windows 11 with WSL2, ~16 GB RAM free.

### 1. The management memory setting (Wazuh's indexer needs it)

```powershell
wsl -d docker-desktop sysctl -w vm.max_map_count=262144
```

This resets every time Docker restarts, so run it each session before starting Wazuh.

### 2. Start the lab first, then Wazuh

Order matters: the lab compose project creates the `net-mgmt` network that Wazuh's manager attaches to.

```powershell
cd C:\Users\safak\projects\corp-breach-lab
docker compose up -d --build

cd C:\Users\safak\projects\wazuh-docker\single-node
docker compose up -d
```

The Wazuh stack is the official single-node project (`github.com/wazuh/wazuh-docker`, tag `v4.14.1`), with two local additions kept in this repo under [`wazuh/`](wazuh/):

- `docker-compose.override.yml` — gives the manager an address in `net-mgmt` (`10.40.0.10`), adds a tiny `mgmt-route` sidecar so replies go back through the firewall, and mounts Suricata's log volume read-only.
- `suricata-localfile.xml` — the `<localfile>` block to append to `config/wazuh_cluster/wazuh_manager.conf` so the manager ingests Suricata's `eve.json`.

All Wazuh ports are bound to `127.0.0.1` only. The dashboard is at **https://localhost** (self-signed cert; `admin` / `SecretPassword`).

### 3. Browse the vulnerable site safely

The macvlan/`internal` segments can't publish ports to the host, so the `viewer` container relays the site through the firewall to **http://localhost:8080** — see [ADR-003](docs/decisions/ADR-003-viewer-local-browser-access.md). On first run, open DVWA, click **Create / Reset Database**, log in `admin` / `password`, and set **DVWA Security** to **Low**.

### 4. Shut down (keep your data)

```powershell
docker compose stop
```

Use `stop`, not `down`: the database has no persistent volume yet, so `docker compose down` would wipe the DVWA data and you'd need to reset the database again.

---

## Repository layout

```
corp-breach-lab/
  docker-compose.yml          the whole company
  images/                     Dockerfiles: fw, web, db, viewer
  firewall/                   baseline.nft and hardened.nft
  detection/suricata/         local.rules — my four Suricata rules
  wazuh/                      the override + localfile needed to reproduce the SIEM wiring
  docs/
    01-analysis-scope-threat-model.md
    02-design.md
    03-testplan.md
    04-testrapport.md         results of every run, with evidence
    decisions/                ADR-001 (local Docker), ADR-002 (macvlan), ADR-003 (viewer)
    evidence/                 the screenshots referenced above
```

## My own detection rules

Stored as code in `detection/suricata/local.rules`:

| sid | Catches |
| --- | --- |
| 1000001 | ICMP ping (a test rule) |
| 1000002 | `union … select` in an HTTP URI (SQL injection) |
| 1000003 | A SYN flood across many ports from one source (port scan) |
| 1000004 | Any connection from the DMZ (`10.20.0.0/24`) to the attacker subnet (`10.10.0.0/24`) — a reverse shell or exfil |

Rule `1000004` encodes a simple, strong assumption: a web server *receives* connections, it should never *dial out* to the client network. That one idea catches both the S3 reverse shell and the S7 exfiltration.

---

## What this lab does **not** do (yet)

To ship something small and complete, v1 covers five attacks (S1–S4, S7) on a four-container company. Deliberately out of scope for now, planned as v2:

- Scenarios S5, S6, S8–S10 (SSH brute force, credentials in files, persistence, disabling the agent, container escape)
- A separate employee host, and the planned nginx + ModSecurity reverse proxy (S2 is currently fixed in the app instead)
- MITRE Caldera for automating the post-exploitation chain
- GitHub Actions CI (hadolint, Trivy, gitleaks) and a persistent DB volume

These are designed in [`docs/`](docs/) but not built. They are future work, not features of this release.

---

## Key decisions

- [ADR-001](docs/decisions/ADR-001-local-docker-instead-of-azure.md) — local Docker instead of Azure
- [ADR-002](docs/decisions/ADR-002-macvlan-networks.md) — macvlan networks instead of Docker's default bridge
- [ADR-003](docs/decisions/ADR-003-viewer-local-browser-access.md) — a socat viewer for local browser access without breaking isolation
