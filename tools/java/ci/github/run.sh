#!/bin/sh
# 正式片段即是本機與 Actions 的共同門檻；消費端不用 Ruby／Python。
set -eu
export CI=true
base=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
root=$(CDPATH= cd -- "$base/../.." && pwd)
[ -f "$base/ci/github/validate-inputs.sh" ] || { echo '缺少 workflow 輸入驗證腳本' >&2; exit 2; }
sh "$base/ci/github/validate-inputs.sh"
if [ -e vendor/dev-rule/.git ]; then
    vendored=$(git -C vendor/dev-rule rev-parse HEAD 2>/dev/null || :)
    selected=$(git -C "$root" rev-parse HEAD 2>/dev/null || :)
    if [ "$vendored" != "$selected" ]; then
        echo "警告：vendor/dev-rule revision $vendored 與 workflow 工具 $selected 不同；本次使用 $root" >&2
    fi
fi
mkdir -p java-rules-reports
summary=java-rules-reports/summary.md
printf '# Java 規範檢查\n\n' > "$summary"
result=0
run() {
    name=$1; shift
    code=0
    # POSIX sh 沒有 pipefail；子 shell 將原命令退出碼寫入獨立暫存檔。
    status_dir=$(mktemp -d "${TMPDIR:-/tmp}/java-rules-run.XXXXXX")
    # 子 shell 整體 2>&1，命令不存在等 shell 訊息也進 log；未寫出 code 檔視為失敗。
    ( command_code=0; "$@" || command_code=$?
      printf '%s\n' "$command_code" > "$status_dir/code"
    ) 2>&1 | tee "java-rules-reports/$name.log" || code=$?
    command_code=$(cat "$status_dir/code" 2>/dev/null || echo 1)
    rm -rf "$status_dir"
    if [ "$command_code" -ne 0 ]; then code=$command_code; fi
    printf '* %s：退出碼 %s\n' "$name" "$code" >> "$summary"
    grep '\[JV-' "java-rules-reports/$name.log" >> "$summary" || :
    if [ "$code" -ne 0 ] && [ "$result" -eq 0 ]; then result=$code; fi
}
require_policy() {
    if [ ! -s "$1" ]; then
        message="缺少 JDK $JAVA_VERSION 的 $2 清單：$1"
        printf '%s\n' "$message" >&2
        printf '%s\n' "$message" >> "$summary"
        exit 2
    fi
}
require_policy "$base/javac/lint-jdk${JAVA_VERSION}.txt" lint
require_policy "$base/errorprone/flags-jdk${JAVA_VERSION}.txt" flags
case "$BUILD_TOOL" in
maven)
    export DEV_RULE_TOOLS_DIR=target/dev-rule-tools
    run verify "${MVN_BIN:-mvn}" -B -C "-Ddev-rule.root=$root" -Pdev-rule-baseline clean verify
    set -- target/surefire-reports/TEST-*RulesTemplateTest.xml
    reports='target/pmd.xml target/checkstyle-result.xml target/spotbugsXml.xml'
    ;;
gradle)
    export DEV_RULE_TOOLS_DIR=build/dev-rule-tools
    configured=$(sed -n 's/^[[:space:]]*devRuleCompiler[[:space:]]*[=:][[:space:]]*\([^[:space:]]*\).*/\1/p' gradle.properties 2>/dev/null | tail -n 1)
    if [ -n "$configured" ] && [ "$configured" != "$JAVA_VERSION" ]; then
        echo "workflow java-version=${JAVA_VERSION}：以命令列覆寫專案 gradle.properties 的 devRuleCompiler=${configured}"
    fi
    release=$(sed -n 's/^[[:space:]]*devRuleRelease[[:space:]]*[=:][[:space:]]*\([^[:space:]]*\).*/\1/p' gradle.properties 2>/dev/null | tail -n 1)
    case "$release" in
        ''|*[!0-9]*) ;;
        *) if [ "$release" -gt "$JAVA_VERSION" ]; then
               message="workflow java-version=${JAVA_VERSION} 低於 gradle.properties 的 devRuleRelease=${release}；java-version 須 ≥ devRuleRelease"
               printf '%s\n' "$message" >&2
               printf '%s\n' "$message" >> "$summary"
               exit 2
           fi;;
    esac
    run verify ./gradlew --no-daemon "-PdevRuleRoot=$root" "-PdevRuleCompiler=$JAVA_VERSION" -PdevRuleCompilerReplacement=on -PdevRuleBaseline=on clean check
    set -- build/test-results/*/TEST-*RulesTemplateTest.xml
    reports='build/reports/pmd/main.xml build/reports/pmd/test.xml build/reports/checkstyle/main.xml build/reports/checkstyle/test.xml build/reports/spotbugs/main.xml build/reports/spotbugs/test.xml'
    ;;
*) echo '不支援的 build-tool' >&2; exit 2;;
esac
. "$base/ci/helper-cache.sh"
java_bin=${JAVA_HOME:+$JAVA_HOME/bin/}java
work=$(helper_classes "$base/ci/github/ArchitectureReports.java" "$DEV_RULE_TOOLS_DIR")
run architecture "$java_bin" -cp "$work" ArchitectureReports "$@"
for report in $reports; do
    if [ -f "$report" ]; then
        target=$(printf '%s' "$report" | tr '/' '_')
        cp "$report" "java-rules-reports/$target"
    fi
done
exit "$result"
