#!/usr/bin/env bash
set -euo pipefail
base=$(cd "$(dirname "$0")/.." && pwd)
formatter="$base/format/run.sh"
work=$(mktemp -d "${TMPDIR:-/tmp}/format-test.XXXXXX")
trap 'rm -rf "$work"' EXIT
unset DEV_RULE_FORMAT_BASE DEV_RULE_FORMAT_SKIP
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
    LC_ALL=C awk -v anchor="java-format-$1" -v marker="**$2**" '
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
expect_code() {
    local expected=$1 rc=0
    shift
    "$@" > "$work/result" 2>&1 || rc=$?
    cat "$work/result"
    [[ $rc == "$expected" ]] || { echo "預期 ${expected}，實際 $rc" >&2; exit 1; }
}
# 聚合模組提示、錯置來源樹及來源目錄連結。
mkdir -p "$work/aggregator"
(
    cd "$work/aggregator"
    expect_code 0 "$formatter" check
    grep -F "$PWD 沒有 src/*/java" "$work/result"
    for source in resources kotlin; do
        mkdir -p "src/main/$source"
        case "$source" in
            resources) echo 'class Example {}' > src/main/resources/Example.java ;;
            kotlin) echo 'class Probe' > src/main/kotlin/Probe.kt ;;
        esac
        expect_code 0 env CI=true DEV_RULE_FORMAT_JAVA_HOME=/missing "$formatter" check
        grep -F "$PWD 沒有 src/*/java" "$work/result"
        rm -r "src/main/$source"
    done
    echo 'class Misplaced {}' > src/main/Misplaced.java
    expect_code 2 "$formatter" check
    grep -F 'src/main/Misplaced.java' "$work/result"
    rm src/main/Misplaced.java
    mkdir src/main/java
    expect_code 2 "$formatter" check
    grep -F '0 個檔案' "$work/result"
    rmdir src/main/java
    ln -s "$work" src/main/java
    expect_code 2 "$formatter" check
    grep -F '拒絕符號連結' "$work/result"
    rm src/main/java
    mkdir src/main/java
    echo 'class Sample {}' > src/main/java/Sample.java
    ln -s "$work" src/main/java/linked-dir
    expect_code 2 "$formatter" check
    rm src/main/java/linked-dir
    echo 'src/main/java' > .dev-rule-format-excludes
    expect_code 2 "$formatter" check
    grep -F '0 個檔案' "$work/result"
    rm .dev-rule-format-excludes
    ln -s Sample.java src/main/java/note.txt
    expect_code 0 "$formatter" check
)
# 略過只限本機檢查，即使未安裝格式 JDK 亦可執行。
(
    unset CI GITHUB_ACTIONS JENKINS_URL TF_BUILD BUILDKITE TEAMCITY_VERSION
    expect_code 0 env DEV_RULE_FORMAT_SKIP=1 DEV_RULE_FORMAT_JAVA_HOME=/missing "$formatter" check
    for signal in CI GITHUB_ACTIONS JENKINS_URL TF_BUILD BUILDKITE TEAMCITY_VERSION; do
        expect_code 2 env "$signal=true" DEV_RULE_FORMAT_SKIP=1 "$formatter" check
    done
)
for section in output imports; do
    file="$src/Example.java"
    example "$section" 違反 > "$file"
    [[ -s $file ]]
    cp "$file" "$work/violation"
    expect_code 1 "$formatter" check
    example "$section" 符合 > "$file"
    [[ -s $file ]] && ! cmp -s "$work/violation" "$file" || { echo '正反範例擷取錯誤' >&2; exit 1; }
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
expect_code 1 env DEV_RULE_FORMAT_BASE=HEAD "$formatter" check
grep -F '格式基準與 HEAD 相同' "$work/result"
grep -F 'DEV_RULE_FORMAT_BASE=' "$work/result"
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
expect_code 2 "$formatter" check
grep -F '語法解析失敗' "$work/result"
rm "$src/Legacy.java"
# 上游第一次拆開長字串後，其串接縮排可能在第二次才穩定。
cat > "$src/LongText.java" <<'JAVA'
class LongText {
    static final String HEADER = "# dev-rule-baseline-v2\n# tool\trule\tfile\tsha256\tlevel\tcount\towner\tdue\tmessage\n";
}
JAVA
"$formatter" apply
"$formatter" check
# 使用獨立快取驗證遭竄改的 JAR 在離線時一定阻擋。
cache="$work/cache/dev-rule/java/format"
mkdir -p "$cache"
read -r sha url < "$base/format/google-java-format.lock"
printf '損毀的 JAR' > "$cache/${url##*/}"
reject env DEV_RULE_OFFLINE=1 XDG_CACHE_HOME="$work/cache" "$formatter" check
echo '格式規範正反例、import、完整與變更檔模式、目錄排除及 Java 8～21 語法通過。'
