#!/bin/bash
# Waits up to 20 minutes for Pages to serve the $CHANNEL InRelease and
# repomd.xml whose SHA-256 are $IN_RELEASE and $REPOMD.
set -euo pipefail

url=https://ajdailey.github.io/packages
for _ in $(seq 120); do
  deb=$(curl -fsSL "$url/deb/dists/$CHANNEL/InRelease" 2> /dev/null | sha256sum | cut -d' ' -f1) || deb=""
  rpm=$(curl -fsSL "$url/rpm/$CHANNEL/repodata/repomd.xml" 2> /dev/null | sha256sum | cut -d' ' -f1) || rpm=""
  if [ "$deb" = "$IN_RELEASE" ] && [ "$rpm" = "$REPOMD" ]; then
    echo "Pages serves this run's $CHANNEL indexes"
    exit 0
  fi
  sleep 10
done
echo "::error::Pages did not serve this run's $CHANNEL indexes within 20 minutes"
exit 1
