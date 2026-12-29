#!/usr/bin/env bash

set -euo pipefail

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
sync_script=$script_dir/sync-upstream-metadata.sh
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

image=ghcr.io/jlesage/jdownloader-2:v1.2.3
digest=sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
reference=$image@$digest
dockerfile=$scratch/Dockerfile

write_fixture() {
    cat > "$dockerfile" <<EOF
FROM $reference

ARG BUILD_ARCH=unknown
ARG UPSTREAM_IMAGE=$image
ARG UPSTREAM_DIGEST=$digest

RUN printf '%s\n' first \\
    && printf '%s\n' second

LABEL example="keep this line"
EOF
}

expect_failure() {
    local name=$1
    shift
    if "$@" > "$scratch/stdout" 2> "$scratch/stderr"; then
        printf 'FAIL: %s unexpectedly succeeded.\n' "$name" >&2
        exit 1
    fi
    printf 'PASS: %s\n' "$name"
}

expect_unchanged_failure() {
    local name=$1 file=$2
    shift 2
    cp "$file" "$scratch/rejected-before"
    expect_failure "$name" "$@"
    if ! cmp -s "$file" "$scratch/rejected-before"; then
        printf 'FAIL: %s modified its input.\n' "$name" >&2
        exit 1
    fi
    printf 'PASS: %s leaves input unchanged\n' "$name"
}

write_fixture
bash "$sync_script" --check "$dockerfile"
printf 'PASS: conforming Dockerfile\n'

sed "s/:v1.2.3@/:v1.2.4@/" "$dockerfile" > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
expect_failure 'tag mismatch' bash "$sync_script" --check "$dockerfile"
write_fixture

sed 's/ARG UPSTREAM_DIGEST=sha256:.*/ARG UPSTREAM_DIGEST=sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff/' "$dockerfile" > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
expect_failure 'digest mismatch' bash "$sync_script" --check "$dockerfile"
write_fixture

sed 's/sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef/sha256:invalid/' "$dockerfile" > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
expect_failure 'invalid digest' bash "$sync_script" --check "$dockerfile"
write_fixture

sed '/^FROM /d' "$dockerfile" > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
expect_failure 'missing FROM' bash "$sync_script" --check "$dockerfile"
write_fixture
printf 'FROM %s\n' "$reference" >> "$dockerfile"
expect_failure 'duplicate FROM' bash "$sync_script" --check "$dockerfile"
write_fixture

sed 's#ghcr.io/jlesage/jdownloader-2#ghcr.io/example/jdownloader-2#' "$dockerfile" > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
expect_failure 'unexpected image' bash "$sync_script" --check "$dockerfile"
write_fixture

sed '/^ARG UPSTREAM_IMAGE=/d' "$dockerfile" > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
expect_failure 'missing UPSTREAM_IMAGE' bash "$sync_script" --check "$dockerfile"
write_fixture
printf 'ARG UPSTREAM_IMAGE=%s\n' "$image" >> "$dockerfile"
expect_failure 'duplicate UPSTREAM_IMAGE' bash "$sync_script" --check "$dockerfile"
write_fixture

sed '/^ARG UPSTREAM_DIGEST=/d' "$dockerfile" > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
expect_failure 'missing UPSTREAM_DIGEST' bash "$sync_script" --check "$dockerfile"
write_fixture
printf 'ARG UPSTREAM_DIGEST=%s\n' "$digest" >> "$dockerfile"
expect_failure 'duplicate UPSTREAM_DIGEST' bash "$sync_script" --check "$dockerfile"
write_fixture

printf 'ARG UPSTREAM_IMAGE=%s \\\n' "$image" >> "$dockerfile"
printf '    continued-value\n' >> "$dockerfile"
expect_failure 'continued UPSTREAM_IMAGE' bash "$sync_script" --check "$dockerfile"
write_fixture

head -c -1 "$dockerfile" > "$scratch/no-final-newline"
cp "$scratch/no-final-newline" "$scratch/no-final-newline-before"
expect_failure 'missing final LF' bash "$sync_script" --check "$scratch/no-final-newline"
cmp -s "$scratch/no-final-newline" "$scratch/no-final-newline-before"
printf 'PASS: malformed input is unchanged\n'

sed -e 's/ARG UPSTREAM_IMAGE=.*/ARG UPSTREAM_IMAGE=ghcr.io\/jlesage\/jdownloader-2:v0.0.1/' \
    -e 's/ARG UPSTREAM_DIGEST=.*/ARG UPSTREAM_DIGEST=sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff/' \
    "$dockerfile" > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
cp "$dockerfile" "$scratch/before-check"
expect_failure 'check detects mismatch' bash "$sync_script" --check "$dockerfile"
cmp -s "$dockerfile" "$scratch/before-check"
printf 'PASS: no modification in check mode\n'
if find "$scratch" -type f \( -name 'Dockerfile.tmp.*' -o -name 'Dockerfile.output.*' \) -print -quit | grep -q .; then
    printf 'FAIL: check mode left a temporary file.\n' >&2
    exit 1
fi
printf 'PASS: check mode leaves no temporary files\n'

