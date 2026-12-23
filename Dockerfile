# syntax=docker/dockerfile:1
# Build:  docker build -t neko-workspace .          (Tests im Build: --build-arg RUN_TESTS=1)
# Start:  docker run -p 8080:8080 -v neko-workspace-data:/data neko-workspace
ARG BUILD_IMAGE=dlang2/ldc-ubuntu:latest
ARG RUNTIME_IMAGE=ubuntu:24.04

FROM ${BUILD_IMAGE} AS build
ARG RUN_TESTS=0
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential libssl-dev zlib1g-dev libpq-dev ca-certificates \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY dub.sdl dub.selections.json ./
COPY source ./source
COPY views ./views
COPY tests ./tests
RUN if [ "$RUN_TESTS" = "1" ]; then dub test --compiler=ldc2; fi
RUN dub build --build=release --compiler=ldc2

FROM ${RUNTIME_IMAGE}
# Hinweis: Laufzeit- und Build-Image sollten dieselbe Ubuntu-Version haben (glibc).
RUN apt-get update \
 && (apt-get install -y --no-install-recommends libssl3t64 zlib1g libpq5 ca-certificates \
     || apt-get install -y --no-install-recommends libssl3 zlib1g libpq5 ca-certificates) \
 && rm -rf /var/lib/apt/lists/* \
 && groupadd -g 10001 neko \
 && useradd -u 10001 -g 10001 -r -s /usr/sbin/nologin neko \
 && mkdir /data && chown neko:neko /data
COPY --from=build /src/neko-workspace /usr/local/bin/neko-workspace
USER 10001:10001
COPY config/default.json /etc/neko-workspace/default.json
ENV NEKO_CONFIG=/etc/neko-workspace/default.json \
    NEKO_DB=/data/neko-workspace.db \
    NEKO_STORAGE=/data/files \
    NEKO_PORT=8080
VOLUME ["/data"]
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/neko-workspace"]
