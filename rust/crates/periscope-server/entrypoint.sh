#!/bin/sh
# Starts Periscope Server as its own user, never root. Started as root (the
# default), it first gives the data folder to that user, so a folder from
# the host works as well as a volume; PUID and PGID pick the user (1000).
# Started as a user already (compose's `user:`), it runs as that user.
set -eu
data="${PERISCOPE_DATA:-/data}"
if [ "$(id -u)" = 0 ]; then
  uid="${PUID:-1000}"
  gid="${PGID:-1000}"
  mkdir -p "$data"
  chown -R "$uid:$gid" "$data"
  exec setpriv --reuid="$uid" --regid="$gid" --clear-groups -- periscope-server "$@"
fi
exec periscope-server "$@"
