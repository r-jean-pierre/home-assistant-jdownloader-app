#!/usr/bin/env bash

set -euo pipefail

usage() {
    printf 'Usage: %s --check|--write [DOCKERFILE]\n' "$0" >&2
}

fail() {
    printf 'ERROR: %s\n' "$1" >&2
    exit 1
}

if (( $# < 1 || $# > 2 )); then
    usage
    exit 2
fi

mode=$1
case "$mode" in
    --check|--write) ;;
    *)
        usage
        exit 2
        ;;
esac

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
dockerfile=${2:-"$script_dir/../jdownloader/Dockerfile"}
if [[ ! -f $dockerfile || ! -r $dockerfile ]]; then
    fail "Dockerfile is missing or unreadable: $dockerfile"
fi
if LC_ALL=C grep -q "$(printf '\r')" "$dockerfile"; then
    fail "Dockerfile must use LF line endings: $dockerfile"
fi
last_line=
while IFS= read -r last_line; do
    :
done < "$dockerfile"
if [[ -n $last_line ]]; then
    fail "Dockerfile must end with an LF newline: $dockerfile"
fi

from_count=0
from_line=0
line_number=0
reference=
while IFS= read -r line || [[ -n $line ]]; do
    ((line_number += 1))
    if [[ $line =~ ^[[:space:]]*[Ff][Rr][Oo][Mm][[:space:]]+([^[:space:]]+)(.*)$ ]]; then
        ((from_count += 1))
        from_line=$line_number
        reference=${BASH_REMATCH[1]}
        suffix=${BASH_REMATCH[2]}
        if [[ -n ${suffix//[[:space:]]/} && ! $suffix =~ ^[[:space:]]+[Aa][Ss][[:space:]]+[A-Za-z0-9_.-]+[[:space:]]*$ ]]; then
            fail 'FROM must contain one image reference and an optional AS stage name.'
        fi
    fi
done < "$dockerfile"

if (( from_count != 1 )); then
    fail "Expected exactly one FROM instruction; found $from_count."
fi

if [[ ! $reference =~ ^ghcr\.io/jlesage/jdownloader-2:([A-Za-z0-9_][A-Za-z0-9_.-]{0,127})@(sha256:[a-f0-9]{64})$ ]]; then
    fail 'FROM must use ghcr.io/jlesage/jdownloader-2 with a valid tag and sha256 digest.'
fi
upstream_version=${BASH_REMATCH[1]}
upstream_digest=${BASH_REMATCH[2]}
upstream_image="ghcr.io/jlesage/jdownloader-2:$upstream_version"

image_count=0
digest_count=0
line_number=0
arg_continuation=0
while IFS= read -r line || [[ -n $line ]]; do
    ((line_number += 1))
    trimmed_line=${line%"${line##*[![:space:]]}"}
    if (( arg_continuation )); then
        if [[ $line =~ (^|[[:space:]])(UPSTREAM_IMAGE|UPSTREAM_DIGEST)(=|[[:space:]]|$) ]]; then
            fail "Ambiguous continued ARG instruction involving ${BASH_REMATCH[2]}. Declare it on its own instruction."
        fi
        if [[ $trimmed_line != *\\ ]]; then
            arg_continuation=0
        fi
        continue
    fi
    if [[ $line =~ ^[[:space:]]*[Aa][Rr][Gg][[:space:]]+(.*)$ ]]; then
        arg_payload=${BASH_REMATCH[1]}
        if [[ $arg_payload =~ (^|[[:space:]])(UPSTREAM_IMAGE|UPSTREAM_DIGEST)(=|[[:space:]]|$) ]]; then
            target_name=${BASH_REMATCH[2]}
            if [[ $trimmed_line == *\\ ]]; then
                fail "ARG $target_name must not use a line continuation."
            fi
            if [[ ! $arg_payload =~ ^(UPSTREAM_IMAGE|UPSTREAM_DIGEST)([[:space:]]*=[^[:space:]]*)?[[:space:]]*$ ]]; then
                fail "Ambiguous ARG instruction involving $target_name. Declare it on its own instruction."
            fi
            target_name=${BASH_REMATCH[1]}
            if (( line_number < from_line )); then
                fail "ARG $target_name must be declared after FROM."
            fi
            case "$target_name" in
                UPSTREAM_IMAGE) ((image_count += 1)) ;;
                UPSTREAM_DIGEST) ((digest_count += 1)) ;;
            esac
        elif [[ $trimmed_line == *\\ ]]; then
            arg_continuation=1
        fi
    fi
done < "$dockerfile"

if (( image_count != 1 )); then
    fail "Expected exactly one ARG UPSTREAM_IMAGE declaration; found $image_count."
fi
if (( digest_count != 1 )); then
    fail "Expected exactly one ARG UPSTREAM_DIGEST declaration; found $digest_count."
fi

image_matches=0
digest_matches=0
while IFS= read -r line || [[ -n $line ]]; do
    if [[ $line =~ ^[[:space:]]*[Aa][Rr][Gg][[:space:]]+UPSTREAM_IMAGE=([^[:space:]]+)[[:space:]]*$ ]] &&
       [[ ${BASH_REMATCH[1]} == "$upstream_image" ]]; then
        ((image_matches += 1))
    elif [[ $line =~ ^[[:space:]]*[Aa][Rr][Gg][[:space:]]+UPSTREAM_DIGEST=([^[:space:]]+)[[:space:]]*$ ]] &&
         [[ ${BASH_REMATCH[1]} == "$upstream_digest" ]]; then
        ((digest_matches += 1))
    fi
done < "$dockerfile"

if (( image_matches == 1 && digest_matches == 1 )); then
    printf 'Upstream metadata matches FROM in %s.\n' "$dockerfile"
    exit 0
fi

if [[ $mode == --check ]]; then
    printf 'ERROR: UPSTREAM_IMAGE and UPSTREAM_DIGEST must match FROM in %s.\n' "$dockerfile" >&2
    printf 'Run: bash scripts/sync-upstream-metadata.sh --write %q\n' "$dockerfile" >&2
    exit 1
fi

tmp=$(mktemp "${dockerfile}.tmp.XXXXXX") || fail 'Could not create a temporary file beside the Dockerfile.'
output=$(mktemp "${dockerfile}.output.XXXXXX") || {
    rm -f -- "$tmp"
    fail 'Could not create a temporary output file beside the Dockerfile.'
}
cleanup() {
    rm -f -- "$tmp" "$output"
}
trap cleanup EXIT

cp -p -- "$dockerfile" "$tmp" || fail 'Could not preserve Dockerfile metadata in the temporary file.'
awk -v image="$upstream_image" -v digest="$upstream_digest" '
    /^[[:space:]]*[Aa][Rr][Gg][[:space:]]+UPSTREAM_IMAGE([[:space:]]*=[^[:space:]]*)?[[:space:]]*$/ {
        match($0, /^[[:space:]]*[Aa][Rr][Gg][[:space:]]+/)
        print substr($0, 1, RLENGTH) "UPSTREAM_IMAGE=" image
        next
    }
    /^[[:space:]]*[Aa][Rr][Gg][[:space:]]+UPSTREAM_DIGEST([[:space:]]*=[^[:space:]]*)?[[:space:]]*$/ {
        match($0, /^[[:space:]]*[Aa][Rr][Gg][[:space:]]+/)
        print substr($0, 1, RLENGTH) "UPSTREAM_DIGEST=" digest
        next
    }
    { print }
' "$dockerfile" > "$output" || fail 'Could not synchronize upstream metadata.'
cat "$output" > "$tmp" || fail 'Could not write the synchronized Dockerfile.'
mv -f -- "$tmp" "$dockerfile" || fail 'Could not atomically replace the Dockerfile.'
printf 'Synchronized upstream metadata in %s.\n' "$dockerfile"
