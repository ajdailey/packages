#!/bin/bash
# Updates the Pages tree in site/ (a copy of gh-pages, or empty) and signs it.
#
#   OPERATION=publish: downloads the .deb and .rpm files of release $TAG of
#     $APP, checks them against its SHA256SUMS, signs each .rpm, adds them to
#     $CHANNEL. An unreadable $APP changes nothing and writes skipped=true.
#   OPERATION=clear: removes every package of $APP from $CHANNEL.
#
# Then prunes both channels, regenerates their apt and yum indexes, signs
# them with GPG_PRIVATE_KEY (key $SIGNING_FPR, default the repository key)
# and copies the repository files and the key to the root. Appends
# key=value outputs to $OUT when it is set. Run from the repository root in
# the container, after tools.sh.
set -euo pipefail

fpr=${SIGNING_FPR:-CDFE1E1FA4D163623C3FDEAEF9EF0192786877D9}
# Packages kept per package name, architecture and format.
keep_stable=1
keep_testing=1
# Pages publishes at most 1 GB.
max_bytes=950000000
site=$PWD/site

fail() { echo "::error::$*" >&2; exit 1; }

case "$CHANNEL" in stable | testing) ;; *) fail "Channel '$CHANNEL' is not stable or testing" ;; esac
[[ "$TAG" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]*$ ]] || fail "Tag '$TAG' is not a release tag"
package=$(awk -v app="$APP" '$1 == app { print $2 }' apps.txt)
[ -n "$package" ] || fail "$APP is not listed in apps.txt"
[[ "$package" =~ ^[a-z0-9][a-z0-9.+-]*$ ]] || fail "Package name '$package' in apps.txt is not valid"

export GNUPGHOME
GNUPGHOME=$(mktemp -d)
printf '%s\n' "$GPG_PRIVATE_KEY" | gpg --batch --quiet --import
gpg --batch --list-secret-keys "$fpr" > /dev/null || fail "GPG_PRIVATE_KEY does not hold $fpr"
sign() { gpg --batch --yes --local-user "$fpr" --digest-algo SHA512 "$@"; }

deb_pool=$site/deb/pool/$CHANNEL/$package
rpm_pool=$site/rpm/$CHANNEL/$package
mkdir -p "$site/deb/pool/stable" "$site/deb/pool/testing" "$site/rpm/stable" "$site/rpm/testing"

# Prints "<format> <arch> <version>" for a .deb or .rpm.
describe() {
  case "$1" in
    *.deb) echo "deb $(dpkg-deb -f "$1" Architecture) $(dpkg-deb -f "$1" Version)" ;;
    *.rpm) rpm -qp --nosignature --qf 'rpm %{ARCH} %{EPOCHNUM}:%{VERSION}-%{RELEASE}\n' "$1" ;;
  esac
}
name_of() {
  case "$1" in
    *.deb) dpkg-deb -f "$1" Package ;;
    *.rpm) rpm -qp --nosignature --qf '%{NAME}\n' "$1" ;;
  esac
}
# Exit status 0 when version $2 is newer than $3 in format $1.
newer() {
  if [ "$1" = deb ]; then
    dpkg --compare-versions "$2" gt "$3"
  else
    [ "$(rpm --eval "%{lua: print(rpm.vercmp('$2', '$3'))}")" = 1 ]
  fi
}

fetch() { curl -fsSL --retry 5 --retry-all-errors --retry-delay 10 "$@"; }
api() {
  local auth=()
  [ -z "${GH_TOKEN:-}" ] || auth=(-H "Authorization: Bearer $GH_TOKEN")
  fetch "${auth[@]}" "https://api.github.com/repos/$1"
}

