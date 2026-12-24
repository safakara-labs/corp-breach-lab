FROM debian:13-slim
RUN apt-get update && apt-get install -y --no-install-recommends nftables && rm -rf /var/lib/apt/lists/*
COPY firewall/ /etc/firewall/
RUN sed -i 's/\r$//' /etc/firewall/*.nft
CMD ["sh", "-c", "nft -f /etc/firewall/baseline.nft && exec sleep infinity"]