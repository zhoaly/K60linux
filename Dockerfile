FROM ubuntu:24.04

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        android-sdk-libsparse-utils bc binutils bison build-essential busybox-static \
        ca-certificates cpio curl debhelper debootstrap device-tree-compiler \
        e2fsprogs fakeroot flex git gnupg kmod libdw-dev libelf-dev libssl-dev \
        lz4 mkbootimg perl python3 python3-venv rsync shellcheck ubuntu-keyring \
        xz-utils zstd \
    && rm -rf /var/lib/apt/lists/*

# Ubuntu 24.04's mkbootimg package omits this AOSP module.
RUN mkdir -p /usr/local/lib/python3.12/dist-packages/gki \
    && curl -fsSL --retry 3 -o /tmp/gki-certificate.b64 \
        'https://android.googlesource.com/platform/system/tools/mkbootimg/+/refs/tags/android-14.0.0_r17/gki/generate_gki_certificate.py?format=TEXT' \
    && module=/usr/local/lib/python3.12/dist-packages/gki/generate_gki_certificate.py \
    && base64 -d /tmp/gki-certificate.b64 > "$module" \
    && echo "6ee0b2e3c3323ae8fccf326bf9a526451eac977005efabf7d129b3063bcfb945  $module" | sha256sum -c - \
    && unlink /tmp/gki-certificate.b64 \
    && mkbootimg --help >/dev/null

WORKDIR /work
