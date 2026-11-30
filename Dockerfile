# syntax=docker/dockerfile:1
# adnanh/webhook built with Go from the source of a pinned release, on Alpine.
# Hooks are not part of the image: mount them on /etc/webhook/hooks.yaml.
# No user is created: run it with any uid (user: / --user).

# Global, so that both stages (build and version label) read it.
# renovate: datasource=github-releases depName=adnanh/webhook
ARG WEBHOOK_VERSION="2.8.3"

# Cross-compiles on the build platform: no QEMU for the Go build.
FROM --platform=$BUILDPLATFORM docker.io/library/golang:1.27.4-alpine3.24@sha256:70bd7ddea8b6cbe5d6943cde279d6b67feb10cc924fb9100d1d8757c1575b280 AS builder

ARG WEBHOOK_VERSION
ARG TARGETOS
ARG TARGETARCH
# v7 for linux/arm/v7: Go wants GOARM=7 (empty, so ignored, elsewhere).
ARG TARGETVARIANT

# The source and every dependency come from the Go module proxy and are
# checked against the Go checksum database (sum.golang.org), so no checksum
# is kept here. The tags have no "v" prefix: Go resolves the tag to a
# pseudo-version of its commit. The module zip leaves out vendor/ (but keeps
# vendor/modules.txt), hence -mod=mod.
RUN mkdir /out && \
    dir="$(go mod download -json "github.com/adnanh/webhook@${WEBHOOK_VERSION}" \
           | sed -n 's/^\t"Dir": "\(.*\)",$/\1/p')" && \
    test -n "$dir" && \
    cp "$dir/LICENSE" /out/LICENSE && \
    CGO_ENABLED=0 GOOS="$TARGETOS" GOARCH="$TARGETARCH" GOARM="${TARGETVARIANT#v}" \
    go build -C "$dir" -mod=mod -trimpath -ldflags="-s -w" -o /out/webhook .

FROM docker.io/library/alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf

ARG WEBHOOK_VERSION

LABEL name="docker-webhook" \
      maintainer="Jee jee@jeer.fr" \
      description="Lightweight tool to run shell commands on HTTP requests" \
      url="https://github.com/adnanh/webhook" \
      org.label-schema.vcs-url="https://github.com/jee-r/docker-webhook" \
      org.opencontainers.image.title="webhook" \
      org.opencontainers.image.description="adnanh/webhook built with Go from its release source on Alpine" \
      org.opencontainers.image.source="https://github.com/jee-r/docker-webhook" \
      org.opencontainers.image.version="${WEBHOOK_VERSION}" \
      org.opencontainers.image.licenses="MIT"

# No apk upgrade: the base image is pinned by digest and Renovate bumps it.
RUN apk add --no-cache ca-certificates tzdata

COPY --from=builder /out/webhook /usr/local/bin/webhook
# MIT: ship the license of the redistributed binary.
COPY --from=builder /out/LICENSE /usr/share/doc/webhook/LICENSE

WORKDIR /etc/webhook
EXPOSE 9000

# webhook answers "OK" on / as soon as it listens, even when no hook loaded:
# this checks that the server is up, not the hooks. Set HEALTHCHECK_URL when
# webhook runs with another -port, -ip or with -secure.
HEALTHCHECK --interval=1m --timeout=10s --start-period=10s --retries=3 \
    CMD wget -q -T 5 -O /dev/null "${HEALTHCHECK_URL:-http://127.0.0.1:9000/}" || exit 1

ENTRYPOINT ["webhook"]
CMD ["-hooks", "/etc/webhook/hooks.yaml", "-verbose"]
