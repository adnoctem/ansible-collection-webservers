#!/bin/sh
# Copyright Ad Noctem Collective
# SPDX-License-Identifier: MIT
#
# Installed by the adnoctem.webservers.nginx role. Checks one file of
# /etc/nginx/conf.d/ on its own, before the role puts it in place, by
# loading it into an otherwise empty configuration.
#
# Usage: ansible-nginx-check-site <file>
set -eu

if [ "$#" -ne 1 ] || [ ! -r "$1" ]; then
  echo "Usage: ${0##*/} <file>" >&2
  exit 2
fi

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT

cat >"$dir/nginx.conf" <<CONF
pid $dir/nginx.pid;
error_log stderr;
events {}
http {
    include /etc/nginx/mime.types;
    map \$http_upgrade \$connection_upgrade {
        default upgrade;
        '' close;
    }
    include $1;
}
CONF

nginx -t -q -c "$dir/nginx.conf"
