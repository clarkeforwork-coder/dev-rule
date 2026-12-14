# Java 格式檢查

在模組根目錄以同一入口執行檢查與修正。Maven 的 `exec-maven-plugin` 在 `verify` 呼叫此腳本，Gradle 以專用工作 `devRuleFormat` 接到 `check`。兩者沿用已有的執行機制，共享 JAR 指紋、選檔及命令列選項。

```sh
export DEV_RULE_FORMAT_JAVA_HOME=/path/to/jdk-21
bash vendor/dev-rule/tools/java/format/run.sh check
bash vendor/dev-rule/tools/java/format/run.sh apply
```

Maven 與直接呼叫腳本時，可指定上述環境變數；有標準 Java 來源目錄且未指定路徑時，Gradle 在執行 `devRuleFormat` 時才透過 toolchain 尋找 JDK 21。可在本機 `~/.gradle/gradle.properties` 設置 `org.gradle.java.installations.paths=/path/to/jdk-21`；自動下載需由專案設定 toolchain 來源。只在本機缺少 JDK 21 時，可用 `DEV_RULE_FORMAT_SKIP=1 mvn verify` 或 `DEV_RULE_FORMAT_SKIP=1 ./gradlew check` 略過格式工作，其他門檻照常執行。正式 runner 設定 `CI=true`。腳本也辨識 GitHub Actions、Jenkins、Azure Pipelines、Buildkite 與 TeamCity 的非空環境變數（`GITHUB_ACTIONS`、`JENKINS_URL`、`TF_BUILD`、`BUILDKITE`、`TEAMCITY_VERSION`）。自訂 CI 請設定 `CI=true`；在上述環境使用本機略過會使建置失敗。

支援 macOS 與 Linux。Windows 可在 WSL 內安裝 Linux 版 JDK、Git、Bash 與建置工具，並於同一環境執行；原生 Windows／Git Bash 未經驗證。避免由 Windows 版 Maven 或 Gradle 呼叫 WSL 的 bash，兩邊的 JDK 路徑格式不同。

## 工具版本與執行環境

