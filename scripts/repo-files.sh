#!/bin/sh
# Writes ajdailey.sources, ajdailey-testing.sources, ajdailey.repo and
# ajdailey-testing.repo from ajdailey-packages.asc. Run from the repository
# root; the publish workflow runs it and fails when the result differs from
# the committed files.
set -eu

url=https://ajdailey.github.io/packages

# deb822 needs each key line indented and each empty line as " .".
key=$(sed -e 's/^$/./' -e 's/^/ /' ajdailey-packages.asc)

sources() {
  cat <<EOF
Types: deb
URIs: $url/deb
Suites: $1
Components: main
Signed-By:
$key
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