bash "$sync_script" --write "$dockerfile"
bash "$sync_script" --check "$dockerfile"
cp "$dockerfile" "$scratch/after-first-write"
bash "$sync_script" --write "$dockerfile"
cmp -s "$dockerfile" "$scratch/after-first-write"
printf 'PASS: effective correction and idempotence\n'

cat > "$scratch/expected" <<EOF
FROM $reference

ARG BUILD_ARCH=unknown
ARG UPSTREAM_IMAGE=$image
ARG UPSTREAM_DIGEST=$digest

RUN printf '%s\n' first \\
    && printf '%s\n' second

LABEL example="keep this line"
EOF
cmp -s "$dockerfile" "$scratch/expected"
printf 'PASS: all non-target lines preserved\n'

if [[ $(tail -c 1 "$dockerfile" | od -An -t x1 | tr -d '[:space:]') != 0a ]]; then
    printf 'FAIL: synchronized Dockerfile does not end in LF.\n' >&2
    exit 1
fi
if grep -q "$(printf '\r')" "$dockerfile"; then
    printf 'FAIL: synchronized Dockerfile contains CR characters.\n' >&2
    exit 1
fi
printf 'PASS: LF endings and final newline preserved\n'

chmod 600 "$dockerfile"
mode_before=$(stat -c '%a' "$dockerfile")
cp "$dockerfile" "$scratch/already-conforming"
bash "$sync_script" --write "$dockerfile"
cmp -s "$dockerfile" "$scratch/already-conforming"
mode_after=$(stat -c '%a' "$dockerfile")
if [[ $mode_before != "$mode_after" ]]; then
    printf 'FAIL: no-op write changed Dockerfile permissions.\n' >&2
    exit 1
fi
printf 'PASS: conforming write is unchanged and preserves permissions\n'

mkdir "$scratch/path with spaces"
space_file="$scratch/path with spaces/Dockerfile"
write_fixture
cp "$dockerfile" "$space_file"
sed -i 's/ARG UPSTREAM_IMAGE=.*/ARG UPSTREAM_IMAGE=stale/' "$space_file"
bash "$sync_script" --write "$space_file"
bash "$sync_script" --check "$space_file"
printf 'PASS: paths containing spaces\n'

write_fixture
sed -i 's/ARG UPSTREAM_IMAGE=.*/ARG UPSTREAM_IMAGE=stale/' "$dockerfile"
mkdir "$scratch/failing-bin"
cat > "$scratch/failing-bin/awk" <<'EOF'
#!/bin/sh
exit 1
EOF
chmod +x "$scratch/failing-bin/awk"
expect_failure 'write error cleanup' env "PATH=$scratch/failing-bin:$PATH" bash "$sync_script" --write "$dockerfile"
if find "$scratch" -type f \( -name 'Dockerfile.tmp.*' -o -name 'Dockerfile.output.*' \) -print -quit | grep -q .; then
    printf 'FAIL: failed write left a temporary file.\n' >&2
    exit 1
fi
printf 'PASS: failed write removes temporary files\n'

write_fixture
sed -i 's/^ARG UPSTREAM_IMAGE=.*/arg UPSTREAM_IMAGE=stale/' "$dockerfile"
bash "$sync_script" --write "$dockerfile"
bash "$sync_script" --check "$dockerfile"
grep -Fqx "arg UPSTREAM_IMAGE=$image" "$dockerfile"
printf 'PASS: lowercase ARG instruction is detected and synchronized\n'

write_fixture
printf 'arg UPSTREAM_IMAGE=%s\n' "$image" >> "$dockerfile"
expect_unchanged_failure 'duplicate mixed-case ARG' "$dockerfile" bash "$sync_script" --write "$dockerfile"

write_fixture
sed -i '1s/abcdef/ABCDEF/' "$dockerfile"
expect_unchanged_failure 'uppercase digest hex' "$dockerfile" bash "$sync_script" --write "$dockerfile"

write_fixture
{ printf 'arg UPSTREAM_IMAGE=%s\n' "$image"; cat "$dockerfile"; } > "$scratch/candidate"
mv "$scratch/candidate" "$dockerfile"
expect_unchanged_failure 'ARG before FROM' "$dockerfile" bash "$sync_script" --write "$dockerfile"

write_fixture
printf 'ARG UPSTREAM_IMAGE=%s UPSTREAM_DIGEST=%s\n' "$image" "$digest" >> "$dockerfile"
expect_unchanged_failure 'multiple upstream variables in one ARG' "$dockerfile" bash "$sync_script" --write "$dockerfile"

write_fixture
printf 'arg OTHER=value UPSTREAM_IMAGE=%s\n' "$image" >> "$dockerfile"
expect_unchanged_failure 'other variable shares upstream ARG' "$dockerfile" bash "$sync_script" --write "$dockerfile"

write_fixture
printf 'ARG OTHER=value \\\n' >> "$dockerfile"
printf '    UPSTREAM_IMAGE=stale\n' >> "$dockerfile"
expect_unchanged_failure 'continued upstream ARG in check mode' "$dockerfile" bash "$sync_script" --check "$dockerfile"

write_fixture
printf 'ARG OTHER=value \\\n' >> "$dockerfile"
printf '    UPSTREAM_IMAGE=stale\n' >> "$dockerfile"
expect_unchanged_failure 'continued upstream ARG in write mode' "$dockerfile" bash "$sync_script" --write "$dockerfile"
