#!/bin/bash
# Fix docker socket permissions if mounted
if [ -S /var/run/docker.sock ]; then
    chmod 666 /var/run/docker.sock
fi
exec gosu jenkins "$@"
