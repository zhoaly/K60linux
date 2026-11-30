#!/usr/bin/env bash
set -euo pipefail
source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
[[ $(id -u) == 0 && $(dpkg --print-architecture) == arm64 ]]
# Ubuntu ARM64 archives. Keep the signed distribution suites and components.
[[ -e /etc/apt/sources.list.d/ubuntu.sources.k60-before.save ]] || cp -p /etc/apt/sources.list.d/ubuntu.sources /etc/apt/sources.list.d/ubuntu.sources.k60-before.save
sed -i -E 's#^URIs: http(s)?://(archive.ubuntu.com/ubuntu/?|security.ubuntu.com/ubuntu/?)$#URIs: http://ports.ubuntu.com/ubuntu-ports#' /etc/apt/sources.list.d/ubuntu.sources
export DEBIAN_FRONTEND=noninteractive
apt-get -o APT::Update::Error-Mode=any -o Acquire::Retries=2 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 update
mapfile -t packages < "$source_dir/packages.txt"
apt-get -y --no-install-recommends install "${packages[@]}"

# Once the CA bundle is installed, persist HTTPS for subsequent APT operations.
sed -i 's|^URIs: http://ports.ubuntu.com/ubuntu-ports$|URIs: https://ports.ubuntu.com/ubuntu-ports|' /etc/apt/sources.list.d/ubuntu.sources
apt-get -o APT::Update::Error-Mode=any -o Acquire::Retries=2 -o Acquire::https::Timeout=30 update
