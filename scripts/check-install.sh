#!/bin/sh
# Runs the README commands for $CHANNEL in a Debian, Ubuntu or Fedora
# container as root, checks that $PACKAGE installs at $VERSION, and removes
# it. $URL is the Pages root (default https://ajdailey.github.io/packages).
set -eu

url=${URL:-https://ajdailey.github.io/packages}
file=ajdailey
[ "$CHANNEL" = stable ] || file=ajdailey-$CHANNEL

if command -v apt-get > /dev/null; then
  apt-get update -q > /dev/null
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends curl ca-certificates > /dev/null
  # The README commands, without sudo, with -y and the exact version.
  mkdir -p /etc/apt/keyrings &&
    curl -fsSLo /etc/apt/keyrings/ajdailey-packages.asc "$url/ajdailey-packages.asc" &&
    curl -fsSLo /etc/apt/sources.list.d/ajdailey.sources "$url/$file.sources" &&
    apt update && DEBIAN_FRONTEND=noninteractive apt install -y "$PACKAGE=$VERSION" || exit 1
  apt-cache policy "$PACKAGE"
  dpkg-query -W -f '${Status} ${Version}\n' "$PACKAGE" | grep -qxF "install ok installed $VERSION"
  dpkg -V "$PACKAGE"
  apt-get remove -y -q "$PACKAGE"
  if dpkg-query -W -f '${Status}\n' "$PACKAGE" 2> /dev/null | grep -q '^install ok installed'; then exit 1; fi
else
  curl -fsSLo /etc/yum.repos.d/ajdailey.repo "$url/$file.repo" &&
    dnf install -y "$PACKAGE-$VERSION" || exit 1
  rpm -q "$PACKAGE" | grep -qxF "$PACKAGE-$VERSION.$(rpm -E %_arch)"
  rpm -V "$PACKAGE"
  # dnf installed it under gpgcheck=1 with the repository key.
  rpm -qa 'gpg-pubkey*' --qf '%{VERSION}\n' | grep -qi '786877d9$'
  dnf remove -y -q "$PACKAGE"
  if rpm -q "$PACKAGE"; then exit 1; fi
fi
echo "PASS: $PACKAGE $VERSION from $CHANNEL installed and removed"
