#!/bin/sh
# Build and run against a temporary app bundle on an isolated display.
set -eu
cd "$(dirname "$0")/.."
make
bean_test_dir=$(mktemp -d)
trap 'rm -rf "$bean_test_dir"' EXIT HUP INT TERM
cp -R Bean.app "$bean_test_dir/"
clang $(gnustep-config --objc-flags) -ISources Tests/Reliability.m \
  $(find obj/Bean.obj/Sources -name '*.o' ! -name main.m.o) \
  -o "$bean_test_dir/Bean.app/Bean" $(gnustep-config --gui-libs) $(pkg-config --libs wv-1.0 libarchive libxml-2.0)
xvfb-run -a "$bean_test_dir/Bean.app/Bean" "$@"
if [ "$#" -eq 0 ]; then
  python3 Tests/check-output.py
fi
