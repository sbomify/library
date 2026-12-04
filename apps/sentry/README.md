# Sentry (self-hosted)

Sentry is published as one sbomify product, **Sentry** (`AjrlB8a4vgHV`), with a release per
[self-hosted](https://github.com/getsentry/self-hosted) version. Every image in self-hosted's `docker-compose.yml` is
covered, and all of these apps carry `pinned_by: sentry`.

## Sentry's own services: components of the Sentry product

| App | Image | Source |
|-----|-------|--------|
| `sentry` | `ghcr.io/getsentry/sentry` | Docker attestation |
| `sentry-snuba` | `ghcr.io/getsentry/snuba` | Docker attestation |
| `sentry-relay` | `ghcr.io/getsentry/relay` | Docker attestation |
| `sentry-symbolicator` | `ghcr.io/getsentry/symbolicator` | Docker attestation |
| `sentry-taskbroker` | `ghcr.io/getsentry/taskbroker` | Docker attestation |
| `sentry-vroom` | `ghcr.io/getsentry/vroom` | `go.sum` (the image has no attestation) |
| `sentry-uptime-checker` | `ghcr.io/getsentry/uptime-checker` | Docker attestation |
| `sentry-launchpad` | `ghcr.io/getsentry/launchpad` | Docker attestation |

## Third-party services: their own products, linked with "Ships with"

| App | sbomify product | Image (as pinned by self-hosted) |
|-----|-----------------|----------------------------------|
| `kafka-confluent` | Apache Kafka (Confluent) | `confluentinc/cp-kafka` |
| `clickhouse` | ClickHouse | `clickhouse/clickhouse-server` |
| `postgres-18` | PostgreSQL (component "PostgreSQL 18") | `postgres:18.x-trixie` |
| `pgbouncer` | PgBouncer | `edoburu/pgbouncer` |
| `valkey` | Valkey | `valkey/valkey:*-alpine` |
| `memcached` | Memcached (shared with the library's own app) | `memcached` |
| `seaweedfs` | SeaweedFS | `chrislusf/seaweedfs:*_large_disk` |
| `nginx-official` | Nginx | `nginx:*-alpine` |
| `egos-smtp` | Exim SMTP Relay (egos-tech) | `registry.gitlab.com/egos-tech/smtp` (untagged, "latest") |

The Sentry release links one release of each of these products, so its aggregate SBOM covers the whole stack.

## Bumping Sentry

1. Read `.env` (Sentry images) and `docker-compose.yml` (everything else) at the new
   [self-hosted tag](https://github.com/getsentry/self-hosted/releases). ClickHouse's version is the `BASE_IMAGE`
   build arg.
2. Set `version` in every `sentry*` app, and `version`/`tag` in each third-party app whose pin changed.
3. Merge. Each changed app's workflow uploads its SBOM and tags it into its product release.
4. Link the new Sentry release to the dependency releases ("Ships with", or `POST /api/v1/releases/{id}/links`).
   This is a workspace-level change, so it is done in sbomify rather than by the component-scoped OIDC tokens CI uses.
