#!/usr/bin/env bash
#
# Checks that a built image works: the expected PHP version, all bundled extensions, a valid PHP-FPM
# configuration and a working Apache binary.
#
# Usage: smoke-test.sh <image> [<expected PHP version, e.g. 8.4 or 8.4.29>]

set -euo pipefail

IMAGE="${1:?Usage: $(basename "$0") <image> [<expected PHP version>]}"
EXPECTED_VERSION="${2:-}"

# Keep in sync with the install-php-extensions lines of the Dockerfile (names as reported by `php -m`).
EXTENSIONS=(apcu bcmath exif gd intl mbstring memcached "Zend OPcache" pdo_mysql pdo_pgsql pcntl redis soap
  xsl zip sockets)

run() { docker run --rm "$IMAGE" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

version=$(run php -r 'echo PHP_VERSION;')
echo "PHP version: $version"
if [ -n "$EXPECTED_VERSION" ]; then
  case "$version" in
    "$EXPECTED_VERSION" | "$EXPECTED_VERSION".*) ;;
    *) fail "expected PHP $EXPECTED_VERSION, got $version" ;;
  esac
fi

modules=$(run php -m)
for extension in "${EXTENSIONS[@]}"; do
  grep -qxF "$extension" <<<"$modules" || fail "extension '$extension' is not loaded"
done
echo "Extensions: all ${#EXTENSIONS[@]} present"

fpm_test=$(run php-fpm -t 2>&1) || true
echo "$fpm_test"
grep -q "test is successful" <<<"$fpm_test" || fail "php-fpm configuration test failed"

run apache2 -v || fail "apache2 is not working"
for module in mpm_event proxy_fcgi http2 ssl rewrite headers; do
  run test -e "/etc/apache2/mods-enabled/$module.load" || fail "Apache module '$module' is not enabled"
done
echo "Apache: required modules enabled"

echo "OK: $IMAGE"
