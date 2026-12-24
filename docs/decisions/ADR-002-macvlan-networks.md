\# ADR-002: macvlan networks instead of Docker's default bridge



Status: accepted · 24 December 2026



\## Problem

All traffic between segments must pass through my firewall container. With internal bridge networks, the attacker could reach the firewall, but nothing got through it to the website.



\## Likely cause

Docker adds its own firewall rules to internal bridge networks. `bridge-nf-call-iptables` is `1` on my machine, so those rules also inspect traffic inside a segment. They most likely drop packets meant for another segment before my firewall receives them.



\## Decision

Every segment uses the `macvlan` driver with `internal: true`.



\## Proof

\- The route from attacker to website shows 10.10.0.254 (firewall) as the first hop.

\- With the firewall stopped, the website is unreachable.

\- The attacker still cannot reach the internet.



\## Downside

Ports on these networks can't be published to my PC, so the Wazuh dashboard will need a separate network.

