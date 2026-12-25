FROM ghcr.io/digininja/dvwa:latest@sha256:563ed76f172b2199824bf02a091c22187f9b3771ad022a887979e0bf34ed9d1d
RUN apt-get update \
 && apt-get install -y --no-install-recommends iproute2 \
 && rm -rf /var/lib/apt/lists/*
