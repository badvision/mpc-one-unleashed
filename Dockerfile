# Cross-build environment for MPC One Gen1 firmware (armhf kernel + rootfs tooling).
FROM debian:bookworm
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
    gcc libc6-dev flex bison bc mawk perl \
    gcc-arm-linux-gnueabihf libc6-dev-armhf-cross libarchive-tools \
    git python3 curl xz-utils patch make libssl-dev liblzma-dev ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /work