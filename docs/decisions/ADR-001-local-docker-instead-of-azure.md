# ADR-001: Build the lab locally in Docker instead of Azure

Status: Accepted · 23 December 2026

## Context

The first design (version 1 of the analysis document) built the lab in Azure, using the Azure for Students offer.

Activating that offer failed. Between 20 and 23 December 2026 I tried:

- Signing up with a personal Microsoft account, verified with my school email: four attempts across Chrome, Chrome incognito and Edge InPrivate all ended in "Unable to complete Azure for Students verification".
- Signing up through the GitHub Student Developer Pack (approved 20 December): Microsoft matched the school email on my GitHub account and redirected to the Windesheim login.
- Opening a support request: the Azure portal needs an existing tenant to create one, which I don't have.

The remaining route, signing up with my school account, would place the subscription inside Windesheim's tenant, where I cannot run attack simulations or control the identity layer.

## Decision

Build the lab as a fictional company network of Linux containers with Docker Compose, on my own PC. No cloud, no Windows, no virtual machines.

## Consequences

- The project costs nothing and needs no accounts or approvals, so it can start now.
- The security loop stays the same: build, attack, detect, harden, prove.
- The tooling changes: Docker Compose instead of Terraform, Wazuh and Suricata instead of Sentinel, Caldera and manual tools instead of Stratus Red Team.
- The project shows less cloud-specific work. If Azure access is solved later, a hybrid extension can send the lab's logs to the cloud.
- Windows and Active Directory attacks are out of scope.
