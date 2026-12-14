#!/usr/bin/env bash
# 從消費端模組目錄執行，預設檢查全部標準 Java source sets。
set -euo pipefail
base=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
case "${1:-check}" in
    check) options=(--dry-run --set-exit-if-changed) ;;
    apply) options=(--replace) ;;
    *) echo '用法：run.sh [check|apply]' >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2
format_home=${DEV_RULE_FORMAT_JAVA_HOME:-${JAVA_HOME:-}}
java_bin=${format_home:+$format_home/bin/}java
version=$("$java_bin" -version 2>&1) || { echo "無法執行 $java_bin" >&2; exit 2; }
[[ $version == *'version "21.'* ]] || { echo '格式工具需要 JDK 21，請設定 DEV_RULE_FORMAT_JAVA_HOME。' >&2; exit 2; }
jar=$(JAVA_HOME="$format_home" bash "$base/hooks/toolbox.sh" format-path)

work=$(mktemp -d "${TMPDIR:-/tmp}/java-format.XXXXXX")
trap 'rm -rf "$work"' EXIT
if [[ -n ${DEV_RULE_FORMAT_BASE:-} ]]; then
    # 先驗證基準、保存退出碼，再讀取 NUL 分隔清單。
    revision=$(git rev-parse --verify --end-of-options "${DEV_RULE_FORMAT_BASE}^{commit}")
    git diff --relative --name-only -z --diff-filter=ACMRT "$revision" -- src > "$work/files"
    git ls-files --others --exclude-standard -z -- src >> "$work/files"
else
    : > "$work/files"
    for root in src/*/java; do
        [[ -d $root ]] || continue
        find "$root" -name '*.java' \( -type f -o -type l \) -print0 >> "$work/files"
    done
fi

excluded=()
if [[ -f .dev-rule-format-excludes ]]; then
    while IFS= read -r dir || [[ -n $dir ]]; do
        case "$dir" in ''|'#'*) continue ;; esac
        [[ $dir == src/* && $dir != */ && $dir != *'/../'* ]] || { echo "無效的排除目錄：$dir" >&2; exit 2; }
        excluded+=("$dir")
    done < .dev-rule-format-excludes
fi
while IFS= read -r -d '' file; do
    [[ $file =~ ^src/[^/]+/java/.+\.java$ ]] || continue
    for dir in "${excluded[@]+"${excluded[@]}"}"; do
        [[ $file != "$dir/"* ]] || continue 2
    done
    path=$file
    while [[ $path == */* ]]; do
        [[ ! -L $path ]] || { echo "拒絕符號連結：$path" >&2; exit 2; }
        path=${path%/*}
    done
    [[ ! -L $path ]] || { echo "拒絕符號連結：$path" >&2; exit 2; }
    printf '%s\0' "$file"
done < "$work/files" > "$work/selected"
if [[ -s $work/selected ]]; then
    xargs -0 "$java_bin" -jar "$jar" --aosp "${options[@]}" < "$work/selected" || {
        echo '[JV-FM-001] 統一格式輸出 → rules/stacks/java/common/formatting.md#java-format-output' >&2
        echo '請檢查排版及 [JV-FM-003] 明列使用的 import → rules/stacks/java/common/formatting.md#java-format-imports' >&2
        exit 1
    }
fi
