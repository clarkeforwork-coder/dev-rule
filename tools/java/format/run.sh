#!/usr/bin/env bash
# 從消費端模組目錄執行，預設檢查全部標準 Java source sets。
set -euo pipefail
base=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
fail() { printf '%s\n' "$*" >&2; exit 2; }
usage='用法：run.sh [check|apply|check-tools|apply-tools]'
[[ $# -le 1 ]] || fail "$usage"
action=${1:-check}
case "$action" in
    check|check-tools|apply|apply-tools) ;;
    *) fail "$usage" ;;
esac
case "${DEV_RULE_FORMAT_SKIP:-0}" in
    0) ;;
    1)
        ci_signals="${CI:-}${GITHUB_ACTIONS:-}${JENKINS_URL:-}${TF_BUILD:-}${BUILDKITE:-}${TEAMCITY_VERSION:-}"
        [[ $action == check && -z $ci_signals ]] ||
            fail '只有本機 check 可設定 DEV_RULE_FORMAT_SKIP=1，CI 必須執行格式檢查。'
        echo '本機已明確略過 Java 格式檢查。'
        exit 0 ;;
    *) fail 'DEV_RULE_FORMAT_SKIP 只接受 0 或 1。' ;;
esac

work=$(mktemp -d "${TMPDIR:-/tmp}/java-format.XXXXXX")
trap 'rm -rf "$work"' EXIT
excluded=()
if [[ $action == *-tools ]]; then
    cd "$base/../.."
    mode=本庫工具
    git ls-files -z -- 'tools/java/*.java' ':(exclude)tools/java/tests/fixtures/**' > "$work/files"
else
    if [[ -f .dev-rule-format-excludes ]]; then
        while IFS= read -r dir || [[ -n $dir ]]; do
            case "$dir" in ''|'#'*) continue ;; esac
            [[ $dir == src/* && $dir != */ && $dir != *'/../'* ]] || fail "無效的排除目錄：$dir"
            excluded+=("$dir")
        done < .dev-rule-format-excludes
    fi
    if [[ -n ${DEV_RULE_FORMAT_BASE:-} ]]; then
        revision=$(git rev-parse --verify --end-of-options "${DEV_RULE_FORMAT_BASE}^{commit}") ||
            fail "找不到格式基準：${DEV_RULE_FORMAT_BASE}，請確認 checkout 歷史。"
        mode="變更檔（基準 ${revision}）"
        if [[ $revision == "$(git rev-parse HEAD)" ]]; then
            echo '警告：格式基準與 HEAD 相同，僅檢查工作目錄及 index 的差異。' >&2
        fi
        git diff --relative --name-only -z --diff-filter=ACMRT "$revision" -- src > "$work/files"
        git ls-files --others --exclude-standard -z -- src >> "$work/files"
    else
        mode=全量
        has_java_root=0
        [[ ! -L src ]] || fail '拒絕符號連結：src'
        : > "$work/files"
        for root in src/*/java; do
            [[ -e $root || -L $root ]] || continue
            [[ -d $root || -L $root ]] || fail "Java 來源路徑不是目錄：$root"
            has_java_root=1
            find "$root" \( -type l -o \( -type f -name '*.java' \) \) -print0 >> "$work/files"
        done
    fi
fi

count=0
while IFS= read -r -d '' file; do
    for dir in "${excluded[@]+"${excluded[@]}"}"; do
        [[ $file != "$dir" && $file != "$dir/"* ]] || continue 2
    done
    if [[ $action != *-tools ]]; then
        [[ $file =~ ^src/[^/]+/java(/|$) ]] || continue
    fi
    # 非 Java 資源不屬於格式門檻；目錄連結或失效連結可能遮蔽來源。
    if [[ $file != *.java ]]; then
        if [[ -L $file && ( -d $file || ! -e $file ) ]]; then
            fail "拒絕符號連結：$file"
        fi
        continue
    fi
    path=$file
    while :; do
        [[ ! -L $path ]] || fail "拒絕符號連結：$path"
        [[ $path == */* ]] || break
        path=${path%/*}
    done
    printf '%s\0' "$file"
    count=$((count + 1))
done < "$work/files" > "$work/selected"
printf 'Java 格式：%s，%d 個檔案（%s）\n' "$mode" "$count" "$action"
if [[ $count == 0 ]]; then
    if [[ $mode == 全量 && $has_java_root == 0 ]]; then
        if [[ -d src ]]; then
            # 保留對放錯位置的 Java 原始碼的診斷，資源目錄中的範例檔屬於資料。
            find src -type d -name resources -prune -o \( -type f -o -type l \) -name '*.java' -print0 > "$work/nonstandard"
            if IFS= read -r -d '' misplaced < "$work/nonstandard"; then
                fail "找到非標準位置的 Java 檔：${misplaced}，請核對此模組的來源目錄。"
            fi
        fi
        printf '模組 %s 沒有 src/*/java 來源目錄，未執行 Java 格式檢查。\n' "$PWD"
    elif [[ $mode == 全量 || $mode == 本庫工具 ]]; then
        fail '找不到可檢查的 Java 檔，請核對來源目錄與排除清單。'
    fi
    exit 0
fi

format_home=${DEV_RULE_FORMAT_JAVA_HOME:-${JAVA_HOME:-}}
java_bin=${format_home:+$format_home/bin/}java
jar=$(JAVA_HOME="$format_home" bash "$base/hooks/toolbox.sh" format-path)
# --dry-run 以 stdout 列出排版差異；保留非零結束碼專門表示工具或解析錯誤。
run_formatter() {
    xargs -0 "$java_bin" -jar "$jar" --aosp "$1" < "$work/selected" ||
        fail "格式工具執行或語法解析失敗；請查看上方診斷及 $base/format/README.md 的受限識別字說明。"
}
if [[ $action == apply* ]]; then
    # 上游長字串拆分可能須再排一次縮排，確認輸出穩定才回報成功。
    for pass in 1 2; do
        run_formatter --replace
        run_formatter --dry-run > "$work/differences"
        [[ -s $work/differences ]] || exit 0
    done
    cat "$work/differences" >&2
    fail '格式器兩次套用後仍有差異，請檢查以上檔案。'
fi
run_formatter --dry-run > "$work/differences"
if [[ -s $work/differences ]]; then
    cat "$work/differences" >&2
    echo '[JV-FM-001] 統一格式輸出 → rules/stacks/java/common/formatting.md#java-format-output' >&2
    echo '請檢查排版及 [JV-FM-003] 明列使用的 import → rules/stacks/java/common/formatting.md#java-format-imports' >&2
    printf '在目前模組執行：' >&2
    if [[ -n ${DEV_RULE_FORMAT_JAVA_HOME:-} ]]; then
        printf 'DEV_RULE_FORMAT_JAVA_HOME=%q ' "$DEV_RULE_FORMAT_JAVA_HOME" >&2
    fi
    if [[ -n ${revision:-} ]]; then printf 'DEV_RULE_FORMAT_BASE=%q ' "$revision" >&2; fi
    printf 'bash %q %s\n' "$base/format/run.sh" "${action/check/apply}" >&2
    exit 1
fi
