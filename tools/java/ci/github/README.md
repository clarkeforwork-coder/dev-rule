# GitHub Actions 可重用檢查

正式 workflow 位於 [`.github/workflows/java-rules.yml`](../../../../.github/workflows/java-rules.yml)。先依 [Java 接入說明](../../README.md) 合併正式 Maven 或 Gradle 片段、專案化 ArchUnit 測試並建立已審查基準，再使用 [caller](caller.yml)。只需在 `uses:` 固定已發布的 commit SHA；不再提供 `dev-rule-ref`。工具來源取自 step 層的 `job.workflow_repository` 與 `job.workflow_sha`，任一為空立即失敗。

checkout 不允許 workspace 以外的目的地，因此工具先 checkout 到 workspace 的保留暫存目錄 `.dev-rule-workflow`，再移到 `$RUNNER_TEMP/dev-rule`。消費端請勿使用該保留目錄。兩次 checkout 都停用 `persist-credentials`。`run.sh` 明確傳入 Maven `-Ddev-rule.root`／Gradle `-PdevRuleRoot`，專案中的 `vendor/dev-rule` 不會決定本次工具版本；若其 `.git` revision 不同，會印警告。

Gradle 消費端套用片段的入口也必須讀取此屬性（本機未傳入時仍可用 vendored 副本）：

```kotlin
val devRuleRoot = providers.gradleProperty("devRuleRoot").getOrElse("vendor/dev-rule")
apply(from = "$devRuleRoot/tools/java/ci/gradle/rules.gradle.kts")
```

`run.sh` 只執行一次 `mvn -Pdev-rule-baseline clean verify` 或 `./gradlew -PdevRuleCompilerReplacement=on -PdevRuleBaseline=on clean check`，接著以 Java XML parser 驗證首次建置的 `RulesTemplateTest` JUnit XML，須 `tests > 0` 且 `skipped < tests`。Maven 讀 `target/surefire-reports/TEST-*RulesTemplateTest.xml`；Gradle 讀 `build/test-results/*/TEST-*RulesTemplateTest.xml`。缺少報告、零測試或全部略過均失敗，不再用第二次建置補跑。JUnit 5 專案需提供可實際執行架構測試的 engine／測試版本。

Maven 一律使用 workflow 安裝的 3.9.9，不使用專案 `mvnw`；版本與 SHA-256 由 `build/tool-artifacts.lock` 供共用 `install-maven.sh` 讀取。Maven runner 加上 -C（strict checksums），僅校驗下載完整性、防傳輸損毀，並非固定外掛雜湊。Gradle 使用消費端 `./gradlew`，專案須提交 wrapper 並自行啟用 `gradle/verification-metadata.xml`。setup-java 依建置工具快取依賴，另快取 `~/.cache/dev-rule` 的已校驗下載 JAR；Java helper class 僅放專案 target／build 下的 dev-rule-tools，不跨專案共用。

消費端不依賴 Ruby／Python。支援標準目錄的單 Java 模組，包含 main 與 test 原始碼；多模組／自訂 source sets 須擴充產物清單並逐模組驗證。JDK 8 無 jdeprscan；jdeps 限專案 class，jdeprscan 使用完整相依 classpath。

各建置 JDK 皆另行設定 JDK 21 執行格式檢查。預設檢查全模組，遷移期間可在 caller 的 `with.format-base` 傳入已取得的合併基準 SHA，見[格式入口](../../format/README.md)。

`java-version` 接受 8、11、17、21，`build-tool` 接受 maven、gradle；`project-directory` 預設 `.`，只接受英數與 `._/-`（以 C locale 判斷），拒絕絕對路徑、`-` 開頭與任何 `..` 路徑段。`artifact-name` 預設由專案目錄與 JDK 組成，非英數、`.`、`_`、`-` 的字元替換成 `-`；同目錄同版本的平行工作、或淨化後同名的目錄須指定不同名稱。

各階段退出碼及 ID／錨點寫入 `java-rules-reports/summary.md`，摘要用動態長度 code fence 防止內容反引號改變 Markdown 結構。報告及原始輸出上傳 artifact（包含隱藏檔）。將 `java-rules-reports/` 與 `.java-rules-classpath` 加到專案 ignore。CI 不會自動建立、刷新或裁剪基準。

本庫測試可透過 `MVN_BIN`、`GRADLE_BIN` 指定工具，未指定則查 PATH；額外 JDK 8 基準情境由 `JAVA8_HOME` 提供，缺少工具會逐項列為 SKIP，並在 `run-all.sh` 尾端彙總，不算通過。CI 提供四版 JDK 8／11／17／21、Maven 3.9.9 與 Gradle 8.14.3。

語法驗證以 `ruby -ryaml` 載入 workflow 與 caller，本機端到端使用同一 runner。YAML 可解析不代表 GitHub 平台驗收；`job.workflow_*` 與 checkout／artifact 實際行為仍須遠端執行確認。

請勿對此 reusable workflow 使用 `secrets: inherit`。建置 log 會連同檢查報告上傳為 artifact；消費端建置不得輸出秘密。Gradle 的 `devRuleCompiler` 以 workflow `java-version` 為準，由命令列覆寫專案 `gradle.properties`，兩值不同時印出提示；`java-version` 須 ≥ 專案的 `devRuleRelease`，否則建置前以 2 拒絕。

## 漸進導入的比較基準

在既有 caller 的 `with` 加入以下設定，讓 PR 檢查合併結果相對目標分支的差異，push（含 main）檢查本次推送範圍。下例在新分支首次 push 時改跑全量。

```yaml
with:
  build-tool: maven
  format-base: ${{ github.event.pull_request.base.sha || (github.event.before != '0000000000000000000000000000000000000000' && github.event.before) || '' }}
```

預設 PR checkout 是 merge ref，該事件的 base SHA 是其第一個 parent。若自建工作改 checkout PR head，須先取得目標分支歷史，再用 `git merge-base HEAD "$BASE_SHA"` 求共同祖先。傳入基準時共用 workflow 取得完整歷史；force push 的舊 SHA 仍可能已不可達，解析失敗會阻擋。此時須改用可取得且經確認的基準或執行全量檢查。整批格式化完成後移除 `format-base`，所有事件都會回到全量門檻。
