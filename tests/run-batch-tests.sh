#!/bin/sh
set -eu
project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
test_dir="$project_dir/build/batch-tests"
mkdir -p "$test_dir/sane"
printf 'test\n' > "$test_dir/sane/dll.conf"
cat > "$test_dir/sane/test.conf" <<'EOF'
number_of_devices 1
mode Color
depth 8
test-picture "Color pattern"
EOF
if ! valac --pkg gio-2.0 --pkg posix --pkg sane-backends --vapidir "$project_dir/src" \
    -X '-DGETTEXT_PACKAGE="simple-scan"' -X -lm \
    "$project_dir/src/scanner.vala" "$project_dir/tests/batch-scanner.vala" \
    -o "$test_dir/batch-scanner-test" > "$test_dir/build.log" 2>&1; then
    cat "$test_dir/build.log"
    exit 1
fi
for scenario in timing cancel zero single quit live; do
    SANE_CONFIG_DIR="$test_dir/sane" "$test_dir/batch-scanner-test" "$scenario"
done
