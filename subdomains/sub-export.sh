#!/usr/bin/env bash
# Pack all Apache sites and their files into one archive.
# Usage: sudo ./sub-export.sh [output.tar.gz]
set -euo pipefail
umask 077   # the archive may contain passwords in your code

AVAILABLE=/etc/apache2/sites-available
ENABLED=/etc/apache2/sites-enabled
MODS=/etc/apache2/mods-enabled
OUT=${1:-subdomains-$(date +%Y%m%d-%H%M).tar.gz}

[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/sites"
: > "$work/manifest"
: > "$work/docroots"

for conf in "$AVAILABLE"/*.conf; do
    [[ -f $conf ]] || continue
    name=$(basename "$conf" .conf)

    # Defaults are skipped; Certbot recreates the -le-ssl files.
    case $name in 000-default|default-ssl|*-le-ssl) continue ;; esac

    if [[ ! $name =~ ^[A-Za-z0-9._-]+$ ]]; then
        echo "SKIP $name: unusual characters in the name" >&2; continue
    fi
    if grep -qiE '^[[:space:]]*SSLCertificateFile' "$conf"; then
        echo "SKIP $name: contains its own SSL settings, move it by hand" >&2; continue
    fi

    docroot=$(awk 'tolower($1)=="documentroot" {gsub(/"/,"",$2); sub(/\/$/,"",$2); print $2; exit}' "$conf")
    if [[ -z $docroot ]]; then
        docroot=-
    elif [[ ! $docroot =~ ^/var/www/[A-Za-z0-9._/-]+$ || $docroot == *..* ]]; then
        echo "SKIP $name: DocumentRoot $docroot is not inside /var/www" >&2; continue
    elif [[ -d $docroot ]]; then
        echo "${docroot#/}" >> "$work/docroots"
    else
        echo "WARN $name: folder $docroot does not exist" >&2
    fi

    enabled=0; [[ -e $ENABLED/$name.conf ]] && enabled=1
    https=0;   [[ -e $ENABLED/$name-le-ssl.conf ]] && https=1

    cp "$conf" "$work/sites/"
    printf '%s %s %s %s\n' "$name" "$enabled" "$https" "$docroot" >> "$work/manifest"
    echo "OK   $name"
done

[[ -s $work/manifest ]] || { echo "No sites found." >&2; exit 1; }

sort -u -o "$work/docroots" "$work/docroots"
tar -C / -cpf "$work/www.tar" -T "$work/docroots"

find "$MODS" -name '*.load' -printf '%f\n' | sed 's/\.load$//' | sort > "$work/modules"

tar -C "$work" -czf "$OUT" manifest docroots modules sites www.tar
# Hand the archive to the user who ran sudo, so scp works.
[[ -n ${SUDO_USER:-} ]] && chown "$SUDO_USER" "$OUT"

echo
echo "Exported $(wc -l < "$work/manifest") site(s) to $OUT"
