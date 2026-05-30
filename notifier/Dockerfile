# Build stage — pure Go, CGO disabled, so the binary is fully static.
FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd ./cmd
COPY internal ./internal
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /refrigate-notifier ./cmd/refrigate-notifier

# Home Assistant add-on runtime. run.sh reads the Supervisor's options.json
# (via jq) and discovers the MQTT broker (via curl), then execs the notifier.
# Alpine 3.20 reached EOL on 2026-04-01; 3.22 is supported through 2027-05-01.
FROM alpine:3.22
RUN apk add --no-cache bash ca-certificates curl jq
COPY --from=build /refrigate-notifier /usr/local/bin/refrigate-notifier
COPY run.sh /run.sh
RUN chmod +x /run.sh
EXPOSE 8080
CMD ["/run.sh"]
