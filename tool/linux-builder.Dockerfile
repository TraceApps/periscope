# What tool/build_agent.sh builds in: Debian 12 (so what it makes runs on
# every Linux since), with the build tools and libraries installed once
# rather than on every build.
FROM debian:12
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
      build-essential clang libclang-dev pkg-config nasm cmake curl ca-certificates xz-utils \
      libva-dev libdrm-dev libpipewire-0.3-dev libasound2-dev && \
    rm -rf /var/lib/apt/lists/*
# pipewire-rs names the Opus media subtype, which PipeWire's headers have
# from 0.3.68 and Debian 12's 0.3.65 doesn't. The agent never uses it; it's
# added where newer headers have it (after "ape", before the video types'
# fixed start, so no other value moves), for the build only.
RUN fmt=/usr/include/spa-0.2/spa/param/format.h && \
    (grep -q SPA_MEDIA_SUBTYPE_opus "$fmt" || \
     sed -i '/SPA_MEDIA_SUBTYPE_ape,/a\	SPA_MEDIA_SUBTYPE_opus,' "$fmt")
