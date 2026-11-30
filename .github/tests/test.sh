#!/bin/sh
# Start the image with a test hook and check that it only runs with the
# secret, and that it runs its command with the payload as argument.
#
# Usage: test.sh <image> <webhook_version>
# Env:   CONTAINER_ENGINE (default: docker), TIMEOUT seconds (default: 30),
#        PLATFORM (e.g. linux/arm/v7, run under QEMU; default: the image's)
set -eu

image="${1:?usage: test.sh <image> <webhook_version>}"
version="${2:?usage: test.sh <image> <webhook_version>}"
engine="${CONTAINER_ENGINE:-docker}"
timeout="${TIMEOUT:-30}"
hooks="$(cd "$(dirname "$0")" && pwd)/test-hooks.yaml"
name="webhook-test-$$"
url=http://127.0.0.1:9000/hooks/test
uid=12345
# Unquoted below: a platform name has no spaces.
platform_opt="${PLATFORM:+--platform=${PLATFORM}}"

cleanup() {
    "${engine}" rm -f "${name}" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

fail() {
    echo "ERROR: $*" >&2
    "${engine}" logs "${name}" >&2 || true
    exit 1
}

# Busybox wget inside the container: no published port needed.
post() {
    "${engine}" exec "${name}" wget -qO- --header 'Content-Type: application/json' "$@" "${url}" 2>&1 || true
}

got="$("${engine}" run --rm ${platform_opt} "${image}" -version)"
[ "${got}" = "webhook version ${version}" ] || fail "version: ${got}"

# Any uid must work: the image creates no user.
"${engine}" run -d ${platform_opt} --name "${name}" --user "${uid}:${uid}" -e TEST_SECRET=s3cret \
    -v "${hooks}:/etc/webhook/hooks.yaml:ro,z" \
    "${image}" -hooks /etc/webhook/hooks.yaml -template -verbose >/dev/null

elapsed=0
until "${engine}" logs "${name}" 2>&1 | grep -q 'serving hooks'; do
    elapsed=$((elapsed + 1))
    [ "${elapsed}" -lt "${timeout}" ] || fail "webhook did not start within ${timeout}s"
    sleep 1
done
"${engine}" logs "${name}" 2>&1 | grep -q 'loaded: test' || fail "hook not loaded"

got="$(post --header 'X-Secret: wrong' --post-data '{"value": "nope"}')"
[ "${got}" = "Hook rules were not satisfied." ] || fail "wrong secret: ${got}"

got="$(post --header 'X-Secret: s3cret' --post-data '{"value": "hello"}')"
[ "${got}" = "ran hello as ${uid}" ] || fail "with secret: ${got}"

# Run the HEALTHCHECK of the image itself. Podman drops it from OCI images:
# build with --format docker.
check="$("${engine}" image inspect --format '{{if .Config.Healthcheck}}{{index .Config.Healthcheck.Test 1}}{{end}}' "${image}")"
[ -n "${check}" ] || fail "no HEALTHCHECK in the image (Podman: build with --format docker)"
"${engine}" exec "${name}" sh -c "${check}" || fail "healthcheck: ${check}"

echo "webhook ${version}: OK"
