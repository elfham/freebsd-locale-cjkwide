#!/bin/sh
#
# usage: x11alias.sh add|remove FILE LANG...
#
# Add or remove the @cjkwide aliases in an Xlib locale.alias file.
# Only lines that this script writes are ever touched.

set -eu

usage() {
	echo 'usage: x11alias.sh add|remove FILE LANG...' >&2
	exit 2
}

[ $# -ge 3 ] || usage
action=$1
file=$2
shift 2
case $action in
add|remove) ;;
*) usage ;;
esac

if [ ! -f "$file" ]; then
	[ "$action" = add ] || exit 0
	echo "x11alias.sh: $file: not found" >&2
	exit 1
fi

tmp=$(mktemp -d -t x11alias)
trap 'rm -rf "$tmp"' EXIT

for lang; do
	printf '%s.UTF-8@cjkwide\t%s.UTF-8\n' "$lang" "$lang"
	printf '%s.UTF-8@cjkwide:\t%s.UTF-8\n' "$lang" "$lang"
done > "$tmp/aliases"

# Drop our lines first, so that adding twice is harmless.  awk also supplies
# a missing final newline.
LC_ALL=C awk 'NR == FNR { ours[$0]; next } !($0 in ours)' \
    "$tmp/aliases" "$file" > "$tmp/new"
if [ "$action" = add ]; then
	cat "$tmp/aliases" >> "$tmp/new"
fi

# Rewrite in place to keep the owner and mode.
cmp -s "$tmp/new" "$file" || cat "$tmp/new" > "$file"
