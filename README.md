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

## UGREEN NAS (UGOS Pro)

Use the Docker app's **Project** (Compose stack), not its manually-created
single-container form. The stack needs the complete project folder because it
builds a local image and includes custom startup scripts. A
[community report for a DXP2800](https://github.com/FabioCuccaro/ugreen_tailscale/blob/main/docker-compose.yml)
confirms UGOS accepted Compose `devices` and `cap_add` there; exact UI behavior
can vary by UGOS version and NAS model.

1. In the Docker app, create a Project and choose a project directory on a
   storage volume, for example `/volume1/docker/adguardvpn-docker`. Put the
   repository files there, including `Dockerfile` and `docker-compose.yml`.
   Do not paste only the Compose YAML: the local build context is required.
2. Create `.env` in that directory. Set `DOWNLOADS_PATH` to an existing
   absolute folder on the NAS, for example `/volume1/downloads`. Do not use a
   path from another computer.
3. Before starting the project, verify over SSH that the NAS exposes the TUN
   device:

   ```sh
   test -c /dev/net/tun && echo "TUN device available"
   ```

4. The default web port is loopback-only. If you want to open Transmission
   from another LAN device, change the `9091` mapping in
   `docker-compose.yml` to `"9091:9091"` before starting, then restrict access
   to your trusted LAN using the NAS firewall. Do not expose it to the Internet.
5. Start/build the Project in the Docker app. The compose service must retain
   both `devices: /dev/net/tun:/dev/net/tun` and `cap_add: NET_ADMIN`; do not
   replace them with `privileged: true`.
6. Follow the first-run login link in the project logs. Open Transmission from
   a computer on your LAN using `http://<NAS-LAN-IP>:9091/transmission/web/`.

If the Docker app cannot build the local project or rejects Compose fields,
enable SSH in UGOS Pro and run the project's Compose commands from its folder:

```sh
cd /volume1/docker/adguardvpn-docker
docker compose config
docker compose up --build -d
docker compose logs -f
```

If `/dev/net/tun` is missing or the NAS kernel refuses `NET_ADMIN`, this
deployment cannot provide the required VPN tunnel and firewall on that model/
configuration. Do not work around that by enabling privileged mode; use a
supported NAS/kernel or run the VPN gateway on a separate Linux host.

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
