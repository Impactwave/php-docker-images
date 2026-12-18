# PHP-FPM + Apache Docker images

Docker base images with PHP-FPM, Apache, and a set of commonly used PHP extensions, for every PHP version that is still supported upstream. A scheduled GitHub Actions workflow keeps them up to date: when php.net releases a new PHP version, the matching image is rebuilt, tested, and published to Docker Hub automatically.

The images are published as [`impactwave/php-fpm-apache-with-extensions`](https://hub.docker.com/r/impactwave/php-fpm-apache-with-extensions/tags).

Impactwave uses these images as the base for some of its web applications, but they are released openly under the MIT license: anyone is welcome to use them.

## Contents

Each image is built from the official [`php:<version>-fpm`](https://hub.docker.com/_/php) image (Debian based) and adds:

- **Apache** with `mpm_event` (instead of `mpm_prefork`) and the `proxy`, `proxy_fcgi`, `http2`, `ssl`, `rewrite`, and `headers` modules enabled, ready to forward PHP requests to PHP-FPM over FastCGI.
- **PHP extensions**: `apcu`, `bcmath`, `exif`, `gd`, `intl`, `mbstring`, `memcached`, `opcache`, `pcntl`, `pdo_mysql`, `pdo_pgsql`, `redis`, `soap`, `sockets`, `xsl`, and `zip`, installed with [install-php-extensions](https://github.com/mlocati/install-php-extensions), which is also left in the image so that derived images can add more. See [Extensions on new PHP versions](#extensions-on-new-php-versions) for an exception.
- **Tools**: `git`, `curl`, `zip`, and `unzip`. Git is configured to trust `/var/www/html`.

The image is flattened into a single layer, which keeps it compact. Flattening drops the runtime settings of the official image, so the image declares the useful ones again:

- the `PHP_INI_DIR` (`/usr/local/etc/php`) and `PHP_VERSION` (for example `8.4.29`) environment variables;
- the `docker-php-entrypoint` entrypoint, which runs the given command, prefixing it with `php-fpm` when it starts with an option (so `docker run <image> -t` tests the PHP-FPM configuration);
- the `php-fpm` default command, and ports 80 and 443.

The other environment variables of the official image (such as `PHPIZE_DEPS` and `PHP_SHA256`) are used only to build PHP itself and are not declared. Unlike the official image, the stop signal is the Docker default (`SIGTERM`), not `SIGQUIT`: derived images inherit the stop signal, and it would also be sent to processes other than PHP-FPM, such as a process supervisor, running as their main process. Apache is installed but not started; derived images decide how to run both processes (for example with a process supervisor, or with Apache and PHP-FPM in separate containers).

Images are built for `linux/amd64` and `linux/arm64`.

### Extensions on new PHP versions

Some extensions (typically those distributed through PECL, such as `apcu`, `memcached`, and `redis`) publish a release that supports a new PHP minor version some time after PHP itself. Until then, the images for that PHP version are published without those extensions, and the `com.impactwave.php.missing-extensions` label lists them:

```sh
docker buildx imagetools inspect impactwave/php-fpm-apache-with-extensions:8.6 --format '{{json .Image}}' \
  | jq -r '[.. | objects | select(has("config")) | .config.Labels["com.impactwave.php.missing-extensions"]?] | first'
```

The image is rebuilt and republished automatically, under the same tags, as soon as install-php-extensions supports any of the missing extensions. An extension is skipped only when install-php-extensions reports that it does not support that PHP version; any other installation error fails the build.

## Tags

| Tag | Example | Content |
| --- | --- | --- |
| `<major>.<minor>` | `8.4` | The latest release of that PHP minor version. It moves to each new release. |
| `<major>.<minor>.<patch>` | `8.4.29` | A specific PHP release, for when you need a reproducible base. |

Use the minor version tag to receive PHP fixes whenever you rebuild your image:

```dockerfile
FROM impactwave/php-fpm-apache-with-extensions:8.4
```

Images for PHP versions that have reached end of life (for example `7.4`) remain available on Docker Hub but are no longer updated. Published images are never deleted, because existing products may still depend on them.

## How the automation works

The [Build PHP images](.github/workflows/build.yml) workflow runs every day at 07:00 and at 15:00 Lisbon time.

```mermaid
flowchart TD
    A[Scheduled run] --> B[Read the active PHP releases from php.net]
    B --> C{For each active minor version: is the image for its latest release already on Docker Hub?}
    C -- yes --> D[Nothing to do]
    C -- no --> E{Is the official php image for that release available?}
    E -- no --> F[Pending: retried on the next run]
    E -- yes --> G[Build natively on amd64 and arm64 runners]
    G --> H[Smoke test each architecture]
    H --> I[Publish the multi-architecture image as major.minor.patch and major.minor]
    I --> J[Email notification with the new images]
```

In detail:

1. [`scripts/check-releases.sh`](scripts/check-releases.sh) reads <https://www.php.net/releases/active.php>, which lists the latest release of every supported PHP minor version. A new minor version (for example 8.6) is picked up in the same way as a new patch release, so no configuration change is needed when PHP branches are added or retired.
2. A release needs an image when the tag with its exact version (for example `8.4.29`) is not on Docker Hub yet. Docker Hub is the only state; the repository does not record what was built.
3. The official Docker image of a release is usually published a few hours after php.net announces it. Until it is available, the release is reported as pending and the next scheduled run tries again.
4. A published image that lacks some extensions (see [Extensions on new PHP versions](#extensions-on-new-php-versions)) is rebuilt when install-php-extensions supports at least one of them.
5. Each image is built without cache from previous runs, so it also picks up the latest Debian security updates, and tested with [`scripts/smoke-test.sh`](scripts/smoke-test.sh) before anything is published. The tags are updated only when the builds for both architectures have succeeded; a failed build leaves the previously published image untouched and does not hold back the other versions.
6. An email lists the published images (with the extensions any of them lacks), any failed builds, and any pending releases. A failure of the workflow itself is also reported by email.

The workflow also keeps itself enabled: GitHub disables scheduled workflows in repositories without activity for 60 days, and each scheduled run resets that timer.

### Running the workflow manually

Run **Build PHP images** from the repository's Actions tab, or with the GitHub CLI:

```sh
# Build whatever is missing, exactly as a scheduled run does
gh workflow run build.yml

# Rebuild specific versions even though they are up to date (for example, after changing the Dockerfile)
gh workflow run build.yml -f only="8.3 8.4" -f force=true

# Build and test every active version without publishing anything or sending email
gh workflow run build.yml -f force=true -f publish=false
```

### Configuration

The workflow needs these repository settings (**Settings → Secrets and variables → Actions**):

| Name | Kind | Purpose |
| --- | --- | --- |
| `DOCKERHUB_USERNAME` | Secret | Docker Hub account that publishes the images. |
| `DOCKERHUB_TOKEN` | Secret | A Docker Hub personal access token with **Read & Write** scope. Do not grant **Delete**: the workflow never needs it. |
| `SMTP_SERVER` | Secret | SMTP server for the notification email. |
| `SMTP_PORT` | Secret | SMTP port. Optional; defaults to 587 (STARTTLS). Port 465 uses implicit TLS. |
| `SMTP_USERNAME` | Secret | SMTP user name. |
| `SMTP_PASSWORD` | Secret | SMTP password. |
| `NOTIFY_EMAIL` | Variable | Recipients of the notification email (comma-separated). |
| `MAIL_FROM` | Variable | Sender address. Required when `SMTP_USERNAME` is not an email address the server can send as; defaults to `SMTP_USERNAME`. |
| `DOCKERHUB_IMAGE` | Variable | Image to publish. Optional; defaults to `impactwave/php-fpm-apache-with-extensions`. Useful for forks. |

To check the email settings and see the format of the notification, run the **Send test email** workflow, which sends a sample with made-up data (`gh workflow run test-email.yml`). Changes to variables and secrets apply only to workflow runs started (or jobs re-run) after the change.

## Building locally

Requirements: Docker with Buildx, `curl`, and `jq`.

```sh
# Build PHP 8.4.29 for the local platform and test it
scripts/build.sh -l -v 8.4.29
scripts/smoke-test.sh php-fpm-apache-with-extensions:8.4.29 8.4.29

# Show what the scheduled workflow would build now
scripts/check-releases.sh impactwave/php-fpm-apache-with-extensions

# List the published tags
scripts/list-images.sh
```

`scripts/build.sh -u <namespace> -v <version>` also builds both architectures and publishes them directly, for use when the CI is unavailable. Run `scripts/build.sh -h` for all options.

[`Dockerfile.alpine`](Dockerfile.alpine) is an experimental Alpine-based variant (`scripts/build.sh -a`). It is not built by the workflow and no images of it are published.

## Changing the image

When you add or remove an extension in the [`Dockerfile`](Dockerfile), update the list in [`scripts/smoke-test.sh`](scripts/smoke-test.sh) too. Then run the workflow manually with `force` enabled to publish the change for every active version; otherwise it only reaches each version with its next PHP release.

## License

The contents of this repository (the Dockerfiles, scripts, and workflows) are released under the [MIT license](LICENSE).

The MIT license does not cover the software included in the images. Like all Docker images, they contain software under various other licenses: PHP (the PHP License), the Debian base system (GPL, LGPL, BSD, and others), Apache HTTP Server (Apache License 2.0), the PHP extensions and their libraries, and their direct and indirect dependencies. As with any image, it is the user's responsibility to ensure that their use of it complies with the licenses of all the software it contains.