if [ "$OPERATION" = publish ]; then
  # A private app repository is unreadable: the run
  # changes nothing and succeeds.
  if ! api "$APP" > /dev/null 2>&1; then
    echo "::warning::$APP is not readable; nothing published"
    echo "skipped=true" >> "${OUT:-/dev/null}"
    exit 0
  fi
  download=$(mktemp -d)
  api "$APP/releases/tags/$TAG" > "$download/release.json" ||
    fail "No published release $TAG in $APP"
  jq -r '.assets[] | select(.name | test("^[A-Za-z0-9._+~-]+\\.(deb|rpm)$") or . == "SHA256SUMS")
    | "\(.name) \(.browser_download_url)"' "$download/release.json" > "$download/assets"
  while read -r name url; do
    fetch -o "$download/$name" "$url"
  done < "$download/assets"
  [ -f "$download/SHA256SUMS" ] || fail "Release $TAG of $APP has no SHA256SUMS"
  (
    cd "$download"
    ls -- *.deb *.rpm > files || fail "Release $TAG of $APP has no .deb or .rpm"
    grep -F -f files SHA256SUMS > sums
    [ "$(wc -l < sums)" -eq "$(wc -l < files)" ] || fail "SHA256SUMS does not list every package"
    sha256sum -c sums
  )
  mkdir -p "$deb_pool" "$rpm_pool"
  for file in "$download"/*.deb "$download"/*.rpm; do
    [ "$(name_of "$file")" = "$package" ] || fail "${file##*/} is not package $package"
    read -r format arch version < <(describe "$file")
    case "$format $arch" in
      "deb amd64" | "deb arm64" | "rpm x86_64" | "rpm aarch64") ;;
      *) fail "${file##*/}: architecture $arch is not published" ;;
    esac
    # Distribution file names; apt-ftparchive --arch selects on the _<arch>
    # suffix. A re-run of the same version replaces the file.
    if [ "$format" = rpm ]; then
      version=${version#0:}
      rpmsign --addsign --define "_gpg_name $fpr" --define "_gpg_digest_algo sha512" "$file" > /dev/null
      mv "$file" "$rpm_pool/$package-$version.$arch.rpm"
      if [ "$arch" = x86_64 ]; then echo "rpm_version=$version" >> "${OUT:-/dev/null}"; fi
    else
      mv "$file" "$deb_pool/${package}_${version}_$arch.deb"
      if [ "$arch" = amd64 ]; then echo "deb_version=$version" >> "${OUT:-/dev/null}"; fi
    fi
  done
  rm -rf "$download"
elif [ "$OPERATION" = clear ]; then
  rm -rf "$deb_pool" "$rpm_pool"
else
  fail "Operation '$OPERATION' is not publish or clear"
fi
echo "package=$package" >> "${OUT:-/dev/null}"

# Keeps the newest $2 files of each architecture in pool $1.
prune() {
  local pool=$1 keep=$2 format arch version file kept other
  [ -d "$pool" ] || return 0
  for format in deb rpm; do
    for arch in amd64 arm64 x86_64 aarch64; do
      local -a sorted=()
      for file in "$pool"/*."$format"; do
        [ -e "$file" ] || continue
        read -r _ a version < <(describe "$file")
        [ "$a" = "$arch" ] || continue
        # Insertion sort, newest first.
        local -a next=()
        local placed=0
        for other in "${sorted[@]}"; do
          if [ "$placed" = 0 ] && newer "$format" "$version" "${other%% *}"; then
            next+=("$version $file")
            placed=1
          fi
          next+=("$other")
        done
        [ "$placed" = 1 ] || next+=("$version $file")
        sorted=("${next[@]}")
      done
      kept=0
      for other in "${sorted[@]}"; do
        file=${other#* }
        if [ "$kept" -lt "$keep" ]; then
          kept=$((kept + 1))
        else
          echo "Pruned ${file#"$site"/}"
          rm -f "$file"
        fi
      done
    done
  done
}
for dir in "$site"/deb/pool/stable/* "$site"/rpm/stable/*; do
  [ "${dir##*/}" = repodata ] || prune "$dir" "$keep_stable"
done
for dir in "$site"/deb/pool/testing/* "$site"/rpm/testing/*; do
  [ "${dir##*/}" = repodata ] || prune "$dir" "$keep_testing"
done
find "$site/deb/pool" "$site/rpm" -mindepth 2 -type d -empty -delete

for suite in stable testing; do
  (
    cd "$site/deb"
    rm -rf "dists/$suite"
    for arch in amd64 arm64; do
      dir=dists/$suite/main/binary-$arch
      mkdir -p "$dir"
      apt-ftparchive --arch "$arch" packages "pool/$suite" > "$dir/Packages"
      gzip -9nk "$dir/Packages"
    done
    apt-ftparchive \
      -o APT::FTPArchive::Release::Origin=ajdailey \
      -o APT::FTPArchive::Release::Label=ajdailey \
      -o APT::FTPArchive::Release::Suite="$suite" \
      -o APT::FTPArchive::Release::Codename="$suite" \
      -o APT::FTPArchive::Release::Architectures="amd64 arm64" \
      -o APT::FTPArchive::Release::Components=main \
      release "dists/$suite" > Release.tmp
    mv Release.tmp "dists/$suite/Release"
    sign --clearsign -o "dists/$suite/InRelease" "dists/$suite/Release"
    sign --armor --detach-sign -o "dists/$suite/Release.gpg" "dists/$suite/Release"
  )
  createrepo_c --quiet --no-database "$site/rpm/$suite"
  sign --armor --detach-sign -o "$site/rpm/$suite/repodata/repomd.xml.asc" "$site/rpm/$suite/repodata/repomd.xml"
done
echo "in_release=$(sha256sum < "$site/deb/dists/$CHANNEL/InRelease" | cut -d' ' -f1)" >> "${OUT:-/dev/null}"
echo "repomd=$(sha256sum < "$site/rpm/$CHANNEL/repodata/repomd.xml" | cut -d' ' -f1)" >> "${OUT:-/dev/null}"

cp ajdailey-packages.asc ajdailey.sources ajdailey-testing.sources ajdailey.repo ajdailey-testing.repo "$site/"
touch "$site/.nojekyll"

bytes=$(du -sb --exclude=.git "$site" | cut -f1)
echo "Pages tree: $bytes bytes"
[ "$bytes" -le "$max_bytes" ] || fail "The Pages tree is $bytes bytes, over $max_bytes"
