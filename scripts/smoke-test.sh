#!/usr/bin/env bash
#
# Checks that a built image works: the expected PHP version, the bundled extensions, a valid PHP-FPM configuration
# and a working Apache.
#
# An extension may be absent only if install-php-extensions reports that it does not support this PHP version yet
# (see the Dockerfile); any other missing extension fails the test.
#
# Usage: smoke-test.sh <image> [<expected PHP version, e.g. 8.4 or 8.4.29>]
#
# If the MISSING_EXTENSIONS_FILE environment variable is set, the comma-separated list of the extensions that are
# absent because they are not supported yet is written to that file (empty if there are none).

set -euo pipefail

IMAGE="${1:?Usage: $(basename "$0") <image> [<expected PHP version>]}"
EXPECTED_VERSION="${2:-}"

# Keep in sync with the install-php-extensions lines of the Dockerfile.
# Format: <name for install-php-extensions>[:<module name reported by php -m, if different>]
EXTENSIONS=(apcu bcmath exif gd intl mbstring memcached "opcache:Zend OPcache" pdo_mysql pdo_pgsql pcntl redis soap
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
missing=()
for entry in "${EXTENSIONS[@]}"; do
  name="${entry%%:*}"
  module="${entry#*:}"
  grep -qxF "$module" <<<"$modules" && continue
  # Exit code 0 means install-php-extensions supports the extension on this PHP version, so it should have been
  # installed. The "not supported" message is required, so that a network error is not mistaken for it.
  if output=$(run install-php-extensions --show-options "$name" 2>&1); then
    fail "extension '$name' is not loaded"
  fi
  grep -q "is not supported on PHP" <<<"$output" || fail "extension '$name' is not loaded: $output"
  echo "Extension '$name' is not available for PHP $version yet"
  missing+=("$name")
done
echo "Extensions: $((${#EXTENSIONS[@]} - ${#missing[@]})) of ${#EXTENSIONS[@]} present"
if [ -n "${MISSING_EXTENSIONS_FILE:-}" ]; then
  (IFS=,; echo "${missing[*]}") >"$MISSING_EXTENSIONS_FILE"
fi

# Runtime settings re-declared after flattening (see the final stage of the Dockerfile).
# shellcheck disable=SC2016 # expanded inside the container
env_values=$(run sh -c 'echo "$PHP_INI_DIR $PHP_VERSION"')
[ "$env_values" = "/usr/local/etc/php $version" ] ||
  fail "expected PHP_INI_DIR=/usr/local/etc/php and PHP_VERSION=$version, got '$env_values'"
echo "Environment: PHP_INI_DIR and PHP_VERSION set"

# Passing only an option checks both the entrypoint (which prefixes php-fpm) and the PHP-FPM configuration.
fpm_test=$(run -t 2>&1) || true
echo "$fpm_test"
grep -q "test is successful" <<<"$fpm_test" || fail "php-fpm configuration test failed (or the entrypoint is missing)"

run apache2 -v || fail "apache2 is not working"
for module in mpm_event proxy_fcgi http2 ssl rewrite headers; do
  run test -e "/etc/apache2/mods-enabled/$module.load" || fail "Apache module '$module' is not enabled"
done
echo "Apache: required modules enabled"

echo "OK: $IMAGE"
