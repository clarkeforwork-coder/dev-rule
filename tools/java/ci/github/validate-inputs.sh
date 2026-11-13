#!/bin/sh
set -eu
case "${JAVA_VERSION:-}" in 8|11|17|21) ;; *) echo "java-version 無效：${JAVA_VERSION:-}；可接受值：8、11、17、21" >&2; exit 2;; esac
case "${BUILD_TOOL:-}" in maven|gradle) ;; *) echo "build-tool 無效：${BUILD_TOOL:-}；可接受值：maven、gradle" >&2; exit 2;; esac
directory=${PROJECT_DIRECTORY-.}
case "$directory" in
    ''|/*|*[!A-Za-z0-9._/-]*|..|../*|*/../*|*/..)
        echo "project-directory 無效：${directory}；只接受 A-Z、a-z、0-9、.、_、/、-，須為不含 .. 路徑段的相對路徑" >&2; exit 2;;
esac
