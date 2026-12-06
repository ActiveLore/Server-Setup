#!/usr/bin/env bash
# Restore an archive made by sub-export.sh. Only import your own archives:
# this runs as root and installs the Apache config and code inside.
#
# Usage: sudo ./sub-import.sh archive.tar.gz           files and virtual hosts
#        sudo ./sub-import.sh archive.tar.gz --https   certificates, after DNS points here
set -euo pipefail

AVAILABLE=/etc/apache2/sites-available
MODS=/etc/apache2/mods-enabled

[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
[[ $# -ge 1 && -f $1 ]] || { echo "Usage: sudo $0 archive.tar.gz [--https]" >&2; exit 1; }
mode=${2:-}
[[ -z $mode || $mode == --https ]] || { echo "Unknown option: $mode" >&2; exit 1; }

for cmd in apache2ctl a2ensite a2dissite a2enmod; do
    command -v "$cmd" >/dev/null || { echo "Missing $cmd: install apache2 first." >&2; exit 1; }
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tar -C "$work" -xzf "$1"

valid_name() { [[ $1 =~ ^[A-Za-z0-9._-]+$ ]]; }
valid_root() { [[ $1 =~ ^/var/www/[A-Za-z0-9._/-]+$ && $1 != *..* ]]; }

# ---------------------------------------------------------------- certificates
if [[ $mode == --https ]]; then
    for cmd in certbot dig ip; do
        command -v "$cmd" >/dev/null || { echo "Missing command: $cmd" >&2; exit 1; }
    done
    mine=$(ip -o addr show scope global | awk '{split($4,a,"/"); print a[1]}')

    # Read on fd 3 so Certbot can still ask you questions.
    while read -r name enabled https docroot <&3; do
        valid_name "$name" || continue
        [[ $https == 1 && -f $AVAILABLE/$name.conf ]] || continue

        mapfile -t hosts < <(awk 'tolower($1)=="servername" || tolower($1)=="serveralias" {for (i=2;i<=NF;i++) print $i}' \
            "$AVAILABLE/$name.conf" | grep -E '^[A-Za-z0-9.-]+$' | sort -u)
        [[ ${#hosts[@]} -gt 0 ]] || { echo "SKIP $name: no hostname"; continue; }

        args=(); ready=1
        for host in "${hosts[@]}"; do
            ips=$( { dig +short A "$host"; dig +short AAAA "$host"; } | grep -E '^[0-9.]+$|:' || true)
            [[ -n $ips ]] || ready=0
            for addr in $ips; do
                grep -qxF "$addr" <<< "$mine" || ready=0
            done
            args+=(-d "$host")
        done

        if [[ $ready == 0 ]]; then
            echo "WAIT $name: DNS does not (only) point to this server yet"; continue
        fi
        certbot --apache --redirect "${args[@]}" || echo "FAIL $name: certbot failed"
    done 3< "$work/manifest"
    exit 0
fi

# ----------------------------------------------------------- files and vhosts
mkdir "$work/files"
tar -C "$work/files" -xpf "$work/www.tar"
mkdir -p /var/www

# Parents sort before children, so nested folders stay complete.
while read -r rel; do
    target=/$rel
    valid_root "$target" || { echo "SKIP folder $target: not allowed"; continue; }
    if [[ -e $target ]]; then
        echo "KEEP $target: already exists, not overwritten"; continue
    fi
    mkdir -p "$(dirname "$target")"
    cp -a "$work/files/$rel" "$target"
done < "$work/docroots"

new=()
while read -r name enabled https docroot; do
    valid_name "$name" || { echo "SKIP bad name in manifest"; continue; }
    if [[ -e $AVAILABLE/$name.conf ]]; then
        echo "KEEP $name.conf: already exists, not overwritten"; continue
    fi
    # Remove Certbot's redirect: there is no certificate on this server yet.
    sed -E -e '/^[[:space:]]*RewriteCond %\{SERVER_NAME\} =/d' \
           -e '/^[[:space:]]*RewriteRule \^ https:\/\/%\{SERVER_NAME\}%\{REQUEST_URI\}/d' \
           "$work/sites/$name.conf" > "$AVAILABLE/$name.conf"
    chmod 644 "$AVAILABLE/$name.conf"

    if grep -qiE '^[[:space:]]*RewriteEngine' "$AVAILABLE/$name.conf"; then
        a2enmod -q rewrite
    fi
    if [[ $enabled == 1 ]]; then
        a2ensite -q "$name"
        new+=("$name")
    fi
    echo "OK   $name"
done < "$work/manifest"

if apache2ctl configtest; then
    systemctl reload apache2
else
    echo "Config test failed. Disabling the newly added sites." >&2
    for name in "${new[@]}"; do a2dissite -q "$name"; done
    echo "Check the missing modules below, fix, then enable with: sudo a2ensite NAME" >&2
    failed=1
fi

missing=$(while read -r mod; do [[ -e $MODS/$mod.load ]] || echo "$mod"; done < "$work/modules")
if [[ -n $missing ]]; then
    echo; echo "Modules that were on the old server but not here:"; echo "$missing"
fi

[[ -z ${failed:-} ]] || exit 1
echo
echo "Done. Point DNS to this server, then run: sudo $0 $1 --https"
