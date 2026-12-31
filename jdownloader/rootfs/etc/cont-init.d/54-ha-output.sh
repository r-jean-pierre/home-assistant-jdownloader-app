#!/bin/sh

set -eu

download_dir=/output/jdownloader
options_file=/data/options.json
require_network_mount=false
if [ -e "$options_file" ] || [ -L "$options_file" ]; then
    if [ ! -f "$options_file" ] || [ ! -r "$options_file" ]; then
        printf 'ERROR: Cannot read App options at %s.\n' "$options_file" >&2
        exit 1
    fi
    if ! require_network_mount="$(jq -r -s '
        if length != 1 then
            error("expected exactly one JSON document")
        elif (.[0] | type) != "object" then
            error("root value must be an object")
        elif (.[0] | has("require_network_mount")) then
            if (.[0].require_network_mount | type) == "boolean" then
                .[0].require_network_mount
            else
                error("require_network_mount must be a boolean")
            end
        else
            false
        end
    ' "$options_file" 2>/dev/null)"; then
        printf 'ERROR: Invalid App options. Expected a JSON object with a boolean require_network_mount value.\n' >&2
        exit 1
    fi
fi

if [ "$require_network_mount" = false ]; then
    if ! mkdir -p "$download_dir"; then
        printf 'ERROR: Unable to create download directory at %s.\n' "$download_dir" >&2
        exit 1
    fi
elif [ ! -d "$download_dir" ]; then
    printf 'ERROR: Network storage requires a directory at %s. Check network storage in Home Assistant.\n' "$download_dir" >&2
    exit 1
fi

# statfs activates a Home Assistant automount and probes the filesystem.
if ! fs_type="$(stat -f -c '%t' "$download_dir")"; then
    printf 'ERROR: Cannot access %s. Check network storage in Home Assistant.\n' "$download_dir" >&2
    exit 1
fi

# Linux filesystem magic values for SMB, CIFS, SMB2 and NFS.
case "$fs_type" in
    517b|ff534d42|fe534d42|6969)
        printf 'SMB/NFS storage detected at %s.\n' "$download_dir"
        ;;
    187)
        printf 'ERROR: Automount at %s did not resolve. Check network storage in Home Assistant.\n' "$download_dir" >&2
        exit 1
        ;;
    *)
        if [ "$require_network_mount" = true ]; then
            printf 'ERROR: SMB/NFS storage is required at %s. Check network storage in Home Assistant.\n' "$download_dir" >&2
            exit 1
        fi
        printf 'SMB/NFS storage was not detected at %s. Using the available filesystem.\n' "$download_dir"
        ;;
esac
