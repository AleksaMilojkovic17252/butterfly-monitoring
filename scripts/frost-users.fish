#!/usr/bin/env fish
# Set FROST-Server's two users now, without restarting the stack (T115). Safe to run again.
#
#   scripts/frost-users.fish
#
# A plain `up` already does this: the compose service `frost-users` runs infrastructure/frost/users.sh
# before nginx starts. Use this script after making the `frost` database anew under a running stack.
# After changing a name or password in .env, run `up -d` instead, so Django and the simulator get it too.
# See docs/setup/mqtt.md.

set -l root (path resolve (status dirname)/..)
cd $root; or exit 1

test -f .env; or begin
    echo "No .env found in $root" >&2
    exit 1
end

function dc
    docker compose --project-directory . \
        -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml $argv
end

# Compose reads .env itself.
dc up -d --wait frost; or exit 1
dc run --rm frost-users
