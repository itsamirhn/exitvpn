# exitvpn

Turn a Linux box (e.g. a Raspberry Pi) into a Tailscale exit node whose traffic goes out through **NordVPN** or
**Cloudflare WARP**, with a kill switch and a built-in ad blocker. Switch VPN, country or server with one command.

```
phone / laptop ──tailscale──► Pi ──nord0 / warp0──► NordVPN / WARP ──► internet
```

Only exit-node traffic uses the VPN. The box's own traffic and Tailscale itself stay on the normal connection, so
your devices still connect to it directly.

## Setup

**1. Make the box a Tailscale exit node**

```sh
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up --advertise-exit-node
```

Then approve it in the [admin console](https://login.tailscale.com/admin/machines): open the machine's `...` menu,
choose **Edit route settings**, and tick **Use as exit node**.

**2. Install exitvpn**

```sh
git clone https://github.com/itsamirhn/exitvpn && cd exitvpn
./install.sh
```

It starts in `direct` mode, which is a plain exit node, with ad blocking on (see [Ad blocking](#ad-blocking); use
`ADBLOCK=0 ./install.sh` to skip it).

**3. Pick a VPN**

NordVPN: create an access token at [my.nordaccount.com](https://my.nordaccount.com/dashboard/nordvpn/manual-configuration/)
(NordVPN, then *Set up NordVPN manually*), then:

```sh
exitvpn nord-login      # paste the token when asked
exitvpn use nord NL
```

Cloudflare WARP (free, no account):

```sh
exitvpn warp-register
exitvpn use warp
```

**4. Use it from your devices**

In the Tailscale app pick **Exit node**, then the box. From a terminal:

```sh
tailscale set --exit-node=<box-name>    # on
tailscale set --exit-node=              # off
```

## Commands

```sh
exitvpn                            # status: mode, server, tunnel, exit IP
exitvpn use nord [COUNTRY]         # NordVPN, e.g. `use nord de`
exitvpn use warp                   # Cloudflare WARP (IPv4 + IPv6)
exitvpn use block                  # exit clients get no internet
exitvpn use direct                 # plain exit node, no VPN
exitvpn country de --city berlin   # NordVPN in a country / city
exitvpn server nl1304              # a specific NordVPN server
exitvpn restart [--same]           # reconnect (nord: fresh server unless --same)
exitvpn countries                  # all NordVPN countries with codes
exitvpn countries us               # cities in a country
exitvpn countries united           # search by name
exitvpn adblock [on|off]           # ad blocking; no argument shows stats and the dashboard login
```

Countries take a code or a name (`de`, `germany`, `ger`), cities a name (`--city "new york"`).

## Ad blocking

exitvpn runs [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) and sends all DNS through it: the box's own,
and that of exit clients. Ad, tracker and telemetry domains resolve to `0.0.0.0`; everything else goes to the VPN's
resolver through the tunnel (Quad9 over HTTPS in `direct` mode). It works in every mode, including `direct`. If
AdGuard Home stops, DNS bypasses it until it is back.

Exit clients are covered automatically. To filter devices that are not using the exit node too, set the box's
Tailscale IP as a global nameserver in the [DNS settings](https://login.tailscale.com/admin/dns) (and add a public one
after it if the box being down should not take your DNS with it).

The dashboard is at `http://<box-tailscale-ip>:3000`; `exitvpn adblock` prints the address and login. DNS and the
dashboard only answer over Tailscale.

DNS blocking can't remove YouTube ads (they come from the same servers as the videos), and devices or browsers with
their own encrypted DNS (Android *Private DNS*, Chrome *Secure DNS*) bypass it.

## How it works

- Tunnels are plain WireGuard interfaces (`nord0`, `warp0`). No VPN apps, so nothing fights Tailscale over routes
  or DNS.
- Traffic arriving from `tailscale0` is routed into the tunnel. A firewall rule rejects it on any other interface,
  so if the tunnel drops, exit clients go offline instead of leaking.
- Exit clients resolve names through the box, so in VPN modes the box's DNS goes to the VPN's resolver through the
  tunnel. With ad blocking on, it passes through AdGuard Home first.
- A timer checks the tunnel every minute and reconnects (to a fresh NordVPN server) after 3 minutes without a
  handshake. Rules are restored at boot before Tailscale starts.
- State and keys live in `/etc/exitvpn`, readable only by root.

## Notes

- NordVPN has no IPv6, so IPv6 from exit clients is blocked in `nord` mode. WARP carries both.
- While a VPN mode is on, the box's own DNS depends on the tunnel too.
- WARP registration uses the same unofficial API as the consumer app and could change.
- Ad blocking needs port 53 free (no `systemd-resolved` stub or other DNS server listening on it).
- Needs Linux with nftables, iproute2, Python 3.12+, curl 7.62+ and wireguard-tools. `install.sh` pulls the missing ones
  on Debian / Raspberry Pi OS.

## Monitoring

If `/var/lib/prometheus/node-exporter` exists (node_exporter's textfile directory), exitvpn writes `exitvpn.prom`
there every minute:

| Metric | |
|---|---|
| `exitvpn_mode{mode}` | 1 for the active mode |
| `exitvpn_tunnel_up` | tunnel interface exists |
| `exitvpn_handshake_age_seconds` | seconds since the last WireGuard handshake |
| `exitvpn_server_info{hostname,country,city}` | current NordVPN server |
| `exitvpn_killswitch_blocked_packets_total` | exit packets the kill switch rejected |
| `exitvpn_dns_redirected_packets_total` | DNS packets redirected to the ad blocker or the tunnel's resolver |
| `exitvpn_reconnects_total` | reconnects by the health check |
| `exitvpn_adblock_enabled` | ad blocking is on |
| `exitvpn_adblock_queries`, `exitvpn_adblock_blocked` | DNS queries and blocked queries in the last 24 hours |

To ship them to Grafana Cloud (free tier is plenty) with [Alloy](https://grafana.com/docs/alloy/latest/set-up/install/linux/):

```sh
sudo install -d /var/lib/prometheus/node-exporter
sudo install -m640 -g alloy /dev/stdin /etc/alloy/grafana-cloud-token   # paste the token, Ctrl-D
# copy grafana/config.alloy to /etc/alloy/config.alloy, fill in <REMOTE_WRITE_URL> and <INSTANCE_ID>
sudo systemctl restart alloy
```

Then import `grafana/exitvpn.json` in Grafana (Dashboards, New, Import).

## Uninstall

```sh
exitvpn use direct && exitvpn adblock off
sudo systemctl disable --now exitvpn.service exitvpn-check.timer
sudo rm -rf /usr/local/bin/exitvpn /usr/local/lib/exitvpn /var/lib/exitvpn-adblock /etc/systemd/system/exitvpn* \
  /etc/exitvpn /var/lib/prometheus/node-exporter/exitvpn.prom
sudo userdel exitvpn-dns; sudo systemctl daemon-reload
```

IP forwarding (`/etc/sysctl.d/99-exitvpn.conf`) stays on, since a Tailscale exit node needs it.

## License

[MIT](LICENSE)
