#!/usr/bin/env bash
# Tailscale drops every packet sourced from 100.64.0.0/10 unless it arrives
# on tailscale0. Aliyun OSS internal, VPC DNS and instance metadata use that
# same range and return on eth0. Accept only conntrack replies.
set -euo pipefail
if ! nft list chain ip filter ts-input >/dev/null 2>&1; then
  exit 0
fi
if nft list chain ip filter ts-input | grep -q 'iifname "eth0" ip saddr 100.64.0.0/10 ct state established,related'; then
  exit 0
fi
nft insert rule ip filter ts-input \
  iifname "eth0" ip saddr 100.64.0.0/10 ct state established,related counter accept
echo "inserted aliyun cgnat return accept"
