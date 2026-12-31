#!/usr/bin/env bash

set -euo pipefail

if ! command -v jq >/dev/null 2>&1; then
    printf 'ERROR: jq is required to test the production options parser.\n' >&2
    exit 2
fi

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source_script=$script_dir/../jdownloader/rootfs/etc/cont-init.d/54-ha-output.sh
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

data_dir=$scratch/config
output_dir=$scratch/share
options_file=$data_dir/options.json
download_dir=$output_dir/jdownloader
script_copy=$scratch/54-ha-output.sh
fake_bin=$scratch/bin
mkdir -p "$data_dir" "$output_dir" "$fake_bin"

output_refs=$(grep -Foc '/output/jdownloader' "$source_script")
options_refs=$(grep -Foc '/data/options.json' "$source_script")
sed \
    -e "s|/output/jdownloader|$download_dir|g" \
    -e "s|/data/options.json|$options_file|g" \
    "$source_script" > "$script_copy"
if [[ $(grep -Foc "$download_dir" "$script_copy") != "$output_refs" ||
      $(grep -Foc "$options_file" "$script_copy") != "$options_refs" ||
      $(grep -Fc '/output/jdownloader' "$script_copy" || true) != 0 ||
      $(grep -Fc '/data/options.json' "$script_copy" || true) != 0 ]]; then
    printf 'ERROR: Production script path substitutions were incomplete or unexpected.\n' >&2
    exit 1
fi

cat > "$fake_bin/stat" <<'EOF'
#!/bin/sh

if [ "$#" -ne 4 ] || [ "$1" != -f ] || [ "$2" != -c ] || [ "$3" != '%t' ]; then
    exit 2
fi
if [ "${STORAGE_TEST_STAT_ERROR:-false}" = true ]; then
    exit 1
fi
printf '%s\n' "${STORAGE_TEST_FS_TYPE:-ef53}"
EOF
chmod +x "$fake_bin/stat"

reset_case() {
    rm -rf "$data_dir" "$output_dir"
    mkdir -p "$data_dir" "$output_dir"
    test_fs=ef53
    test_stat_error=false
}

write_options() {
    printf '%s' "$1" > "$options_file"
}

run_case() {
    local name=$1 expected_status=$2 expected_message=$3 expected_path=$4
    local expected_system_error=${5:-} result status
    if result=$(env PATH="$fake_bin:$PATH" \
        STORAGE_TEST_FS_TYPE="$test_fs" \
        STORAGE_TEST_STAT_ERROR="$test_stat_error" \
        sh "$script_copy" 2>&1); then
        status=0
    else
        status=$?
    fi

    if [[ $status != "$expected_status" ]]; then
        printf 'FAIL: %s returned %s, expected %s.\n%s\n' \
            "$name" "$status" "$expected_status" "$result" >&2
        exit 1
    fi
    if [[ -n $expected_message && $result != *"$expected_message"* ]]; then
        printf 'FAIL: %s omitted expected message: %s\n' "$name" "$expected_message" >&2
        exit 1
    fi
    if [[ -n $expected_system_error && $result != *"$expected_system_error"* ]]; then
        printf 'FAIL: %s omitted expected system error: %s\n' "$name" "$expected_system_error" >&2
        exit 1
    fi
    case "$expected_path" in
        absent)
            if [[ -e $download_dir || -L $download_dir ]]; then
                printf 'FAIL: %s created the destination after refusal.\n' "$name" >&2
                exit 1
            fi
            ;;
        directory)
            if [[ ! -d $download_dir ]]; then
                printf 'FAIL: %s did not leave the destination directory.\n' "$name" >&2
                exit 1
            fi
            ;;
        file)
            if [[ ! -f $download_dir ]]; then
                printf 'FAIL: %s changed the ordinary-file destination.\n' "$name" >&2
                exit 1
            fi
            ;;
        *)
            printf 'FAIL: invalid expected path state: %s\n' "$expected_path" >&2
            exit 1
            ;;
    esac
    printf 'PASS: %s\n' "$name"
}

test_fs=ef53
test_stat_error=false
run_case 'options file absent defaults to local mode' 0 'Using the available filesystem.' directory

