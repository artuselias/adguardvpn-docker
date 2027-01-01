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

1. Optionally copy `.env.example` to `.env` to override
   `ADGUARD_LOCATION`, `ADGUARD_SEND_REPORTS`, `PUID`, or `PGID`. Before first
   start, create the persistent directories and ensure they are writable by
   the configured UID/GID:

   ```sh
   mkdir -p config downloads/complete downloads/incomplete
   stat -c '%u:%g %n' config downloads downloads/complete downloads/incomplete
   ```

   Set `PUID` and `PGID` in `.env` to the numeric owner/group shown for these
   directories; they should all show the same pair. These IDs belong to the
   NAS account that owns the folders, not to a special Docker user.
   Downloads are saved in the project's `downloads` folder by default.
2. Start the image:

   ```sh
   sudo docker compose up --build -d
   ```

3. Follow startup and authentication:

   ```sh
   sudo docker compose logs -f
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
includes custom startup scripts. A
[community report for a DXP2800](https://github.com/FabioCuccaro/ugreen_tailscale/blob/main/docker-compose.yml)
confirms UGOS accepted Compose `devices` and `cap_add` there; exact UI behavior
can vary by UGOS version and NAS model.

1. In the Docker app, create a Project and choose a project directory on a
   storage volume, for example `/volume1/docker/adguardvpn-docker`. Put the
   repository files there, including `Dockerfile` and
   `docker-compose.ugreen.yml`. Select that file as the project's Compose
   configuration. It intentionally omits the Compose `build` block and
   `env_file` dependency so the UI does not need to resolve a build context or
   an untracked `.env` file while importing the configuration.
2. Enable SSH in UGOS Pro and build the local image. If Docker commands return
   a socket permission error unless run as root, prefix them with `sudo`; do
   not switch to a guessed or newly-created `docker` account:

   ```sh
   cd /volume1/docker/adguardvpn-docker
   sudo docker build --network=host --build-arg ADGUARDVPN_VERSION=1.9.4 -t adguard-vpn:1.9.4 .
   ```

   Re-run this command after changing the AdGuard CLI version.
   `--network=host` lets build steps use the NAS network rather than Docker's
   build-network DNS. The Compose `dns:` entries apply only after the service
   starts; they do not configure DNS for image builds.
3. Before starting the project, verify over SSH that the NAS exposes the TUN
   device:

   ```sh
   test -c /dev/net/tun && echo "TUN device available"
   ```

4. Create the bind-mount directories before deploying, and check their numeric
   owner/group IDs:

   ```sh
   cd /volume1/docker/adguardvpn-docker
   mkdir -p config downloads/complete downloads/incomplete
   id
   stat -c '%u:%g %n' config downloads downloads/complete downloads/incomplete
   ```

   Edit `PUID` and `PGID` in `docker-compose.ugreen.yml` to the matching
   numeric IDs. Make sure `config`, `downloads`, and both download subfolders
   have the same owner/group and are writable by that account. If necessary,
   adjust ownership/permissions with UGOS File Manager or the NAS's supported
   ACL tools; do not make the folders world-writable. Do not use `sudo mkdir`
   for these folders unless you also set their ownership/ACLs afterward:
   `sudo` runs the Docker client as root but does not choose the container's
   `PUID`/`PGID`. Keep the folders on persistent NAS storage. Do not set
   `PUID=0`; if `stat` shows owner `0:0`, assign the folders to a regular NAS
   account using UGOS File Manager/ACLs and use that account's numeric IDs.
5. The UGREEN Compose file publishes port `9091` on the NAS interfaces for
   access from your LAN. Restrict it to your trusted LAN in the NAS firewall;
   do not expose it to the Internet.
6. Deploy the Project in the Docker app. The Compose service must retain
   both `devices: /dev/net/tun:/dev/net/tun` and `cap_add: NET_ADMIN`; do not
   replace them with `privileged: true`.
7. Follow the first-run login link in the project logs. Open Transmission from
   a computer on your LAN using `http://<NAS-LAN-IP>:9091/transmission/web/`.
   Port `9091` is available only after the VPN is authorized and its tunnel
   firewall setup succeeds.

If the logs stop after printing AdGuard VPN configuration, follow the streamed
output after `Checking AdGuard VPN login status...`. If the status request
times out, inspect the CLI's own log for DNS/control-plane errors:

