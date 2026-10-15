# What tool/build_agent_windows.sh builds in: Debian 12 with MinGW-w64, so
# the Windows agent is built here, on Linux, as the Linux one is. FFmpeg is
# built into the image (once; Docker keeps it) with the encoders Windows has:
# Media Foundation's (whatever the graphics card's maker installed, and
# Microsoft's own in software), AMD's AMF and NVIDIA's NVENC (both loaded
# from the driver at run time, so nothing of theirs is in the file).
FROM debian:12
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends \
      build-essential clang libclang-dev pkg-config nasm cmake curl ca-certificates xz-utils git \
      gcc-mingw-w64-x86-64-posix g++-mingw-w64-x86-64-posix mingw-w64-tools && \
    rm -rf /var/lib/apt/lists/* && \
    update-alternatives --set x86_64-w64-mingw32-gcc /usr/bin/x86_64-w64-mingw32-gcc-posix && \
    update-alternatives --set x86_64-w64-mingw32-g++ /usr/bin/x86_64-w64-mingw32-g++-posix

ARG FFMPEG=8.1
ARG NV_HEADERS=n12.2.72.0
ARG AMF=v1.5.3
RUN mkdir -p /tmp/nv && cd /tmp/nv && \
    curl -sSL "https://github.com/FFmpeg/nv-codec-headers/archive/refs/tags/$NV_HEADERS.tar.gz" | tar xz --strip-components=1 && \
    make PREFIX=/opt/ffmpeg install >/dev/null && \
    mkdir -p /tmp/amf && cd /tmp/amf && \
    curl -sSL "https://github.com/GPUOpen-LibrariesAndSDKs/AMF/releases/download/$AMF/AMF-headers-$AMF.tar.gz" | tar xz && \
    mkdir -p /opt/ffmpeg/include/AMF && cp -r "$(dirname "$(find . -path '*/core/Factory.h' | head -1)")/.." /tmp/amf-public && \
    cp -r /tmp/amf-public/* /opt/ffmpeg/include/AMF/ && \
    mkdir -p /tmp/ffmpeg && cd /tmp/ffmpeg && \
    curl -sSL "https://ffmpeg.org/releases/ffmpeg-$FFMPEG.tar.xz" | tar xJ --strip-components=1 && \
    PKG_CONFIG_PATH=/opt/ffmpeg/lib/pkgconfig ./configure --prefix=/opt/ffmpeg \
      --target-os=mingw32 --arch=x86_64 --cross-prefix=x86_64-w64-mingw32- --pkg-config=pkg-config \
      --extra-cflags=-I/opt/ffmpeg/include \
      --enable-static --disable-shared \
      --disable-programs --disable-doc --disable-network --disable-autodetect \
      --disable-everything \
      --enable-w32threads --enable-mediafoundation --enable-d3d11va \
      --enable-amf --enable-ffnvcodec --enable-nvenc \
      --enable-encoder=h264_mf,hevc_mf,h264_amf,hevc_amf,h264_nvenc,hevc_nvenc \
      --enable-decoder=h264,hevc --enable-parser=h264,hevc \
      --enable-hwaccel=h264_d3d11va,h264_d3d11va2,hevc_d3d11va,hevc_d3d11va2 \
      --enable-muxer=h264 --enable-protocol=file \
      --enable-avcodec --enable-avformat --enable-avutil --enable-swscale >/tmp/configure.log && \
    make -j"$(nproc)" >/dev/null && make install >/dev/null && \
    rm -rf /tmp/ffmpeg /tmp/nv /tmp/amf /tmp/amf-public

# Debian 12's MinGW ships d3d12.h but not d3d12video.h, which FFmpeg 8's
# hwcontext_d3d12va.h includes (for the one ID3D12VideoDevice pointer it
# holds). We never use D3D12; a stub that forward-declares that interface
# lets ffmpeg-sys's bindgen parse the header.
RUN printf '#ifndef PERISCOPE_STUB_D3D12VIDEO_H\n#define PERISCOPE_STUB_D3D12VIDEO_H\ntypedef struct ID3D12VideoDevice ID3D12VideoDevice;\n#endif\n' \
      > /usr/x86_64-w64-mingw32/include/d3d12video.h
