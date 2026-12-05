#!/bin/sh
# Ethtool-free link check for scripts: 1 when the interface has carrier, 0 otherwise.
set -u
[ -r "/sys/class/net/$1/carrier" ] || exit 2
read -r c < "/sys/class/net/$1/carrier" || exit 2
[ "$c" = 1 ]
