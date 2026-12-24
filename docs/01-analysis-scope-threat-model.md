# corp-breach-lab: analysis, scope and threat model

Author: Safa Kara · Version 2 · 23 December 2026

## Revision history

| Version | Date | Change |
| --- | --- | --- |
| 1 | 20 Dec 2026 | First version, built around Azure (Terraform, Sentinel, Stratus Red Team) |
| 2 | 23 Dec 2026 | Rewritten for a local Docker lab. Azure access could not be activated, see [ADR-001](decisions/ADR-001-local-docker-instead-of-azure.md). Project renamed from `azure-purple-lab` to `corp-breach-lab` |

## Purpose

This lab proves one full security loop on a fictional company network: build it as code, attack it, detect every attack, then harden it so the attacks fail on a rerun.

It is a portfolio project. It should show practical security engineering (infrastructure as code, network segmentation, detection engineering and hardening) with evidence for every claim, not screenshots of a tool being installed.

The whole company runs as Docker containers on my own PC. One command builds it, one command tears it down.

## Scope

The lab covers one small, company-style network of Linux containers, split into segments, on my own machine.

**In scope**

- Building the company network with Docker Compose: segments, services and a firewall between them
- Scanning the lab's code and images for insecure configuration in GitHub Actions
- Collecting host and network logs in Wazuh, with Suricata as the network IDS
- Writing my own detection rules, stored and deployed as code
- Simulating attacks from a separate attacker segment, manually and automated with MITRE Caldera
- Hardening with firewall rules, segmentation and container settings, then re-running each attack
- Documenting every attack, alert and fix with evidence

**Out of scope**

- Windows, Active Directory and virtual machines
- Cloud platforms (Azure, AWS) for now; a hybrid extension can follow later
- Any network or system I don't own, including my home network and Windesheim's
- Phishing, malware development and attacks on real people
- High availability and production-grade scale

## Constraints

The project runs entirely on hardware and software I already have.

| Constraint | Limit |
| --- | --- |
| Money out of pocket | €0 |
| Hardware | Existing desktop (Ryzen 7 5800X, 32 GB RAM, Windows 11); no new devices |
| Platform | Docker inside WSL2 |
| Memory budget | The full lab uses at most 16 GB of RAM while running, capped in `.wslconfig` |
| Network isolation | No lab container can reach my home network or the internet, except to download images during the build |
| Accounts | No cloud accounts or sign-ups needed |

## Assets

The lab mimics a small company with a public website, internal systems and a security team.

| Segment | Asset | Role | Why an attacker wants it |
| --- | --- | --- | --- |
| DMZ | Reverse proxy (nginx) | Public entry point | First thing an attacker can reach |
| DMZ | Vulnerable web app | The company website | Entry point through web vulnerabilities |
| Internal | Database | Fake customer data | Data theft |
| Internal | Employee host (SSH) | Stands in for an employee machine | Foothold and lateral movement |
| Internal | Config files with credentials | Service passwords | Credentials for the next step |
| Management | Wazuh (manager, indexer, dashboard) | SIEM and host detection | Attackers try to blind it |
| Management | Suricata | Network IDS on the firewall | Attackers try to stay under its radar |
| Border | Firewall container (nftables) | Only route between segments | Bypassing it means no segmentation |
| Attacker | Attacker container + Caldera server | The outside attacker | Not an asset; the threat |
| Repo | GitHub repo + Actions | Holds and checks all lab code | A leaked secret or bad change breaks the lab |

All traffic between segments must pass through the firewall container. That single chokepoint is where Suricata watches and where the blocking rules live.

## Threat model

The lab follows one realistic attack chain: an outside attacker breaks into the website, moves into the internal network, steals data and tries to stay hidden.

**Attacker assumptions**

- The attacker starts in the attacker segment with no credentials and no knowledge of the network.
- They can reach only what the firewall exposes to the outside: the website.
- Each step builds on the one before, so the scenarios run in order.

**Attack scenarios**

