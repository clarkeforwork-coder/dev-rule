# Java 日誌

本文件只維護 Java 的具體要求；引用的共通規範同樣具有約束力。

本文件承接[日誌、稽核與可觀測性](../../../quality/observability.md#diagnostic-logging-and-tracing)，規範 Java 程式如何取得 Logger、組成事件與傳遞診斷脈絡。必要稽核的[可靠保存](../../../quality/observability.md#audit-retention-and-access)、[指標](../../../quality/observability.md#metrics-and-freshness)與[告警](../../../quality/observability.md#alerting-and-resolution)由共通文件維護。

## 日誌入口與事件內容

<a id="java-logger-declaration"></a>

### 單一門面與類別 Logger

專案須選定一致的日誌入口，例如 SLF4J 或 JDK 的 `System.Logger`。同一模組不得混用多種 API 直接寫診斷日誌。Logger 欄位須宣告為 `private static final`，以宣告類別的完整名稱取得，例如 SLF4J 使用 `LoggerFactory.getLogger(OrderJob.class)`。函式庫只依賴所選 API；不得在發布的相依項或產物綁定具體日誌實作，提供者由應用程式選定。

禁止以 `System.out`、`System.err` 或 `Throwable.printStackTrace()` 直接寫診斷資訊。CLI 依命令契約輸出的正常結果可使用標準輸出。

**違反**

```java
class OrderJob {
    void started() {
        System.err.println("order.job.started");
    }
}
```

**符合**

```java
class OrderJob {
    private static final System.Logger LOG = System.getLogger(OrderJob.class.getName());

    void started() {
        LOG.log(System.Logger.Level.INFO, "order.job.started");
    }
}
```

**版本差異**

- Java 8：`System.Logger` 自 Java 9 引入；Java 8 選用 JDK 入口時，須以 `java.util.logging.Logger`（JUL）維持相同的類別名稱、層級與單一輸出路徑。（[System.Logger API](https://docs.oracle.com/en/java/javase/11/docs/api/java.base/java/lang/System.Logger.html)、[Java 8 Logger API](https://docs.oracle.com/javase/8/docs/api/java/util/logging/Logger.html)）

**符合（Java 8）**

```java
import java.util.logging.Logger;

class OrderJob {
    private static final Logger LOG = Logger.getLogger(OrderJob.class.getName());

    void started() {
        LOG.info("order.job.started");
    }
}
```

<a id="java-log-arguments"></a>

### 佔位符與延遲求值

訊息含變動資料時，須使用固定模板與所選 API 的佔位符，禁止在呼叫處串接字串。SLF4J 的每個 `{}` 須依序對應一個格式參數；JDK 的編號佔位符如 `{0}`、`{1}` 須對應有效參數索引，且不得多傳未引用的參數。用於記錄堆疊的例外另傳，不列入格式參數。

Java 在呼叫前即求出一般引數的值。昂貴的診斷計算須放在同層級的啟用判斷內，或透過 API 支援的 `Supplier` 多載延遲執行；將 lambda 當作一般格式參數無法取得這項保證。訊息、參數及 Supplier 均不得呼叫會修改業務狀態或消耗輸入的方法。

**違反**

```java
class BatchLog {
    private static final System.Logger LOG = System.getLogger(BatchLog.class.getName());

    void summarize(List<String> batch) {
        LOG.log(System.Logger.Level.DEBUG, "batch.distinct=" + batch.stream().distinct().count());
    }
}
```

**符合**

```java
class BatchLog {
    private static final System.Logger LOG = System.getLogger(BatchLog.class.getName());

    void summarize(List<String> batch) {
        if (LOG.isLoggable(System.Logger.Level.DEBUG)) {
            LOG.log(System.Logger.Level.DEBUG, "batch.distinct={0}", batch.stream().distinct().count());
        }
    }
}
```

## 故障與診斷層級

<a id="java-log-throwable"></a>

### 記錄例外與保留堆疊

同一故障須由能判定操作結果的邊界記錄一次。內層決定向上拋出時不得先記錄同一例外；捕捉範圍與原因鏈依[例外與資源管理](exceptions-and-resources.md#java-catch-scope)，遇到 `InterruptedException` 須依[保留中斷意圖](exceptions-and-resources.md#java-interruption)處理。

記錄故障時須傳入例外物件以保留堆疊，不得只記 `getMessage()`。SLF4J 的參數化呼叫須將例外放在最後，不替例外安排佔位符，例如 `LOG.error("order.load.failed id={}", operationId, failure)`。JUL 與 `System.Logger` 須選取接收 `Throwable` 的多載，例如下例的 `log(Level, String, Throwable)`；不得把例外放入格式參數陣列。（[SLF4J 例外參數說明](https://www.slf4j.org/faq.html#paramException)）

**違反**

```java
class ImportJob {
    private static final System.Logger LOG = System.getLogger(ImportJob.class.getName());

    void reportFailure(IOException failure) {
        LOG.log(System.Logger.Level.ERROR, "import.failed detail={0}", failure.getMessage());
    }
}
```

**符合**

```java
class ImportJob {
    private static final System.Logger LOG = System.getLogger(ImportJob.class.getName());

    void reportFailure(IOException failure) {
        LOG.log(System.Logger.Level.ERROR, "import.failed", failure);
    }
}
```

<a id="java-log-levels"></a>

### 操作結果與層級對照

依[診斷層級的共同語意](../../../quality/observability.md#diagnostic-logging-and-tracing)選擇對應 API。庫存不足、資格不符等[預期業務失敗](states-and-results.md#java-typed-business-failures)不得記為 ERROR。

| 使用條件 | SLF4J 方法 | System.Logger.Level | JUL Level |
| --- | --- | --- | --- |
| 技術故障使操作無法依契約完成 | `error` | `ERROR` | `SEVERE` |
| 契約仍達成，但須留意異常，例如改用允許的備援來源 | `warn` | `WARNING` | `WARNING` |
| 值得保留的正常事件，例如批次匯入完成 | `info` | `INFO` | `INFO` |
| 排查所需的執行細節，例如重試等待時間 | `debug` | `DEBUG` | `FINE` |
| 需逐步追蹤的細節，例如解析器的階段轉移 | `trace` | `TRACE` | `FINER` |

表中 JUL 名稱依 [JDK 層級對照](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/System.Logger.Level.html)；`ALL` 與 `OFF` 用於層級控制，不作為事件層級。

## 輸出安全與執行脈絡

<a id="java-log-safe-fields"></a>

### 敏感欄位與日誌注入

機密、憑據與個資不得進入日誌的訊息、參數、診斷脈絡或例外訊息。傳入物件前須檢查格式化時會取用的表示，包括 record 自動產生的 `toString()`；遮罩與機密生命週期分別依[診斷字串與交換格式](value-objects.md#java-diagnostic-representation)及[機密處理](security-sensitive-apis.md#java-secret-handling)。建立例外時須選用安全訊息；記錄外部例外前亦須確認 cause 與 suppressed 例外可安全寫出。無法保證時，邊界須改記安全的錯誤代碼與關聯識別碼，禁止將原始例外交給輸出端。

外部輸入不得用作格式模板。即使用佔位符，輸入中的 CR、LF 或其他控制字元仍可能分割純文字紀錄或改變顯示。識別碼須依允許的字元及長度驗證；其他必要欄位須依實際輸出格式編碼或轉義，確保收集端解析後仍為單一事件。

<a id="java-log-context"></a>

### 診斷脈絡的安裝與復原

使用 SLF4J MDC 或 ThreadContext 時，每次設定均須界定有效範圍，透過 `try/finally` 或支援的 try-with-resources 成對清理。巢狀操作覆寫同名鍵時須在離開時復原舊值，原先無值才移除；單純關閉只會移除鍵的資源不足以還原外層值。

跨執行緒、提交至執行器、註冊 `CompletableFuture` 階段或啟動虛擬執行緒時，須明確傳遞該操作允許的診斷欄位。在提交或註冊端擷取快照，在實際執行端安裝，並在正常或例外離開時移除本次欄位、復原原脈絡。不得假設執行緒繼承或重用會帶來正確識別碼。一般傳遞責任依[明確傳遞與清理脈絡](concurrency-and-async.md#java-context-propagation)；虛擬執行緒的版本與資源限制見[統一管理執行資源](concurrency-and-async.md#java-execution-resources)。

## 驗收要求

共同驗收與 Java 語言增量均須經實際採用的 Java 型別、API、版本與框架銜接路徑執行，不因引用共通驗收而略過。依受影響契約選擇案例，測試層級及證據依[共通測試策略](../../../quality/testing.md#test-levels-and-cases)與[規範驗證](../../../quality/rule-verification.md#verification-coverage)。

### 共同驗收

- [可觀測性驗收](../../../quality/observability.md#acceptance)。

### Java 語言增量驗收

| 對應要求 | 語言增量驗收 |
| --- | --- |
| [日誌入口](#java-logger-declaration) | 檢查函式庫發布相依與產物，以應用程式選定的提供者擷取事件，核對 Logger 名稱與宣告類別相符，CLI 的正常結果可獨立擷取。 |
| [訊息求值](#java-log-arguments) | 以計次測試替身觀察昂貴參數；停用該層級時須為零次，啟用時核對實際輸出的格式值及順序。 |
| [例外堆疊](#java-log-throwable)與[層級](#java-log-levels) | 讓帶有安全原因鏈的技術故障穿過兩層，在收集端確認只出現一筆故障事件，具備正確層級、例外型別及原始堆疊。另觸發預期業務拒絕，確認未產生 ERROR。 |
| [安全欄位](#java-log-safe-fields) | 使用合成敏感值測試物件參數、例外與原因鏈，確認輸出無該值；送入含 CR、LF 與控制字元的欄位，確認收集端無偽造的第二筆事件。 |
| [診斷脈絡](#java-log-context) | 在同一工作執行緒依序執行兩項不同識別碼的工作，讓第一項在巢狀脈絡內失敗，核對內外層、第二項與後續無脈絡工作的每筆紀錄；專案採用的非同步階段亦須走相同驗證路徑。 |

既有程式碼依[漸進採用](../../../workflow/rule-governance.md#gradual-adoption)處理，必要例外依[例外核准](../../../workflow/rule-governance.md#exception-approval)辦理。
