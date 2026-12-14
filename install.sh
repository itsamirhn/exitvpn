#!/bin/sh
set -eu
[ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
cd "$(dirname "$0")"

missing=""
for tool in wg:wireguard-tools nft:nftables curl:curl python3:python3 ip:iproute2; do
    command -v "${tool%%:*}" >/dev/null || missing="$missing ${tool#*:}"
done
if [ -n "$missing" ]; then
    command -v apt-get >/dev/null || { echo "please install:$missing"; exit 1; }
    apt-get update -q && apt-get install -y --no-install-recommends $missing
fi

install -m755 exitvpn /usr/local/bin/exitvpn
install -m644 systemd/* /etc/systemd/system/
printf 'net.ipv4.ip_forward = 1\nnet.ipv6.conf.all.forwarding = 1\n' > /etc/sysctl.d/99-exitvpn.conf
sysctl -q -p /etc/sysctl.d/99-exitvpn.conf
systemctl daemon-reload
systemctl enable --now exitvpn.service exitvpn-check.timer
[ "${ADBLOCK:-1}" = 0 ] || /usr/local/bin/exitvpn adblock on
echo "exitvpn installed, run: exitvpn status"
