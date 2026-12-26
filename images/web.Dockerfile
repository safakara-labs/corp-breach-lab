FROM ghcr.io/digininja/dvwa:latest@sha256:563ed76f172b2199824bf02a091c22187f9b3771ad022a887979e0bf34ed9d1d
RUN apt-get update \
 && apt-get install -y --no-install-recommends iproute2 \
 && rm -rf /var/lib/apt/lists/*

# --- Wazuh agent ---
ADD https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/wazuh-agent_4.14.1-1_amd64.deb /tmp/wazuh-agent.deb
RUN apt-get update \
 && WAZUH_MANAGER=10.40.0.10 WAZUH_AGENT_NAME=web apt-get install -y --no-install-recommends /tmp/wazuh-agent.deb \
 && rm -rf /tmp/wazuh-agent.deb /var/lib/apt/lists/*
RUN rm -f /var/log/apache2/access.log && touch /var/log/apache2/access.log \
 && printf '<ossec_config>\n  <localfile>\n    <log_format>apache</log_format>\n    <location>/var/log/apache2/access.log</location>\n  </localfile>\n</ossec_config>\n' >> /var/ossec/etc/ossec.conf
