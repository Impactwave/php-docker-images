# This image is based on PHP-FPM with Apache and includes essential PHP extensions

# Declare ARG before FROM for use in base image
ARG PHP_VERSION=8.2

# Builder stage - keeps all layers for caching
FROM php:${PHP_VERSION}-fpm AS builder
WORKDIR /var/www/html

# Install Apache and other essential tools
RUN apt-get update && apt-get install -y \
    apache2 \
    curl \
    zip \
    unzip \
    git \
    && a2dismod mpm_prefork \
    && a2enmod mpm_event proxy proxy_fcgi http2 ssl rewrite headers \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Install PHP extension installer
ADD --chmod=0755 https://github.com/mlocati/install-php-extensions/releases/latest/download/install-php-extensions /usr/local/bin/

# Install PHP extensions (each in separate layer for better caching).
# Extensions that the installer knows are not yet available for this PHP version (typically right after a new PHP
# minor version is released) are skipped instead of failing the build; any other installation error still fails it.
# The CI records the skipped extensions in the image's com.impactwave.php.missing-extensions label, and rebuilds the
# image once they become available. Keep this list in sync with scripts/smoke-test.sh.
RUN install-php-extensions --unsupported-extensions=skip apcu
RUN install-php-extensions --unsupported-extensions=skip bcmath
RUN install-php-extensions --unsupported-extensions=skip exif
RUN install-php-extensions --unsupported-extensions=skip gd
RUN install-php-extensions --unsupported-extensions=skip intl
RUN install-php-extensions --unsupported-extensions=skip mbstring
RUN install-php-extensions --unsupported-extensions=skip memcached
RUN install-php-extensions --unsupported-extensions=skip opcache
RUN install-php-extensions --unsupported-extensions=skip pdo_mysql
RUN install-php-extensions --unsupported-extensions=skip pdo_pgsql
RUN install-php-extensions --unsupported-extensions=skip pcntl
RUN install-php-extensions --unsupported-extensions=skip redis
RUN install-php-extensions --unsupported-extensions=skip soap
RUN install-php-extensions --unsupported-extensions=skip xsl
RUN install-php-extensions --unsupported-extensions=skip zip
RUN install-php-extensions --unsupported-extensions=skip sockets

# Set git to trust the working directory
RUN git config --global --add safe.directory /var/www/html

# Final stage - single layer with all contents
# Flattening drops the runtime settings of the official image, so the useful ones are declared again below.
# STOPSIGNAL SIGQUIT is deliberately not restored: derived images would inherit it, and processes other than php-fpm
# running as PID 1 in them (such as a supervisor) would receive SIGQUIT instead of SIGTERM on `docker stop`.
FROM scratch
# Pass an exact version (e.g. 8.4.29) for PHP_VERSION to be accurate; scripts/build.sh and the CI always do.
ARG PHP_VERSION
COPY --from=builder / /
ENV PHP_INI_DIR=/usr/local/etc/php \
    PHP_VERSION=${PHP_VERSION}
EXPOSE 80/tcp
EXPOSE 443/tcp
WORKDIR /var/www/html

# docker-php-entrypoint runs the given command, prefixing it with php-fpm when it starts with an option (e.g. -t).
ENTRYPOINT ["docker-php-entrypoint"]
CMD ["php-fpm"]
