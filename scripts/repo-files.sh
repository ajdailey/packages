#!/bin/sh
# Writes ajdailey.sources, ajdailey-testing.sources, ajdailey.repo and
# ajdailey-testing.repo. The .sources files name the key file
# /etc/apt/keyrings/ajdailey-packages.asc rather than embedding the key, which
# apt before 2.3.10 (Ubuntu 20.04, Debian 11) rejects. Architectures-Remove
# drops the foreign architectures the channels do not carry, so apt on a host
# with i386 or armhf enabled requests no index for them. Run from the
# repository root; the publish workflow runs it and fails when the result
# differs from the committed files.
set -eu

url=https://ajdailey.github.io/packages

sources() {
  cat <<EOF
Types: deb
URIs: $url/deb
Suites: $1
Components: main
Architectures-Remove: i386 armhf
Signed-By: /etc/apt/keyrings/ajdailey-packages.asc
EOF
}
sources stable > ajdailey.sources
sources "stable testing" > ajdailey-testing.sources

repo() {
  cat <<EOF
[ajdailey$1]
name=ajdailey packages ($2)
baseurl=$url/rpm/$2
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=$url/ajdailey-packages.asc
EOF
}
repo "" stable > ajdailey.repo
{
  repo "" stable
  echo
  repo -testing testing
} > ajdailey-testing.repo
