# syntax=docker/dockerfile:1
# baobab-payments: the Baobab Payment API (ADR-PAY-0001) with the sandbox provider.
# Base images are pinned by tag and digest; never latest.

FROM rust:1.100-trixie@sha256:e84068000361bf3d4a5ba2b7647f62893528b1eb9f847d7a23b493f5ce8ea254 AS build
WORKDIR /src
# Dependencies first, so source changes reuse the cached dependency layer.
COPY Cargo.toml Cargo.lock ./
RUN mkdir src && echo 'fn main() {}' > src/main.rs && touch src/lib.rs \
 && cargo build --release --locked \
 && rm -rf src
COPY contracts ./contracts
COPY src ./src
COPY tests/fixtures/authority-contract-cases.json /authority-contract-cases.json
RUN touch src/main.rs src/lib.rs \
 && cargo build --release --locked \
 && target/release/baobab-payments contract-self-test \
 && target/release/baobab-payments contract-conformance /authority-contract-cases.json \
 && cp target/release/baobab-payments /baobab-payments

# The pinned distroless Debian 13 base still contains three fixed-version
# findings: libssl3t64 (CVE-2026-75804, CVE-2026-84782), libzstd1
# (CVE-2026-124851) and zlib1g (CVE-2026-95839). Payments uses rustls, but
# the runtime image still carries these libraries. Replace them with current
# Debian Trixie security packages fetched through the signed apt metadata in
# the already-pinned build image. Fail closed unless every package reaches
# the fixed version; remove this stage when the distroless digest includes them.
FROM rust:1.100-trixie@sha256:e84068000361bf3d4a5ba2b7647f62893528b1eb9f847d7a23b493f5ce8ea254 AS runtime-security-libs
RUN set -eu; apt-get update; \
    apt-get install -y --no-install-recommends --reinstall --download-only libssl3t64 libzstd1 zlib1g; \
    mkdir -p /out/var/lib/dpkg/status.d; \
    for package in libssl3t64 libzstd1 zlib1g; do \
      deb=$(find /var/cache/apt/archives -maxdepth 1 -type f -name "${package}_*.deb" -print -quit); \
      test -n "$deb" || { echo "missing downloaded package: $package" >&2; exit 1; }; \
      version=$(dpkg-deb -f "$deb" Version); \
      case "$package" in \
        libssl3t64) minimum=3.5.7-1~deb13u3 ;; \
        libzstd1) minimum=1.5.7+dfsg-1+deb13u1 ;; \
        zlib1g) minimum=1:1.3.dfsg+really1.3.1-1+deb13u1 ;; \
      esac; \
      dpkg --compare-versions "$version" ge "$minimum" \
        || { echo "$package $version is older than fixed $minimum" >&2; exit 1; }; \
      dpkg-deb -x "$deb" /out; \
      dpkg-deb -f "$deb" > "/out/var/lib/dpkg/status.d/$package"; \
    done; \
    rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb

FROM gcr.io/distroless/cc-debian13:nonroot@sha256:83b9b50586253821cf63ffcec87d3d94265a093ad30da232039af962dd8f4edf
ARG VERSION=0.0.0-dev
ARG REVISION=unknown
LABEL org.opencontainers.image.title="baobab-payments" \
      org.opencontainers.image.description="Baobab Payment API (sandbox provider only; HyperSwitch not yet integrated)" \
      org.opencontainers.image.source="https://github.com/baobab-platform/baobab-payments" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.vendor="Baobab Platform"
COPY --from=runtime-security-libs /out/ /
COPY --from=build /baobab-payments /usr/local/bin/baobab-payments
USER 65532:65532
EXPOSE 8080
ENV HTTP_PORT=8080
HEALTHCHECK --interval=15s --timeout=5s --start-period=10s --retries=3 \
  CMD ["/usr/local/bin/baobab-payments", "healthcheck"]
ENTRYPOINT ["/usr/local/bin/baobab-payments"]
