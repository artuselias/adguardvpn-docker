# adguardvpn-docker

Runs [AdGuard VPN CLI](https://github.com/AdguardTeam/AdGuardVPNCLI) and
[Transmission](https://transmissionbt.com/) in one container. An nftables
egress rule blocks Transmission traffic unless it leaves through the AdGuard
VPN tunnel. A supervised monitor also stops Transmission when the VPN reports
that it is disconnected. DNS requests from Transmission use AdGuard DNS and
are routed through the VPN too.

## Requirements

- Docker Engine with the Compose plugin.
- A host with `/dev/net/tun` available and the ability to grant the container
  `NET_ADMIN`.
- An AdGuard VPN account.

The container uses the TUN device and `NET_ADMIN` capability, but does not use
privileged mode or mount the Docker socket.

## Setup

1. Copy `.env.example` to `.env`.
2. Set `DOWNLOADS_PATH` to an existing host directory. Optionally select an
   AdGuard location with `ADGUARD_LOCATION` and choose whether to send reports
   with `ADGUARD_SEND_REPORTS`.
3. Start the image:

   ```sh
   docker compose up --build -d
   ```

4. Follow startup and authentication:

   ```sh
   docker compose logs -f
   ```

   On first startup, AdGuard VPN CLI prints a login link. Open it in a browser
   and authorize the CLI. Login data is not stored in `.env`.

AdGuard VPN CLI state and Transmission configuration are persisted in
`./config`.

The AdGuard VPN CLI version is pinned by `ADGUARDVPN_VERSION` (default
`1.9.4`). Set a newer release in `.env` to upgrade it, then rebuild the image.
The LinuxServer Transmission base image follows its `latest` tag.

## Use and verification

The Transmission web interface is available on the host at
<http://localhost:9091/transmission/web/>. It is bound to loopback by default;
adjust the `9091` port binding if you intentionally need LAN access.
Downloaded files are stored in the directory configured by `DOWNLOADS_PATH`.
Torrent peer traffic is not published directly on a host port; inbound peers
require VPN-provider port forwarding, which AdGuard VPN may not offer.

Check the VPN and Transmission status with:

```sh
docker compose exec -e HOME=/config adguard-vpn adguardvpn-cli status
docker compose ps
```

If VPN or firewall setup fails, Transmission remains stopped and its
non-tunnel egress remains blocked by nftables. After resolving the issue,
restart the service:

```sh
docker compose restart adguard-vpn
```

The firewall applies to Transmission's container user and permits replies to
the Docker gateway for the loopback-bound web UI. DNS via Docker's local
resolver is blocked for Transmission to avoid bypassing the tunnel; Compose
configures AdGuard DNS directly instead. The VPN client itself can use the
container's physical interface to reach its VPN endpoints. This is a
container-level policy; it does not change firewall rules on the Docker host.

## Configuration

| Variable | Required | Default | Description |
| --- | --- | --- | --- |
| `DOWNLOADS_PATH` | Yes | Not set | Host directory mounted at `/downloads`. |
| `ADGUARDVPN_VERSION` | No | `1.9.4` | AdGuard VPN CLI release used at build time. |
| `ADGUARD_LOCATION` | No | Fastest | VPN country, city, or ISO code. |
| `ADGUARD_SEND_REPORTS` | No | `off` | Set to `on` to send AdGuard reports. |
