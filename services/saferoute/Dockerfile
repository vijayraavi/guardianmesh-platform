# SafeRoute service (AB#925). Multi-stage build; final image is distroless and non-root.
# Build only: nothing is pushed to a registry or deployed.
FROM golang:1.24-alpine AS build
WORKDIR /src
COPY go.mod ./
COPY cmd ./cmd
COPY internal ./internal
RUN CGO_ENABLED=0 GOOS=linux go build -trimpath -ldflags="-s -w" -o /out/saferoute ./cmd/saferoute

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/saferoute /saferoute
USER nonroot:nonroot
EXPOSE 8080
ENTRYPOINT ["/saferoute"]