```sh
sudo docker exec adguard-vpn-1 tail -n 100 /config/.local/share/adguardvpn-cli/app.log
```

The startup bounds the status check to two minutes and shows its output while
it runs. A timed-out status check prevents Transmission from starting; resolve
AdGuard VPN endpoint connectivity before retrying.

If you prefer to deploy using SSH instead of the Docker app:

```sh
cd /volume1/docker/adguardvpn-docker
sudo docker build --network=host --build-arg ADGUARDVPN_VERSION=1.9.4 -t adguard-vpn:1.9.4 .
sudo docker compose -f docker-compose.ugreen.yml config
sudo docker compose -f docker-compose.ugreen.yml up -d
sudo docker compose -f docker-compose.ugreen.yml logs -f
```

If the build still reports `DNS: transient error`, check name resolution from
the NAS over SSH:

```sh
getent hosts dl-cdn.alpinelinux.org
cat /etc/resolv.conf
```

To distinguish NAS DNS from Docker bridge DNS, compare a container on the
default bridge with one using the NAS network:

```sh
sudo docker run --rm --network bridge --entrypoint /bin/busybox adguard-vpn:1.9.4 nslookup dl-cdn.alpinelinux.org
sudo docker run --rm --network host --entrypoint /bin/busybox adguard-vpn:1.9.4 nslookup dl-cdn.alpinelinux.org
```

If the bridge query times out but the host-network query returns addresses,
Docker's bridge/embedded DNS forwarding is failing even though the NAS can
reach its configured resolver. Keep `--network=host` for the image build; a
host-level fix requires correcting Docker/UGOS DNS forwarding or its firewall.
If the host-network query also fails, fix the NAS DNS or Internet connection.
In either case, `nftables: no such package` is only a follow-on error: APK
could not download its package indexes, so it cannot see the package list.

If `/dev/net/tun` is missing or the NAS kernel refuses `NET_ADMIN`, this
deployment cannot provide the required VPN tunnel and firewall on that model/
configuration. Do not work around that by enabling privileged mode; use a
supported NAS/kernel or run the VPN gateway on a separate Linux host.

### Fixing Transmission download-folder warnings

The LinuxServer Transmission image expects both `/downloads/complete` and
`/downloads/incomplete` to exist. It also tries to set the mounted folders'
owner to its `abc` user. On NAS filesystems where Docker cannot change bind
mount ownership, this produces the `stat cannot statx` and `Permissions could
not be set` messages. Create the folders before starting and set `PUID` /
`PGID` to their existing NAS owner/group as described above; do not use
`chmod 777`.

If the project is already deployed, stop it first, create the missing folders,
correct the IDs/ACLs, update `PUID`/`PGID`, then redeploy. Keep the existing
`config/` directory; it contains the Transmission and VPN state.

## Use and verification

The Transmission web interface is available on the host at
<http://localhost:9091/transmission/web/>. The standard Compose file binds it
to loopback; the UGREEN-specific file publishes it on the NAS interfaces for
LAN access.
Downloaded files are stored in the project's `downloads` directory by default.
Torrent peer traffic is not published directly on a host port; inbound peers
require VPN-provider port forwarding, which AdGuard VPN may not offer.

Check the VPN and Transmission status with:

```sh
sudo docker compose exec -e HOME=/config adguard-vpn adguardvpn-cli status
sudo docker compose ps
```

If VPN or firewall setup fails, Transmission remains stopped and its
non-tunnel egress remains blocked by nftables. After resolving the issue,
restart the service:

```sh
sudo docker compose restart adguard-vpn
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
| `ADGUARDVPN_VERSION` | No | `1.9.4` | AdGuard VPN CLI release used at build time. |
| `ADGUARD_LOCATION` | No | Fastest | VPN country, city, or ISO code. |
| `ADGUARD_SEND_REPORTS` | No | `off` | Set to `on` to send AdGuard reports. |
| `PUID` / `PGID` | No | `1000` | Numeric owner/group used by the LinuxServer Transmission process; set these to match the bind-mounted directories. |

Change the relative `./downloads:/downloads` bind in the selected Compose file
if downloads should be stored in a different NAS directory. In
`docker-compose.ugreen.yml`, set `ADGUARD_LOCATION` and
`ADGUARD_SEND_REPORTS` directly in the `environment` section.