Each scenario maps to a [MITRE ATT&CK](https://attack.mitre.org) technique. The last column is the planned hardening; the testplan confirms or rejects it.

| ID | Technique (ATT&CK) | What the attacker does | Main detection | Planned hardening |
| --- | --- | --- | --- | --- |
| S1 | Network Service Discovery (T1046) | Port-scans the DMZ from outside | Suricata scan alert | Firewall exposes only ports 80/443 |
| S2 | Exploit Public-Facing Application (T1190) | SQL injection on the website | Suricata + web server logs | WAF (ModSecurity with OWASP CRS) on the reverse proxy |
| S3 | Unix Shell (T1059.004) | Command injection, then a reverse shell | Wazuh process monitoring + Suricata outbound alert | Egress rule: the DMZ cannot open outbound connections |
| S4 | Network Service Discovery (T1046) | Scans the internal segment from the DMZ | Suricata + firewall drop logs | Segmentation: DMZ reaches only the database port |
| S5 | Password Guessing (T1110.001) | Brute-forces SSH on the employee host | Wazuh sshd rules | Key-only SSH + Wazuh active response blocks the source |
| S6 | Credentials In Files (T1552.001) | Reads passwords from config files | Wazuh file integrity monitoring | Secrets moved to Docker secrets with strict permissions |
| S7 | Exfiltration Over Alternative Protocol (T1048) | Dumps the database and sends it out | Suricata large-transfer alert | Egress filtering on all internal segments |
| S8 | SSH Authorized Keys (T1098.004) and Cron (T1053.003) | Adds a backdoor key and a cron job | Wazuh FIM on `authorized_keys` and crontabs | Read-only container filesystems where possible |
| S9 | Disable or Modify Tools (T1562.001) | Stops the Wazuh agent to go blind | Wazuh "agent disconnected" alert | Logs shipped off the host immediately; agent restart policy |
| S10 | Escape to Host (T1611) | Abuses a mounted Docker socket on a misconfigured container | Wazuh Docker event monitoring | No socket mounts, no privileged containers, dropped capabilities |

Caldera automates the post-exploitation steps (S4–S9) as one repeatable chain. S10 runs last because it targets the host itself.

## Success criteria

The project is done when every scenario has evidence for detection and, where possible, prevention.

1. The full company builds from nothing with one command, with no manual clicking.
2. A test proves that all traffic between segments passes through the firewall.
3. A test proves that no lab container can reach my home network.
4. Every scenario S1–S10 triggers its own alert in Wazuh within 5 minutes.
5. After hardening, every scenario marked as preventable fails on rerun.
6. GitHub Actions lints the Compose and Dockerfiles, scans the images and blocks committed secrets.
7. The running lab stays within the 16 GB memory budget.
8. A stranger can follow the README and rebuild the lab.

## Risks and mitigations

The biggest risks are attack traffic escaping the lab and the container escape scenario damaging my own system.

| Risk | Mitigation |
| --- | --- |
| Scans or exploits reach my home network | Internal-only Docker networks; isolation test (criterion 3) passes before the first attack |
| The vulnerable website becomes reachable from my LAN | Never publish DMZ ports on 0.0.0.0; dashboard ports bind to 127.0.0.1 only |
| S10 damages the Docker host or WSL | Run S10 last, against one deliberately misconfigured container; back up the WSL distro first |
| Windows Defender flags attack tools | Keep all attack tools inside WSL containers; Defender stays on |
| Wazuh and the lab use too much RAM | Memory cap in `.wslconfig`; per-container limits in Compose |
| Routing all traffic through a firewall container is hard in Docker | Prototype the segment routing first in phase 2, before adding services |
| Scope creep | Fixed list of 10 scenarios; new ideas go to a "later" list |

## Phases and deliverables

The work runs in five phases, and each one ends with something publishable.

1. **Design.** This document, the functional and technical design, and the testplan.
2. **Build.** Compose file with all segments, the firewall container and the services; isolation tests; CI checks. Deliverable: the company builds and tears down with one command.
3. **Detect.** Wazuh and Suricata running, one rule per scenario, stored as code. Deliverable: the rule set.
4. **Attack and harden.** Run S1–S10, record the alerts, apply the hardening, rerun. Deliverable: the testrapport with evidence.
5. **Write-up.** README, architecture diagram, decision notes and lessons learned.

## Open questions

- [x] Docker Desktop, or Docker Engine directly inside WSL2? Decided: Docker Desktop (already installed)
- [x] Which vulnerable web app: DVWA or OWASP Juice Shop? Decided: DVWA (matches S2 and S3)
- [ ] Can Suricata on the firewall container see all segment traffic in WSL2's network setup?
- [ ] Which Wazuh version to pin?
- [ ] Public repo from day one, or private until phase 4?

## Tools referenced

- [MITRE ATT&CK](https://attack.mitre.org)
- [MITRE Caldera](https://caldera.mitre.org)
- [Wazuh](https://wazuh.com)
- [Suricata](https://suricata.io)
- [DVWA](https://github.com/digininja/DVWA)
- [OWASP Juice Shop](https://owasp.org/www-project-juice-shop/)
