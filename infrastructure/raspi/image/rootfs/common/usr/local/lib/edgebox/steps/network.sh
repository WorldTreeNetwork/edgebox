#!/usr/bin/env bash
set -Eeuo pipefail
source /usr/local/lib/edgebox/common.sh

connection=$(nmcli -g GENERAL.CONNECTION device show "$EDGEBOX_LAN_INTERFACE")
[[ -n "$connection" && "$connection" != -- ]] || die "no NetworkManager connection for $EDGEBOX_LAN_INTERFACE"
if [[ "$EDGEBOX_NETWORK_MODE" == static ]]; then
  nmcli connection modify "$connection" \
    ipv4.method manual \
    ipv4.addresses "$EDGEBOX_LAN_ADDRESS" \
    ipv4.gateway "$EDGEBOX_LAN_GATEWAY" \
    ipv4.dns "$EDGEBOX_LAN_DNS" \
    ipv4.dhcp-hostname "" \
    ipv6.dhcp-hostname ""
else
  # A lease taken before first boot caches the stock hostname. Setting the
  # option and reapplying makes NetworkManager send EDGEBOX_HOSTNAME.
  nmcli connection modify "$connection" \
    ipv4.dhcp-hostname "$EDGEBOX_HOSTNAME" \
    ipv6.dhcp-hostname "$EDGEBOX_HOSTNAME"
fi
nmcli connection up "$connection"
