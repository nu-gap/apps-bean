#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
make
bean_test_dir=$(mktemp -d)
trap 'rm -rf "$bean_test_dir"' EXIT HUP INT TERM
cp -R Bean.app "$bean_test_dir/"
mkdir "$bean_test_dir/export"
clang $(gnustep-config --objc-flags) -ISources Tests/WordExport.m \
  $(find obj/Bean.obj/Sources -name '*.o' ! -name main.m.o) \
  -o "$bean_test_dir/Bean.app/Bean" $(gnustep-config --gui-libs) \
  $(pkg-config --libs wv-1.0 libarchive libxml-2.0)
xvfb-run -a "$bean_test_dir/Bean.app/Bean" "$bean_test_dir/export" "$@"
python3 Tests/check-word-export.py "$bean_test_dir/export"
