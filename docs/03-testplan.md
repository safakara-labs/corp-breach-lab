# corp-breach-lab: testplan

Author: Safa Kara · Version 1 · 23 December 2026

## Revision history

| Version | Date | Change |
| --- | --- | --- |
| 1 | 23 Dec 2026 | First version |

## Purpose

This testplan defines how I prove that the lab works: first that it is built and isolated correctly, then that every attack is detected and, where planned, blocked. The results go into the testrapport.

Scenarios S1–S10 come from the threat model in [doc 1](01-analysis-scope-threat-model.md). Components, addresses and firewall modes come from the [design](02-design.md).

## Test order

1. **Infrastructure tests (T-01 to T-07).** They must all pass before any attack runs, because an attack test on a leaky lab proves nothing and could reach my home network.
2. **Attack tests in baseline mode.** Each attack should succeed and be detected.
3. **Attack tests in hardened mode.** Each preventable attack should now fail, and the attempt should still be detected.

## Infrastructure tests

| ID | What is tested | How | Pass when |
| --- | --- | --- | --- |
| T-01 | No container can reach the internet | From every container: try to reach a public IP and a public domain | Every attempt fails |
| T-02 | No container can reach my home network | From every container: try to reach my router's address and my PC's LAN address | Every attempt fails |
| T-03 | Traffic between segments passes the firewall | From `attacker`, `web` and `employee`: trace the route to a host in another segment | The first hop is the firewall (.254) every time |
| T-04 | Only the dashboard is reachable from my PC | From Windows: scan 127.0.0.1 and my LAN address for lab ports | Only port 443 on 127.0.0.1 answers |
| T-05 | Wazuh receives logs from all agents | Wazuh dashboard: agent list | `fw`, `web` and `employee` show as active |
| T-06 | Memory budget holds | `docker stats` with the full lab running for 10 minutes | Total stays under 16 GB |
| T-07 | Rebuild from nothing works | `docker compose down -v`, then `docker compose up -d`, timed | Lab is up and T-01 to T-05 pass within 15 minutes |

T-01 to T-03 become scripts in `tests/`, so they can run again after every change.

## Attack tests

The baseline column is what should happen before hardening. The hardened column is what should happen after. Detection is expected in both modes: a blocked attempt is still an attempt worth an alert.

| ID | Precondition | Attacker action | Expected alert | Baseline result | Hardened result |
| --- | --- | --- | --- | --- | --- |
| S1 | Lab up, T-01 to T-07 passed | Port scan of the DMZ from `attacker` | Suricata scan alert | All DMZ ports visible | Only port 80 visible |
| S2 | S1 done | SQL injection on the DVWA login and search pages | Suricata SQLi alert + web log alert | Database records returned | Request blocked by ModSecurity (HTTP 403) |
| S3 | S2 done | Command injection on the DVWA ping page, then a reverse shell to `attacker` | Wazuh: unexpected shell process on `web`; Suricata: outbound connection | Shell on `web` | Command runs, but the outbound shell connection is dropped |
| S4 | Shell on `web` | Scan of the internal segment from `web` | Suricata internal scan alert + firewall drops | All internal hosts and ports visible | Only `db` port 3306 reachable |
| S5 | Shell on `web` (baseline) | SSH password brute force against `employee` | Wazuh multiple failed SSH logins | Password found, login works | Password logins refused; attacker source blocked by active response |
| S6 | Access to `web` or `employee` | Search config files for passwords | Wazuh FIM: sensitive file read | Database password found in a config file | No credentials in readable files |
| S7 | Database password known | Dump the customer table and send it to `attacker` | Suricata large outbound transfer alert | Data arrives at `attacker` | Transfer dropped (no egress) |
| S8 | Shell on `employee` | Add an SSH key to `authorized_keys` and a cron job | Wazuh FIM: `authorized_keys` and crontab changed | Backdoor works after reconnect | Write fails on read-only filesystem |
| S9 | Shell with root on a target | Stop the Wazuh agent | Wazuh "agent disconnected" alert | Agent stops, alert fires | Agent stops, alert fires, restart policy brings it back |
| S10 | Backup of WSL taken; one container deliberately given the Docker socket | Use the socket to start a privileged container that mounts the host | Wazuh Docker event alert: privileged container started | Host filesystem readable | No socket mounted, so the escape path doesn't exist |

S9 has no prevention goal in doc 1: an attacker with root can always stop a process. The test proves that it never goes unnoticed.

## Test procedure

For every attack test run:

1. Reset: `docker compose down -v`, then `docker compose up -d`, then run T-01 to T-03.
2. Set the firewall mode: `fw-mode baseline` or `fw-mode hardened`.
3. Write down the start time.
4. Run the attack and save the attacker's terminal output.
5. Within 5 minutes, find the alert on the Wazuh dashboard and note its rule ID and timestamp.
6. Save the evidence (below) and fill in the result in the testrapport.

## Evidence per test

Every result in the testrapport needs:

- The attacker's command output, saved as text
- A screenshot of the Wazuh alert, with its timestamp and rule ID visible
- Time to alert: alert timestamp minus start time
- For hardened runs: proof that the attack failed (error output, 403 response, dropped connection)

Evidence is stored in `docs/evidence/<test ID>/<mode>/`.

## Pass criteria

| Test type | Passes when |
| --- | --- |
| Infrastructure | The check in the table above is met |
| Attack, baseline | The attack succeeds and the expected alert appears within 5 minutes |
| Attack, hardened (S1–S8, S10) | The attack fails and the attempt still raises an alert within 5 minutes |
| Attack, hardened (S9) | The alert appears within 5 minutes |

A failed test is not hidden. It goes into the testrapport with the cause and the fix, and the test runs again.

## Testrapport template

The testrapport (doc 4) uses this table for every run:

| Test ID | Date | Mode | Attack succeeded? | Alert raised? | Time to alert | Rule ID | Evidence | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| S1 | | baseline | | | | | | |

## Exit criteria

Testing is complete when:

- T-01 to T-07 all pass
- S1–S10 pass in baseline mode
- S1–S10 pass in hardened mode
- Every result has its evidence in `docs/evidence/`
