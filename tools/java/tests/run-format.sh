#!/usr/bin/env bash
set -euo pipefail
base=$(cd "$(dirname "$0")/.." && pwd)
formatter="$base/format/run.sh"
work=$(mktemp -d "${TMPDIR:-/tmp}/format-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
unset DEV_RULE_FORMAT_BASE
cd "$work"
mkdir -p project/src/main/java
cd project
git init -q
git config user.name '格式測試'
git config user.email format@example.invalid
git config core.hooksPath "$work/disabled"
src=src/main/java
doc="$base/../../rules/stacks/java/common/formatting.md"
example() {
    awk -v anchor="java-format-$1" -v marker="**$2**" '
        /^<a id=/ { section = index($0, "\"" anchor "\"") }
        section && $0 == marker { pending = 1 }
        pending && /^```java$/ { capture = 1; pending = 0; next }
        capture && /^```$/ { exit }
        capture { print }
    ' "$doc"
}
reject() {
    if "$@"; then echo '應阻擋卻通過' >&2; exit 1; fi
}
for section in output imports; do
    file="$src/Example.java"
    example "$section" 違反 > "$file"
    [[ -s $file ]]
    reject "$formatter" check
    example "$section" 符合 > "$file"
    "$formatter" check
done
# 未使用與排序獨立驗證，不靠排版差異觸發。
cat > "$src/Example.java" <<'JAVA'
import java.util.List;
import java.time.Clock;
import java.util.Collections;

class InvoiceDates {
    List<String> labels() {
        return Collections.emptyList();
    }
}
JAVA
reject "$formatter" check
"$formatter" apply
example imports 符合 > "$work/expected"
cmp "$file" "$work/expected"
printf 'class Old{int value;}\n' > "$src/Old.java"
git add .
git commit -qm '保留舊檔'
printf 'class New{int value;}\n' > "$src/New file.java"
reject env DEV_RULE_FORMAT_BASE=HEAD "$formatter" check
DEV_RULE_FORMAT_BASE=HEAD "$formatter" apply
DEV_RULE_FORMAT_BASE=HEAD "$formatter" check
git add .
git commit -qm '已整理新檔'
reject "$formatter" check
printf 'class New{int value;}\n' > "$src/New file.java"
git add .
git commit -qm '已提交變更'
reject env DEV_RULE_FORMAT_BASE=HEAD~1 "$formatter" check
reject env DEV_RULE_FORMAT_BASE=不存在 "$formatter" check
mkdir "$src/generated"
printf 'class Generated{int value;}\n' > "$src/generated/Generated.java"
echo "$src/generated" > .dev-rule-format-excludes
cat > "$src/Versions.java" <<'JAVA'
interface Versions {
    Runnable JAVA8 = () -> {};
    default String java11() { var label = "sample"; return label; }
    sealed interface State permits Active {}
    record Active(int count) implements State {}
    default int java21(State state) {
        return switch (state) { case Active(int count) -> count; };
    }
}
JAVA
"$formatter" apply
"$formatter" check
grep -Fx 'class Generated{int value;}' "$src/generated/Generated.java"
# Java 8 合法的底線欄位名稱無法通過 JDK 21 解析器。
printf 'class Legacy { int _ = 1; }\n' > "$src/Legacy.java"
reject "$formatter" check
rm "$src/Legacy.java"
# 使用獨立快取驗證遭竄改的 JAR 在離線時一定阻擋。
cache="$work/cache/dev-rule/java/format"
mkdir -p "$cache"
read -r sha url < "$base/format/google-java-format.lock"
printf '損毀的 JAR' > "$cache/${url##*/}"
reject env DEV_RULE_OFFLINE=1 XDG_CACHE_HOME="$work/cache" "$formatter" check
echo '格式規範正反例、import、完整與變更檔模式、目錄排除及 Java 8～21 語法通過。'
