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
ADD --chmod=0755 https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/

# Install PHP extensions (each in separate layer for better caching)
RUN install-php-extensions apcu
RUN install-php-extensions bcmath
RUN install-php-extensions exif
RUN install-php-extensions gd
RUN install-php-extensions intl
RUN install-php-extensions mbstring
RUN install-php-extensions memcached
RUN install-php-extensions opcache
RUN install-php-extensions pdo_mysql
RUN install-php-extensions pdo_pgsql
RUN install-php-extensions pcntl
RUN install-php-extensions redis
RUN install-php-extensions soap
RUN install-php-extensions xsl
RUN install-php-extensions zip
RUN install-php-extensions sockets

# Set git to trust the working directory
RUN git config --global --add safe.directory /var/www/html

# Final stage - single layer with all contents
FROM scratch
COPY --from=builder / /
EXPOSE 80/tcp
EXPOSE 443/tcp
WORKDIR /var/www/html

# Note: the default entrypoint script is at /usr/local/bin/docker-php-entrypoint
# The default CMD is "[php-fpm]" which is at /usr/local/sbin/php-fpm
CMD ["php-fpm"]
