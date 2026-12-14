#!/usr/bin/env bash
set -euo pipefail
base=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/java-version-test.XXXXXX")
trap 'rc=$?; rm -rf "${work}"; exit ${rc}' EXIT
mkdir -p "${work}/bin"
cat > "${work}/bin/java" <<'JAVA'
#!/usr/bin/env bash
printf 'openjdk version "%s"\n' "${TEST_JAVA_VERSION}" >&2
JAVA
chmod +x "${work}/bin/java"
for version in 21 17.0.19 1.8.0_512; do
    rc=0
    TEST_JAVA_VERSION=${version} JAVA_HOME=${work} XDG_CACHE_HOME=${work}/empty DEV_RULE_OFFLINE=1 /bin/bash "${base}/hooks/toolbox.sh" pmd-cli --version > "${work}/output" 2>&1 || rc=$?
    [ "${rc}" = 2 ] && grep -q '離線快取缺少' "${work}/output" || { cat "${work}/output"; exit 1; }
    printf '通過：JDK "%s" 解析成功、進入工具快取驗證\n' "${version}"
done

# 模擬 JDK 21 GA、不含編譯器的 runtime 及後續主版，避免依賴本機安裝。
cat > "${work}/bin/java" <<'JAVA'
#!/usr/bin/env bash
case "$1" in
    -version) printf 'openjdk version "%s"\n' "$TEST_JAVA_VERSION" >&2 ;;
    --list-modules) echo "${TEST_MODULE:-jdk.compiler@21}" ;;
    *) exit 2 ;;
esac
JAVA
for version in 21 21.0.9 25; do
    rc=0
    TEST_JAVA_VERSION=$version JAVA_HOME=$work XDG_CACHE_HOME=$work/empty DEV_RULE_OFFLINE=1 \
        "$base/hooks/toolbox.sh" format-path > "$work/output" 2>&1 || rc=$?
    [[ $rc == 2 ]]
    if [[ $version == 25 ]]; then grep -F "25（$work/bin/java）" "$work/output"
    else grep -F '離線快取缺少' "$work/output"; fi
done
rc=0
TEST_MODULE=java.base@21 TEST_JAVA_VERSION=21 JAVA_HOME=$work \
    "$base/hooks/toolbox.sh" format-path > "$work/output" 2>&1 || rc=$?
[[ $rc == 2 ]] && grep -F '缺少 jdk.compiler' "$work/output"
