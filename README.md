# Webhook docker image

[![Docker Image Size (latest by date)](https://img.shields.io/docker/image-size/j33r/webhook?style=flat-square)](https://hub.docker.com/r/j33r/webhook)
![GitHub Workflow Status (branch)](https://img.shields.io/github/actions/workflow/status/jee-r/docker-webhook/deploy.yaml?branch=main&style=flat-square)
[![Docker Pulls](https://img.shields.io/docker/pulls/j33r/webhook?style=flat-square)](https://hub.docker.com/r/j33r/webhook)
[![DockerHub](https://img.shields.io/badge/Dockerhub-j33r/webhook-%232496ED?logo=docker&style=flat-square)](https://hub.docker.com/r/j33r/webhook)
[![ghcr.io](https://img.shields.io/badge/ghcr%2Eio-jee%2D-r/webhook-%232496ED?logo=github&style=flat-square)](https://ghcr.io/jee-r/webhook)

A docker image for [webhook](https://github.com/adnanh/webhook), compiled with Go from the source of a pinned release, on [Alpine Linux](https://alpinelinux.org).

**Multi-architecture support:** `linux/amd64`, `linux/arm64`, `linux/arm/v7`

**Available tags:**
- `latest` - Latest build of the `main` branch
- `<major>`, `<major>.<minor>`, `<major>.<minor>.<patch>` - webhook versions (e.g., `2`, `2.8`, `2.8.3`)
- `<commit-sha>` - Specific commit

A base image update rebuilds the image and publishes these tags again: pin the digest as well (`2.8.3@sha256:…`) if you need the exact same image.

## What is webhook

From [adnanh/webhook](https://github.com/adnanh/webhook):

> webhook is a lightweight configurable tool written in Go, that allows you to easily create HTTP endpoints (hooks) on your server, which you can use to execute configured commands.
>
> webhook is distributed under the MIT license.

## How to use this image

The image ships no hooks: write a `hooks.yaml` first, see [Hooks](#hooks).

I recommend [Podman](https://podman.io), ideally in [rootless mode](https://docs.podman.io/en/latest/markdown/podman.1.html#rootless-mode): the containers then run without any root process on the host. The commands below work the same with Docker.

### With Podman / Docker

```bash
podman run \
    --detach \
    --name webhook \
    --user $(id -u):$(id -g) \
    --volume ./hooks.yaml:/etc/webhook/hooks.yaml:ro \
    --env TZ=Europe/Paris \
    --publish 9000:9000 \
    ghcr.io/jee-r/webhook:2.8
```

**Notes:**
- No user is created in the image: `--user` accepts any uid and gid. The hooks run as this user, give it access to what they need.
- Replace `podman` with `docker` if you use Docker.
- The hooks are served on `http://<host>:9000/hooks/<id>`.

### With Compose

```yaml
services:
  webhook:
    image: ghcr.io/jee-r/webhook:2.8
    container_name: webhook
    restart: unless-stopped
    user: "1000:1000"
    volumes:
      - ./hooks.yaml:/etc/webhook/hooks.yaml:ro
    environment:
      - TZ=Europe/Paris
    ports:
      - 9000:9000
```

`2.8` follows the latest 2.8.x release. Use `2.8.3` to stay on one release.

## Hooks

Mount the hooks file on `/etc/webhook/hooks.yaml`, read by the default command `-hooks /etc/webhook/hooks.yaml -verbose`. The format is described in the [webhook documentation](https://github.com/adnanh/webhook/blob/master/docs/Hook-Definition.md). A minimal hook, protected by a secret header:

```yaml
- id: deploy
  execute-command: /scripts/deploy.sh
  command-working-directory: /tmp
  trigger-rule:
    match:
      type: value
      value: '{{ getenv "DEPLOY_SECRET" }}'
      parameter:
        source: header
        name: X-Secret
```

Mount the scripts the hooks run as well (`./scripts:/scripts:ro` here). Alpine's busybox provides the usual tools for hook scripts (`sh`, `grep`, `find`, `flock`, `wget`...), and `ca-certificates` and `tzdata` are installed.

### Secrets from the environment

`{{ getenv "NAME" }}` needs `-template`: replace the default command to add it.

```yaml
    environment:
      - DEPLOY_SECRET=change-me
    command: -hooks /etc/webhook/hooks.yaml -template -verbose
```

With `-template`, the whole file is a template, comments included.

## Healthcheck

The image checks every minute that webhook answers on `http://127.0.0.1:9000/`. webhook answers `OK` there as soon as it listens, even when no hook loaded: the healthcheck tells that the server is up, not that the hooks are valid. With `-verbose`, webhook keeps running when the hooks file fails to load: check the logs after a change, or call one of your hooks in a healthcheck of your own.

Set `HEALTHCHECK_URL` when webhook does not listen on `http://127.0.0.1:9000/`, for example with `-port 8080`, `-ip` or `-secure`:

```yaml
    environment:
      - HEALTHCHECK_URL=http://127.0.0.1:8080/
```

Podman keeps the healthcheck only in images of the Docker format: the published images have it, but build with `--format docker` to keep it in a local build.

## Environment variables

- `TZ`: timezone of the container (default: UTC). See the full list on [Wikipedia](https://en.wikipedia.org/wiki/List_of_tz_database_time_zones). Mounting `/etc/localtime:/etc/localtime:ro` from the host works too.
- `HEALTHCHECK_URL`: URL called by the healthcheck (default: `http://127.0.0.1:9000/`).

## Logs

```bash
podman logs webhook
# or
docker logs webhook
```

Without `-verbose`, webhook logs nothing, not even the output of the hooks. With it, every request is logged, the healthcheck included.

## Building

webhook is compiled from the source of the release `WEBHOOK_VERSION` in the `Dockerfile`. The source and its dependencies come from the Go module proxy and are checked against the Go checksum database (sum.golang.org). Go cross-compiles every platform, no emulation is needed for the build.

The base images (`golang`, `alpine`) are pinned by digest. Renovate updates them, and the pull request is merged automatically once the test build passes. A new webhook release gets a pull request to review, since it changes the image tags.

### Build and test

```sh
docker build --network host -t webhook:test .
sh .github/tests/test.sh webhook:test 2.8.3
```

The test checks the version, that the test hook only runs with its secret, that it runs as an arbitrary uid, and the healthcheck. Every platform is tested before it is published, arm under QEMU.

- `CONTAINER_ENGINE=podman` runs the test with Podman. Build with `podman build --format docker`, otherwise the image has no healthcheck and the test fails.
- `PLATFORM=linux/arm/v7`, with `--platform linux/arm/v7` on the build, tests another platform.
