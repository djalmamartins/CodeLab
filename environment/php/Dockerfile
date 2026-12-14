ARG PHP_VERSION=8.3
FROM php:${PHP_VERSION}-fpm-bookworm

ADD --chmod=0755 https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/

ENV DEBIAN_FRONTEND=noninteractive

RUN install-php-extensions pdo_mysql mysqli gd intl zip opcache bcmath exif @composer \
 && apt-get update \
 && apt-get install -y --no-install-recommends msmtp git unzip \
 && rm -rf /var/lib/apt/lists/*

COPY php.ini /usr/local/etc/php/conf.d/zz-codelab.ini
COPY msmtprc /etc/msmtprc
