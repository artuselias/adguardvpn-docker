FROM lscr.io/linuxserver/transmission:latest
ARG ADGUARDVPN_VERSION=1.9.4

RUN sed -i 's|http://|https://|g' /etc/apk/repositories && \
    for attempt in 1 2 3 4 5; do \
      if apk add --no-cache nftables; then break; fi; \
      if [ "$attempt" -eq 5 ]; then \
        echo "Unable to install nftables after 5 attempts; check build-time DNS and network access." >&2; \
        exit 1; \
      fi; \
      sleep "$attempt"; \
    done && \
    if ! command -v curl >/dev/null 2>&1; then apk add --no-cache curl; fi && \
    install -d /custom-cont-init.d /etc/s6-overlay/s6-rc.d/svc-vpn-monitor && \
    curl --retry 5 --retry-all-errors --retry-delay 2 -fsSLo /tmp/adguardvpn-install.sh \
      "https://raw.githubusercontent.com/AdguardTeam/AdGuardVPNCLI/v${ADGUARDVPN_VERSION}/scripts/release/install.sh" && \
    USER=root sh /tmp/adguardvpn-install.sh -V "${ADGUARDVPN_VERSION}" -a n && \
    ln -s /opt/adguardvpn_cli/adguardvpn-cli /usr/local/bin/adguardvpn-cli && \
    rm /tmp/adguardvpn-install.sh

COPY functions.sh /functions.sh
COPY adguard_config /custom-cont-init.d/10-adguard-vpn
COPY run /etc/s6-overlay/s6-rc.d/svc-transmission/run
COPY vpn-monitor /usr/local/bin/vpn-monitor
COPY root/ /

RUN chmod +x /custom-cont-init.d/10-adguard-vpn \
    /etc/s6-overlay/s6-rc.d/svc-transmission/run \
    /etc/s6-overlay/s6-rc.d/svc-vpn-monitor/run \
    /usr/local/bin/vpn-monitor
