# Stage 1: Builder — downloads WP-CLI and any tooling
FROM alpine:3.20 AS builder
WORKDIR /build
RUN apk add --no-cache curl \
    && curl -sLo wp-cli.phar https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar \
    && chmod +x wp-cli.phar

# Stage 2: Final WordPress image
FROM wordpress:latest AS final
COPY --from=builder /build/wp-cli.phar /usr/local/bin/wp
RUN chmod +x /usr/local/bin/wp