固定 google-java-format 1.29.0，使用 `--aosp`。上游自此版將最低執行環境調為 JDK 21，仍可處理較早版本的 Java 語法。本庫只接受主版號 21（含 21 GA 及 21.x），使本機與 CI 使用同一代 javac 解析器，避免後續 JDK 文法及內部 API 差異。本庫以 JDK 21 的 javac 解析 Java 8 至 21 的正式語法，包含 lambda、區域變數型別推斷、record、密封類別及模式比對 switch。解析器使用執行 JDK 的文法，沒有 `--release 8` 模式。Java 8 合法、後來被保留的識別字（例如以 `_` 命名欄位、以 `record`、`var`、`yield`、`sealed` 或 `permits` 命名型別，或以未限定的 `yield(...)` 呼叫方法）實測會報解析錯誤；遷移時須先依專案相容性要求處理這些名稱。預覽語法另行評估。格式檢查不解析專案 classpath，也不驗證目標 API，專案仍須使用自己的編譯 JDK 與 release。四組 CI 都設定獨立的格式 JDK；直接執行腳本依序使用 `DEV_RULE_FORMAT_JAVA_HOME`、`JAVA_HOME`、PATH。缺少 JDK 21 會阻擋建置。[官方版本說明](https://github.com/google/google-java-format/releases/tag/v1.29.0)

JDK 16 起封裝 javac 內部 API。官方 all-deps JAR 的 manifest 已宣告所需 exports，使用本入口的 `java -jar` 無須額外旗標或 `--add-opens`。若以 classpath／IDE 嵌入同版工具，須向啟動工具的 JVM 提供下列六項。IDE 選 AOSP 並關閉另行排序或合併 import 的動作。[官方接入說明](https://github.com/google/google-java-format/blob/v1.29.0/README.md)

```text
--add-exports=jdk.compiler/com.sun.tools.javac.api=ALL-UNNAMED
--add-exports=jdk.compiler/com.sun.tools.javac.code=ALL-UNNAMED
--add-exports=jdk.compiler/com.sun.tools.javac.file=ALL-UNNAMED
--add-exports=jdk.compiler/com.sun.tools.javac.parser=ALL-UNNAMED
--add-exports=jdk.compiler/com.sun.tools.javac.tree=ALL-UNNAMED
--add-exports=jdk.compiler/com.sun.tools.javac.util=ALL-UNNAMED
```

一致採用工具預設的長字串折行與 Javadoc 重排，IDE 及命令列均不要啟用 `--skip-reflowing-long-strings` 或 `--skip-javadoc-formatting`。

本入口使用 Bash 3.2+、curl、SHA-256 工具及 find／xargs。首次自 Maven Central 下載 all-deps JAR，每次使用前依[版本鎖檔](google-java-format.lock)校驗，快取於 `${XDG_CACHE_HOME:-$HOME/.cache}/dev-rule/java/format`。預先填好快取後可設 `DEV_RULE_OFFLINE=1`；快取缺件或校驗失敗即阻擋。

## 範圍與漸進導入

請對每個 Java 模組套用門檻。預設掃描目前模組 `src/<source set>/java/` 底下全部 Java 檔，包含測試與未追蹤檔。每次執行都會輸出模式、檔案數與變更基準（如有）。全量檢查以以下方式處理零檔案：

- 純資源、純 Kotlin 或聚合模組沒有 `src/*/java` 時，記錄模組路徑及未執行的原因後通過。即使在 CI 也無須停用工作。
- 模組已有 `src/*/java`，目錄為空或全部 Java 檔遭排除時，檢查失敗。模組僅有非標準來源目錄、但在 `src/` 內找到 Java 檔時，也會指出路徑並阻擋；`resources/` 內的範例檔視為資源。自訂來源目錄須先納入選檔與測試。

工具不追蹤目錄符號連結，遇到未排除的 Java 檔連結、目錄連結或失效連結時會拒絕。慣用的 `target/generated-sources`、`build/generated`、`vendor/` 位於掃描範圍外。若產生碼或上游碼在來源樹內，將實際目錄逐行寫入模組根目錄的 `.dev-rule-format-excludes`。使用相對目錄、不加尾斜線、不用 glob，以註解記錄原因，例如：

```text
# 產生器依訂單 schema 重建此目錄
src/main/java/com/example/generated/orders
```

漸進模式透過 `DEV_RULE_FORMAT_BASE` 指定合併基準 commit，兩種建置與本機 apply 皆採相同設定。下列指令須在已取得目標分支歷史的 checkout 執行：

```sh
base=$(git merge-base HEAD origin/main) || exit 1
DEV_RULE_FORMAT_BASE="$base" bash vendor/dev-rule/tools/java/format/run.sh check
```

工具比較指定 commit 與目前工作目錄，包含已提交、staged、未 staged 與未忽略的新檔，檢查每個變更檔的完整內容；刪除檔略過，無效基準報錯。基準等於 HEAD 時會警告，乾淨 checkout 此時會選到零檔。移除變數即恢復全量。共用 GitHub workflow 可傳 `format-base` 指定基準 SHA，PR 與 push 的選法見 [caller 範例](../ci/github/README.md#漸進導入的比較基準)。其他分析器沿用各自門檻；既有萬用字元 import 可依既有 Checkstyle 基準流程漸進清理。

`apply` 會重排與清理明列 import，再以 dry-run 核對結果。若長字串拆分後仍有縮排差異，會再套用一次，未穩定即報錯。萬用字元須依實際使用的型別或成員改成明列，另由 Checkstyle 阻擋。hook 對 staged import 可定位到精確行；格式器整檔診斷只列檔名，局部格式化也可能調整相鄰行、重排 import，故排版差異在 CI 判定。

本庫 CI 另以 `run.sh check-tools` 檢查 Git 追蹤的 `tools/java/**/*.java`，含工具、範本與 demo，排除 `tools/java/tests/fixtures/` 的合成樣本。以 `run.sh apply-tools` 可套用相同範圍。
