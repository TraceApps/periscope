# Periscope Server, as one small image, built from source. From the
# repository's root, with the agent built first for the image to hand out
# (tool/build_agent.sh, copied to build/server-agents):
#
#   docker build -f rust/crates/periscope-server/Dockerfile .
#
# tool/build_server_image.sh is the quicker way (Dockerfile.prebuilt).
#
# Run it with a volume for its data:
#
#   docker run -d -p 28740:28740 -p 28740:28740/udp -v periscope:/data periscope-server
#
# (28740/udp is the relay, for connections that can't go direct.)

FROM node:22-bookworm-slim AS web
WORKDIR /web
COPY rust/crates/periscope-server/web/package.json rust/crates/periscope-server/web/package-lock.json ./
RUN npm ci --no-audit --no-fund
COPY rust/crates/periscope-server/web/ ./
RUN npm test && npm run build

FROM rust:1-bookworm AS server
WORKDIR /src
COPY rust/ ./
COPY third_party/ /third_party/
COPY --from=web /web/dist crates/periscope-server/web/dist
RUN cargo build --release -p periscope-server && \
    cp target/release/periscope-server /periscope-server

FROM debian:12-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libasound2 libstdc++6 iputils-ping && \
    rm -rf /var/lib/apt/lists/* && \
    useradd --system --uid 1000 --home /data periscope && mkdir /data && chown periscope /data
COPY --from=server /periscope-server /usr/local/bin/periscope-server
# The agent, for install and help links to download.
COPY build/server-agents/ /opt/periscope/agents/
# Runs as its own user (PUID/PGID, 1000), after giving it the data folder:
# see entrypoint.sh.
COPY rust/crates/periscope-server/entrypoint.sh /usr/local/bin/entrypoint.sh
ENV PERISCOPE_DATA=/data PERISCOPE_PORT=28740
VOLUME /data
EXPOSE 28740 28740/udp
# Healthy once the server answers (periscope-server health asks it; the
# image has no curl). Migrations and a restore run before it listens, so
# the first two minutes don't count against it.
HEALTHCHECK --interval=30s --timeout=10s --start-period=2m --start-interval=5s --retries=3 \
  CMD ["periscope-server", "health"]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
