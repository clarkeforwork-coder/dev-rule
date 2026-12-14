# 變更紀錄

本檔依 Keep a Changelog 格式，記錄影響採用專案的規範與工具變更。

## [Unreleased]

### Java 格式門檻升級注意

- 更新建置片段後，Maven `verify` 與 Gradle `check` 預設檢查全模組。本機與 CI 須提供 JDK 21，可設 `DEV_RULE_FORMAT_JAVA_HOME`；Gradle 也可由 toolchain 尋找。建置 JDK 維持專案版本。
- 既有專案可用獨立 PR 套用一次性格式化，或先用 `DEV_RULE_FORMAT_BASE`／workflow 的 `format-base` 限制為變更檔。[遷移方式](tools/java/format/README.md)
- Checkstyle 新增 error 級 `AvoidStarImport`，包含測試中的靜態 import。先修正萬用字元，再依最新報告檢查並裁剪已清償的基準；需要保留的既有債務應逐筆審查。只有同一問題因上下文改變而需重新配對時才用 `rekey`。[基準管理](tools/java/baseline/README.md)

### 修正

- 依 PR #11 第三份審查修正：補強政策／輸入與失敗回歸、統一 workflow 編譯 JDK（`java-version` 須 ≥ `devRuleRelease`）與 baseline on／off、去重 bytecode 掃描、即時保存 log、驗證 Gradle Wrapper、`project-directory` 改白名單並以 C locale 判斷。

- 依 PR #11 第二份審查修正：拒絕 Maven 靜默略過 JUnit 4、統一 ArchUnit 核心與 JUnit BOM、補空檔基準及專案內 helper 快取，啟用 strict checksums、Maven CI 快取與 checkout 憑證隔離；JUnit 4 標為 legacy 過渡。複核補上兩種框架共用的 JUnit Platform 防護與遞移 JUnit 排除回歸、鎖逾時復原提示、Jupiter／Vintage BOM 優先序及離線／mirror 說明，移除不跑 Maven 的 job 快取並校正 baseline 快取環境需求。

- Maven 測試依賴改以 `dev-rule.test-framework` 選擇 JUnit 5（預設）或 JUnit 4，補上原有測試與架構測試回歸；Gradle 明確傳入空 processor path，讓替換編譯與原生 annotation processor 探索一致；補充消費端 CODEOWNERS 治理及門檻設定在專案內的限制。

- 依 PR #11 審查修正：統一 workflow revision／root、JUnit 4／5 架構驗證、編譯與 Enforcer 門檻及無快取基準；14 階段驗證納入 JDK 8／11／17／21 矩陣，verified 78 筆，涵蓋 48／143 小節（33.57%）。

- Java 基準新增 `rekey`：人工審查後，以同工具／檔案／規則的一對一等量配對更新上下文指紋，保留負責人與期限；無法配對時拒絕且不寫入，新增診斷列印指紋，並同步主 README 的嚴格檢查、涵蓋率與 demo CI 說明。

- Java CI 審閱修正：SpotBugs 低優先門檻與 error／warn 分流、基準 v2 上下文指紋及嚴格清償檢查、PMD 抑制相容、每行編譯診斷與 argfile 傳遞、固定 Maven 的可重用 workflow 與零違規示範專案；3 筆形狀巧合降 partial，明示剩餘漏報與人工審查界線。

### 新增

- Java 新增程式碼格式主題，以 google-java-format 1.29.0 AOSP 統一 IDE、本機與 CI 排版；Maven verify、Gradle check 共用 SHA-256 校驗入口，提供變更檔模式，格式工具獨立使用 JDK 21。

- 新增 [Java 日誌](rules/stacks/java/common/logging.md)，明訂日誌入口、訊息求值、例外堆疊與層級對照，以及敏感欄位和跨執行緒診斷脈絡的處理。

- 新增 [Java 安全敏感 API](rules/stacks/java/common/security-sensitive-apis.md)，涵蓋反序列化、XML、JDBC、外部程序、檔案、正規表示式、亂數、機密與密碼學，並列出九項人工審查映射。
- 新增 Java 測試與斷言規範，明訂 JUnit 選用、具體斷言、參數化案例與替身界線，以及可重現執行和停用追蹤要求。

- 完成 Java CI 層：四版 javac／Error Prone、SpotBugs、ArchUnit、jdeps／jdeprscan、Enforcer／Gradle 依賴限制、整合 Maven／Gradle 片段與固定 revision 的可重用 workflow；新增精確 PMD／Checkstyle 基準、可重跑正反例與端到端驗收，涵蓋率提升至 48／143 小節（33.57%）。

- 加入 Java 自動檢查工具的 pre-commit 層（`tools/java/`）：規則對照表 `rule-map.yml`（每條工具規則對一個規範錨點）、PMD 7.29.0 規則集與自訂 XPath 規則、Checkstyle 10.26.1／9.3 設定、純 shell pre-commit hook（只檢查暫存的 `.java`、只阻擋新增違規、依 JDK 8／11／17／21 選工具）、`install.sh`、`.pre-commit-hooks.yaml`、Maven／Gradle 接入片段，以及以規範範例驗證工具的測試；CI 新增 `java-tools` job（#10）。

## [1.0.0] - 2026-11-11

### 新增

- 補齊 Git、PR 與程式碼審查共通規範，專案須落實審查、合併條件與跨文件驗收要求（#1）。
- 新增兩條跨語言義務（非同步結果須有接收路徑且不得丟棄故障、失敗不代表資料未修改），所有專案須落實（#2）。
- 補回 Java 語言增量及共通要求的錨點引用，Java 專案可從語言主題追查共同底線與對應驗收（#3、#6）。
- 加入 112 組 Java 違反／符合範例並以 javac 驗證，專案可對照可編譯案例理解要求與落實方式（#4、#6）。
- 加入規範檢查腳本與 CI，規範變更可透過統一入口檢查連結、格式、樣板及 Java 範例（#5、#6）。
- 補齊 Java 8／11／17／21 的 97 個版本差異區塊與 95 個版本範例，專案可依目標版本選擇落實方式而維持相同要求（#8）。

### 變更

- 分離共通與 Java 規範，使每項要求只有一個維護位置，可見性、業務面向建模、半成品映射三條移回 Java 層，Java 專案須同時遵循共通要求與語言增量（#2）。
- 統一共通文件格式，將驗收收斂到各主題檔並集中定義樣板句，專案應由主題檔查閱對應驗收（#5、#6）。
- 將版本差異檢查納入統一入口並將 CI 改為 JDK 21，維護規範的環境須具備能驗證全部支援版本的工具鏈（#8）。

### 移除

- 移除共通規範的歷史代號錨點、改名後保留的舊標題 slug 與驗收入口表舊錨點，使用舊錨點的專案須改連至對應語意錨點（#7）。

[Unreleased]: https://github.com/clarkeforwork-coder/dev-rule/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/clarkeforwork-coder/dev-rule/releases/tag/v1.0.0
