#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
DEVELOPER_LIBRARIES="$(xcode-select -p)/Library/Developer"
FRAMEWORKS="${DEVELOPER_LIBRARIES}/Frameworks"
FLAGS=(--disable-xctest)
if [ -d "${FRAMEWORKS}/Testing.framework" ]; then
    FLAGS+=(
        -Xswiftc -F -Xswiftc "${FRAMEWORKS}"
        -Xlinker -rpath -Xlinker "${FRAMEWORKS}"
        -Xlinker -rpath -Xlinker "${DEVELOPER_LIBRARIES}/usr/lib"
    )
fi

swift test "${FLAGS[@]}" "$@"
