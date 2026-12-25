# SafeRoute service (AB#925). Multi-stage build; final image is distroless and non-root.
# Build only: nothing is pushed to a registry or deployed.
# Hardening (AB#948): build with the Go 1.27 toolchain so the static binary carries
# a patched standard library (go.mod still declares language version 1.24).
FROM golang:1.27.5-alpine@sha256:8a75a689dd0c842764e6df05ff6d8a06fd2c2824f3668352f747bef28e6b39fa AS build
WORKDIR /src
COPY go.mod ./
COPY cmd ./cmd
COPY internal ./internal
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/saferoute ./cmd/saferoute

FROM gcr.io/distroless/static-debian12:nonroot@sha256:afa5c872c891853ca7fcf1f12c3edb23f7eeef36189728842dd51042ff57f7ab
COPY --from=build /out/saferoute /saferoute
USER nonroot:nonroot
EXPOSE 8080
ENTRYPOINT ["/saferoute"]