reset_case
write_options '{}'
run_case 'empty options object defaults to local mode' 0 'Using the available filesystem.' directory

reset_case
write_options '{"require_network_mount":false}'
run_case 'false option permits local storage' 0 'Using the available filesystem.' directory

reset_case
write_options '{"require_network_mount":true}'
test_fs=517b
mkdir -p "$download_dir"
run_case 'true option accepts SMB filesystem' 0 'SMB/NFS storage detected' directory

reset_case
write_options '{"require_network_mount":'
run_case 'invalid JSON is rejected before mkdir' 1 'Invalid App options.' absent

reset_case
: > "$options_file"
run_case 'empty options file is rejected before mkdir' 1 'Invalid App options.' absent

reset_case
write_options '{"require_network_mount":"true"}'
run_case 'string true is rejected before mkdir' 1 'Invalid App options.' absent

reset_case
write_options '{"require_network_mount":"false"}'
run_case 'string false is rejected before mkdir' 1 'Invalid App options.' absent

reset_case
write_options '{"require_network_mount":null}'
run_case 'null option is rejected before mkdir' 1 'Invalid App options.' absent

reset_case
write_options '{"require_network_mount":1}'
run_case 'numeric option is rejected before mkdir' 1 'Invalid App options.' absent

reset_case
write_options '[]'
run_case 'non-object JSON root is rejected before mkdir' 1 'Invalid App options.' absent

reset_case
write_options 'true'
run_case 'scalar JSON root is rejected before mkdir' 1 'Invalid App options.' absent

reset_case
write_options '{"require_network_mount":true}'
chmod 000 "$options_file"
if [[ ! -r $options_file ]]; then
    run_case 'unreadable options are rejected before mkdir' 1 "ERROR: Cannot read App options at $options_file." absent
    chmod 600 "$options_file"
else
    chmod 600 "$options_file"
    printf 'SKIP: unreadable-file permissions cannot be simulated by this user.\n'
fi

reset_case
write_options '{"require_network_mount":true}'
run_case 'required storage refuses a missing destination' 1 'Network storage requires a directory' absent

reset_case
write_options '{"require_network_mount":false}'
run_case 'optional storage creates a missing destination' 0 'Using the available filesystem.' directory

reset_case
write_options '{"require_network_mount":false}'
printf 'original file contents\n' > "$download_dir"
run_case 'optional storage reports an ordinary-file destination' 1 \
    "ERROR: Unable to create download directory at $download_dir." file 'mkdir:'
if [[ $(<"$download_dir") != 'original file contents' ]]; then
    printf 'FAIL: ordinary-file destination contents were changed.\n' >&2
    exit 1
fi

reset_case
write_options '{"require_network_mount":true}'
printf 'ordinary file\n' > "$download_dir"
run_case 'required storage refuses an ordinary file' 1 'Network storage requires a directory' file

reset_case
write_options '{"require_network_mount":true}'
mkdir -p "$download_dir"
run_case 'required storage refuses an existing local directory' 1 'SMB/NFS storage is required' directory

reset_case
write_options '{"require_network_mount":false}'
mkdir -p "$download_dir"
run_case 'optional storage accepts an existing local directory' 0 'Using the available filesystem.' directory

for fs_type in ff534d42 fe534d42 6969; do
    reset_case
    write_options '{"require_network_mount":true}'
    mkdir -p "$download_dir"
    test_fs=$fs_type
    run_case "required storage accepts filesystem $fs_type" 0 'SMB/NFS storage detected' directory
done

reset_case
write_options '{"require_network_mount":true}'
mkdir -p "$download_dir"
test_fs=187
run_case 'unresolved automount is rejected' 1 'Automount at' directory

reset_case
write_options '{"require_network_mount":true}'
mkdir -p "$download_dir"
test_stat_error=true
run_case 'stat error is rejected' 1 'Cannot access' directory

reset_case
write_options '{"require_network_mount":true}'
mkdir -p "$download_dir"
test_fs=ef53
run_case 'unknown filesystem is rejected when required' 1 'SMB/NFS storage is required' directory

reset_case
write_options '{"require_network_mount":false}'
mkdir -p "$download_dir"
test_fs=ef53
run_case 'unknown filesystem is accepted when optional' 0 'Using the available filesystem.' directory
