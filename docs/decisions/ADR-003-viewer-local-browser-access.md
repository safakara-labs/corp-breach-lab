# ADR-003: a socat viewer for local browser access

Status: accepted · 29 December 2026

## Problem

I need to open the DVWA website in my own browser on the host, to attack it by hand and to take screenshots. But every lab segment is a `macvlan` network with `internal: true` ([ADR-002](ADR-002-macvlan-networks.md)), and those networks **cannot publish a port to the host** — that was the known downside of choosing macvlan. So `127.0.0.1:8080 -> web:80` is not available directly, and I don't want to weaken the isolation that the whole lab depends on just to get a browser in.

## Decision

Add a small `viewer` container that acts as a receptionist: the browser talks to it, and it fetches the page from the website through the firewall, exactly like any other visitor in the attacker segment.

- It runs `alpine` + `socat` and relays `127.0.0.1:8080` on the host to `10.20.0.20:80` (the web server).
- It sits in **two** networks: the attacker segment (`net-attacker`, `10.10.0.20`) and a normal bridge network (`net-view`) that is the only network allowed to reach the host.
- It publishes **`127.0.0.1:8080:8080`** only, so the vulnerable site is reachable from my PC and from nowhere else on my LAN.
- It sets `net.ipv4.ip_forward=0` and adds a single route (`10.20.0.0/24 via 10.10.0.254`), so it can only reach the web server, and only through the firewall. It does not become a second router around the guard.

## Why this is safe

The viewer is a visitor, not a hole in the wall. Its traffic to the website still crosses the firewall `fw`, so the same rules apply to it as to the attacker. The isolation test still holds: no lab container can reach the internet or my home network, and the bridge `net-view` carries nothing but the local relay, bound to loopback.

## Downside

One extra container lives in the attacker segment, and it is the single point where host-to-lab traffic is deliberately allowed. It is scoped as tightly as I could make it: loopback-only publish, one upstream route, no IP forwarding.

## Evidence

- `step12` — the attacker reaches the DVWA login page through the firewall.
- `step13` — DVWA open in my browser at `localhost:8080`, showing it is talking to the real database at `10.30.0.10:3306`.
