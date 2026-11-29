#!/bin/sh
# Installs the repository tools in the Debian 13 container at fixed versions
# from a snapshot.debian.org date. Run as root.
set -eu

snapshot=20261120T000000Z

rm -f /etc/apt/sources.list.d/debian.sources
cat > /etc/apt/sources.list.d/snapshot.sources <<EOF
Types: deb
URIs: http://snapshot.debian.org/archive/debian/$snapshot
Suites: trixie trixie-updates
Components: main
Check-Valid-Until: no
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://snapshot.debian.org/archive/debian-security/$snapshot
Suites: trixie-security
Components: main
Check-Valid-Until: no
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
apt-get update -q
DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
  apt-utils=3.0.4 \
  ca-certificates=20250419+deb13u1 \
  createrepo-c=1.2.0-2+b1 \
  curl=8.14.1-2+deb13u7 \
  gpg=2.4.7-21+deb13u1+b5 \
  gpg-agent=2.4.7-21+deb13u1+b5 \
  jq=1.7.1-6+deb13u4 \
  rpm=4.20.1+dfsg-3
