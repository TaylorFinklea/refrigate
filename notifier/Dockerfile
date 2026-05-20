# Build stage
FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
# CGO_ENABLED=0 -> a fully static binary (modernc.org/sqlite is pure Go).
RUN CGO_ENABLED=0 go build -o /refrigate-notifier ./cmd/refrigate-notifier

# Runtime stage
FROM gcr.io/distroless/static-debian12
COPY --from=build /refrigate-notifier /refrigate-notifier
EXPOSE 8080
ENTRYPOINT ["/refrigate-notifier"]
