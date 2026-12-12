#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
scheme="${NFCFORGE_SCHEME:-roothide}"
case "$scheme" in
rootful) export THEOS_PACKAGE_SCHEME= ;;
rootless | roothide) export THEOS_PACKAGE_SCHEME="$scheme" ;;
*)
    echo 'NFCFORGE_SCHEME must be rootful, rootless or roothide' >&2
    exit 2
    ;;
esac
export THEOS="${THEOS:-${NFCFORGE_THEOS:-$HERE/.deps/theos}}"
export PATH="$THEOS/toolchain/linux/iphone/bin:$PATH"
if [[ -z "${NFCFORGE_CC:-}" ]]; then
    if command -v clang-22 >/dev/null 2>&1; then
        export NFCFORGE_CC=clang-22
        export NFCFORGE_CXX=clang++-22
    elif [[ -x /opt/llvm-20/bin/clang ]]; then
        export NFCFORGE_CC=/opt/llvm-20/bin/clang
        export NFCFORGE_CXX=/opt/llvm-20/bin/clang++
    else
        export NFCFORGE_CC=clang
        export NFCFORGE_CXX=clang++
    fi
fi
export TARGET_CC="$HERE/ccwrap.sh"
export TARGET_CXX="$HERE/ccwrap.sh"
export TARGET_LD="$THEOS/toolchain/linux/iphone/bin/clang++"
if [[ ! -f "$THEOS/makefiles/common.mk" ]]; then
    echo 'Missing Theos; run python3 ci/bootstrap.py first or set THEOS.' >&2
    exit 1
fi
python3 scripts/sync_version.py
make clean package FINALPACKAGE=1 "$@"
echo "Package output: packages/ ($scheme)"
