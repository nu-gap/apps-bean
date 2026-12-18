#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
make
bean_test_dir=$(mktemp -d)
trap 'rm -rf "$bean_test_dir"' EXIT HUP INT TERM
cp -R Bean.app "$bean_test_dir/"
python3 Tests/make-large-word-fixtures.py "$bean_test_dir/large"
clang $(gnustep-config --objc-flags) -ISources Tests/WordImport.m \
  $(find obj/Bean.obj/Sources -name '*.o' ! -name main.m.o) \
  -o "$bean_test_dir/Bean.app/Bean" $(gnustep-config --gui-libs) \
  $(pkg-config --libs wv-1.0 libarchive libxml-2.0)
xvfb-run -a "$bean_test_dir/Bean.app/Bean" "$bean_test_dir/large" "$@"
if [ "${2-}" != "--open-only" ]; then
  python3 Tests/check-word-output.py
fi
