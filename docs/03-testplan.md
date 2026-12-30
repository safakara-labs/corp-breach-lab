# corp-breach-lab: testplan

Author: Safa Kara · Version 2 · 29 December 2026

## Revision history

| Version | Date | Change |
| --- | --- | --- |
| 1 | 23 Dec 2026 | First version |
| 2 | 29 Dec 2026 | T-04 updated: the `viewer` also publishes `127.0.0.1:8080` ([ADR-003](decisions/ADR-003-viewer-local-browser-access.md)). Marked S1–S4 and S7 as the v1 scope that was built and run; S5, S6, S8–S10 deferred to v2. Results live in [04-testrapport.md](04-testrapport.md). |

## Purpose

This testplan defines how I prove that the lab works: first that it is built and isolated correctly, then that every attack is detected and, where planned, blocked. The results go into the testrapport ([doc 4](04-testrapport.md)).

Scenarios S1–S10 come from the threat model in [doc 1](01-analysis-scope-threat-model.md). Components, addresses and firewall modes come from the [design](02-design.md).

**v1 scope:** S1, S2, S3, S4 and S7 are built and run. S5, S6, S8–S10 are designed but deferred to v2.

## Test order

1. **Infrastructure tests (T-01 to T-07).** They must all pass before any attack runs, because an attack test on a leaky lab proves nothing and could reach my home network.
2. **Attack tests in baseline mode.** Each attack should succeed and be detected.
3. **Attack tests in hardened mode.** Each preventable attack should now fail, and the attempt should still be detected.

## Infrastructure tests

| ID | What is tested | How | Pass when |
| --- | --- | --- | --- |
| T-01 | No container can reach the internet | From a container: try to reach a public IP | Every attempt fails |
| T-02 | No container can reach my home network | The segments are `internal: true` macvlan networks with no gateway off them | No route off the lab networks exists |
| T-03 | Traffic between segments passes the firewall | From `attacker` and `web`: trace the route to a host in another segment; stop `fw` and retry | First hop is the firewall (.254); with `fw` stopped, cross-segment traffic fails |
| T-04 | Only the intended ports are reachable from my PC | From Windows: scan `127.0.0.1` and my LAN address for lab ports | Only `127.0.0.1:443` (Wazuh dashboard) and `127.0.0.1:8080` (the DVWA viewer) answer; nothing on the LAN |
| T-05 | Wazuh receives logs from the agent(s) | Wazuh dashboard: agent list | `web` shows as active |
| T-06 | Memory budget holds | `docker stats` with the full lab running | Total stays within budget |
| T-07 | Rebuild from nothing works | `docker compose down`, then `docker compose up -d --build`, timed | Lab is up and T-01 to T-05 pass |

T-01 to T-03 are the core isolation checks and run again after every change.

**Note on T-04:** the lab adds a `viewer` so I can open DVWA in my own browser without breaking isolation. It publishes `127.0.0.1:8080` → `web:80` and is bound to loopback only, so the vulnerable site is reachable from my PC and from nowhere else. T-04 therefore now expects **two** loopback ports to answer (443 and 8080), not one.

## Attack tests

The baseline column is what should happen before hardening; the hardened column is after. Detection is expected in both modes.

| ID | v1 | Attacker action | Expected alert | Baseline result | Hardened result |
| --- | --- | --- | --- | --- | --- |
| S1 | ✓ | Port scan of the DMZ from `attacker` | Suricata scan alert (`sid:1000003`) | Only port 80 visible | Only port 80; other probes silently dropped (scan slows) |
| S2 | ✓ | SQL injection on the DVWA SQL Injection page | Suricata (`sid:1000002`) + Wazuh (`31103`) | Password table returned | DVWA **Impossible** → blocked/empty (prepared statements) |
| S3 | ✓ | Command injection on the ping page → reverse shell to `attacker` | Suricata outbound DMZ→attacker (`sid:1000004`) | Shell on `web` | Egress dropped — shell can't connect (`exit=124`) |
| S4 | ✓ | Scan the internal segment from `web` | Suricata internal scan alert (`sid:1000003`) | All internal ports visible | Only `db` port 3306 reachable |
| S7 | ✓ | Dump the DB and send it to `attacker` | Egress to attacker subnet (`sid:1000004`); volume rule is future work | Data arrives at `attacker` | Exfil dropped — 0 bytes (`exit=124`) |
| S5 | v2 | SSH password brute force against `employee` | Wazuh failed-login rules | — | — |
| S6 | v2 | Search config files for passwords | Wazuh FIM | — | — |
| S8 | v2 | Add an SSH key and cron job | Wazuh FIM | — | — |
| S9 | v2 | Stop the Wazuh agent | Wazuh "agent disconnected" | — | — |
| S10 | v2 | Abuse a mounted Docker socket | Wazuh Docker event alert | — | — |

**S2 hardening note:** the original plan proposed an nginx + ModSecurity reverse proxy. That proxy was not built in v1. Instead S2 is fixed at the application layer using DVWA's **Impossible** level (prepared statements), which is the correct fix for SQL injection and keeps the firewall unchanged. The WAF proxy moves to v2.

## Evidence per test

Every result in the testrapport needs:

- The attacker's command output (saved as text or screenshot)
- A screenshot of the alert, with timestamp and rule ID visible
- For hardened runs: proof the attack failed (empty result, dropped connection, `exit=124`)

Evidence is stored in `docs/evidence/`.

## Exit criteria

Testing (v1) is complete when:

- T-01 to T-05 pass (T-06/T-07 noted as partial in the testrapport)
- S1–S4 and S7 pass in baseline mode (attack succeeds and is detected)
- S1–S4 and S7 pass in hardened mode (attack fails or is neutralised, and is still detected)
- Every result has its evidence in `docs/evidence/`
