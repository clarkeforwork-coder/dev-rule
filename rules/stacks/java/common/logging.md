# Java 日誌

本文件只維護 Java 的具體要求；引用的共通規範同樣具有約束力。

本文件承接[日誌、稽核與可觀測性](../../../quality/observability.md#diagnostic-logging-and-tracing)，規範 Java 程式如何取得 Logger、組成事件與傳遞診斷脈絡。必要稽核的[可靠保存](../../../quality/observability.md#audit-retention-and-access)、[指標](../../../quality/observability.md#metrics-and-freshness)與[告警](../../../quality/observability.md#alerting-and-resolution)由共通文件維護。

## 日誌入口與事件內容

<a id="java-logger-declaration"></a>

### 單一門面與類別 Logger

專案須選定一致的日誌入口，例如 SLF4J 或 JDK 的 `System.Logger`。同一模組不得混用多種 API 直接寫診斷日誌。類別的診斷 Logger 須宣告為 `private static final`，以宣告類別的完整名稱取得，例如 SLF4J 使用 `LoggerFactory.getLogger(OrderJob.class)`。產生器產出的等價欄位同樣符合要求。介面的診斷輸出由實作或持有 Logger 的巢狀類別負責；專案明訂的專用通道可用固定名稱，須集中宣告。函式庫只依賴所選 API；不得在發布的相依項或產物綁定具體日誌實作，提供者由應用程式選定。

應用程式須將實際相依套件使用的日誌 API 導向選定的後端。需要橋接時，須確認事件只轉送一次，禁止同時配置方向相反的橋接器。SLF4J 1.x 使用綁定，2.x 透過 `ServiceLoader` 尋找提供者；只有舊綁定時，2.x 可能退回無輸出的 NOP。發布時須確認只有一個與 API 相容的提供者或綁定。（[SLF4J 手冊](https://www.slf4j.org/manual.html)、[橋接方向](https://www.slf4j.org/legacy.html)）

禁止以 `System.out`、`System.err` 或 `Throwable.printStackTrace()` 直接寫診斷資訊。CLI 可依命令契約將結果寫至 stdout、將用法錯誤或失敗摘要寫至 stderr。啟動或關閉期間若日誌入口不可用，只可向 stderr 寫出最小必要且安全的故障摘要。測試或示範可產生、擷取其契約所需的輸出；受測程式的診斷仍須經日誌入口。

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

傳入格式參數時須使用固定模板與所選 API 的佔位符，禁止在呼叫處預先串接字串。若多載只接受完整訊息與例外，可在訊息 Supplier 內以固定文字及安全欄位組成訊息。SLF4J 的每個 `{}` 須依序對應一個格式參數；JDK 的編號佔位符如 `{0}`、`{1}` 須對應有效參數索引，且不得多傳未引用的參數。用於記錄堆疊的例外另傳，不列入格式參數。採用 `MessageFormat` 的 JDK 輸出端以單引號界定引用文字；要顯示單引號須寫成 `''`。需要跨地區一致的識別碼或計數時，須傳入已按契約轉為字串的值，避免預設數字格式改寫內容。（[MessageFormat](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/text/MessageFormat.html)）

Java 在呼叫前即求出一般引數的值。昂貴的診斷計算須放在同層級的啟用判斷內，或透過 API 支援的 `Supplier` 多載延遲執行；將 lambda 當作一般格式參數無法取得這項保證。SLF4J 1.x 須用對應的層級判斷（如 `isDebugEnabled()`）包住昂貴計算；2.x 亦可用 `atDebug().addArgument(supplier).log("batch.detail={}")` 延遲取值。訊息、參數及 Supplier 均不得呼叫會修改業務狀態或消耗輸入的方法。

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
            LOG.log(System.Logger.Level.DEBUG, "batch.distinct={0}", Long.toString(batch.stream().distinct().count()));
        }
    }
}
```

**版本差異**

- Java 8：OpenJDK 8u 的 JUL `Formatter.formatMessage` 在有參數時，只有在本地化後的模板含 `{0`、`{1`、`{2` 或 `{3` 任一前綴才會呼叫 `MessageFormat` 格式化整個模板。例如只含 `{4}` 時，即使有第五個參數也會原樣輸出。OpenJDK 21 則偵測 `{` 後接任一 ASCII 數字，因此能展開該例。須在 Java 8 展開此單一欄位時，改用 `{0}` 並只傳所需的值。（[OpenJDK 8u402 原始碼](https://github.com/openjdk/jdk8u/blob/jdk8u402-b06/jdk/src/share/classes/java/util/logging/Formatter.java#L126-L140)、[OpenJDK 21 原始碼](https://github.com/openjdk/jdk/blob/jdk-21%2B35/src/java.logging/share/classes/java/util/logging/Formatter.java#L125-L144)）

## 故障與診斷層級

<a id="java-log-throwable"></a>

### 記錄例外與保留堆疊

記錄位置依[故障日誌責任](../../../coding/error-handling.md#failure-logging)。在 catch 區塊包裝後重拋仍屬同一故障，不得在該處重複記錄；捕捉範圍與原因鏈依[例外與資源管理](exceptions-and-resources.md#java-catch-scope)，遇到 `InterruptedException` 須依[保留中斷意圖](exceptions-and-resources.md#java-interruption)處理。

例外可安全輸出時，須傳入例外物件以保留堆疊，不得只記 `getMessage()`。原始訊息或例外鏈可能外洩時，優先依[敏感欄位](#java-log-safe-fields)產生安全的診斷表示。SLF4J 的參數化呼叫須將例外放在最後，不替例外安排佔位符，例如 `LOG.error("order.load.failed id={}", operationId, failure)`。JUL 與 `System.Logger` 須選取接收 `Throwable` 的多載，不得把例外放入格式參數陣列。直接傳入 `log(level, "id={0}", failure)` 會選到例外多載，識別碼並未填入。要同時記錄識別碼與堆疊，`System.Logger` 使用 `log(level, messageSupplier, failure)`，JUL 使用 `log(level, failure, messageSupplier)`。（[SLF4J 例外參數說明](https://www.slf4j.org/faq.html#paramException)）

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

    void reportFailure(UUID operationId, IOException safeFailure) {
        LOG.log(System.Logger.Level.ERROR, () -> "import.failed id=" + operationId, safeFailure);
    }
}
```

**版本差異**

- Java 8：JDK 入口使用 JUL 的 Supplier 多載，例外在 Supplier 之前；須保留同一筆事件的操作識別碼與堆疊。（[Java 8 Logger API](https://docs.oracle.com/javase/8/docs/api/java/util/logging/Logger.html)）

**符合（Java 8）**

```java
import java.util.logging.Level;
import java.util.logging.Logger;

class ImportJob {
    private static final Logger LOG = Logger.getLogger(ImportJob.class.getName());

    void reportFailure(UUID operationId, IOException safeFailure) {
        LOG.log(Level.SEVERE, safeFailure, () -> "import.failed id=" + operationId);
    }
}
```

<a id="java-log-levels"></a>

### 操作結果與層級對照

依[診斷層級的共同語意](../../../quality/observability.md#diagnostic-logging-and-tracing)選擇對應 API。庫存不足、資格不符等[預期業務失敗](states-and-results.md#java-typed-business-failures)不得記為 ERROR。

| 共通層級 | SLF4J 方法 | System.Logger.Level | JUL Level |
| --- | --- | --- | --- |
| ERROR | `error` | `ERROR` | `SEVERE` |
| WARN | `warn` | `WARNING` | `WARNING` |
| INFO | `info` | `INFO` | `INFO` |
| DEBUG | `debug` | `DEBUG` | `FINE` |
| DEBUG 的細分（專案明訂時） | `trace` | `TRACE` | `FINER` |

TRACE 只供專案將 DEBUG 細分為逐步追蹤時使用。若採 JUL 的 `CONFIG`、`FINEST` 等表外層級，專案須依事件用途明訂共通層級。專案程式或相依套件透過 Log4j 2 以 `FATAL` 記錄的技術故障，均歸入 ERROR。表中 JUL 名稱依 [JDK 層級對照](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/System.Logger.Level.html)；`ALL` 與 `OFF` 用於層級控制，不作為事件層級。

## 輸出安全與執行脈絡

<a id="java-log-safe-fields"></a>

### 敏感欄位與日誌注入

機密與憑據不得進入日誌訊息、參數、診斷脈絡或例外訊息。個資須依[診斷日誌與追蹤](../../../quality/observability.md#diagnostic-logging-and-tracing)選取必要欄位並遮蔽，追蹤與操作識別碼不得含敏感資料。傳入物件前須檢查格式化時會取用的表示，包括 record 自動產生的 `toString()`；遮罩與機密生命週期分別依[診斷字串與交換格式](value-objects.md#java-diagnostic-representation)及[機密處理](security-sensitive-apis.md#java-secret-handling)。建立例外時須選用安全訊息；記錄外部例外前亦須確認 cause 與 suppressed 例外可安全寫出。無法保證時，禁止將原始例外交給輸出端。邊界須記錄安全錯誤代碼與可用的關聯識別碼。保留呼叫位置時，可另建僅供日誌使用的例外，使用固定安全訊息，以 `setStackTrace` 複製可安全輸出的原始堆疊框架，不掛入原始 cause 或 suppressed 例外；業務傳遞的例外鏈仍依原契約處理。

外部輸入不得用作格式模板。即使用佔位符，輸入中的 CR、LF 或其他控制字元仍可能分割純文字紀錄或改變顯示。識別碼須依允許的字元及長度驗證；其他必要欄位須依實際輸出格式編碼或轉義，例如使用 JSON encoder 分別編碼訊息與脈絡欄位；純文字輸出須逐欄位轉義，僅處理訊息仍會漏掉 MDC。收集端解析後須仍為單一事件。

<a id="java-log-context"></a>

### 診斷脈絡的安裝與復原

跨執行緒、執行器、`CompletableFuture` 階段與虛擬執行緒的擷取時機及清理責任依[明確傳遞與清理脈絡](concurrency-and-async.md#java-context-propagation)。只可傳遞本次操作允許的欄位，執行端在成功或例外離開時均須復原原脈絡。

SLF4J MDC 的 map 可由 `MDC.getCopyOfContextMap()` 取得快照，以 `MDC.setContextMap(map)` 替換，無脈絡時使用 `MDC.clear()`。Log4j 2 的 map 可由 `ThreadContext.getImmutableContext()` 取得；`putAll` 會合併而保留其他鍵，隔離不同操作時須先處理既有欄位。同一操作內暫時覆寫欄位，可用 `CloseableThreadContext.putAll(map)` 搭配 try-with-resources，在離開時復原被覆寫的值。（[SLF4J MDC](https://www.slf4j.org/apidocs/org/slf4j/MDC.html)、[Log4j 2 Thread Context](https://logging.apache.org/log4j/2.x/manual/thread-context.html)）

以下兩段為第三方 SLF4J MDC 片段，需 `slf4j-api`，未納入本庫 `examples` 編譯。兩例均假設 `innerId` 是已驗證的字串，`work` 是本次要執行的 `Runnable`。

外層已有 `operationId` 時，直接用 `MDC.putCloseable` 覆寫，關閉後會移除該鍵：

```java
try (MDC.MDCCloseable ignored = MDC.putCloseable("operationId", innerId)) {
    work.run();
}
```

須保存外層脈絡，在 `finally` 復原；若進入前沒有脈絡則清除：

```java
Map<String, String> previous = MDC.getCopyOfContextMap();
try {
    MDC.put("operationId", innerId);
    work.run();
} finally {
    if (previous == null) {
        MDC.clear();
    } else {
        MDC.setContextMap(previous);
    }
}
```

## 驗收要求

共同驗收與 Java 語言增量均須經實際採用的 Java 型別、API、版本與框架銜接路徑執行，不因引用共通驗收而略過。依受影響契約選擇案例，測試層級及證據依[共通測試策略](../../../quality/testing.md#test-levels-and-cases)與[規範驗證](../../../quality/rule-verification.md#verification-coverage)。

### 共同驗收

- [可觀測性驗收](../../../quality/observability.md#acceptance)。

### Java 語言增量驗收

| 對應要求 | 語言增量驗收 |
| --- | --- |
| [日誌入口](#java-logger-declaration) | 檢查函式庫發布相依與產物，以應用程式選定的提供者擷取事件，核對類別或具名通道的 Logger 名稱。CLI 的 stdout／stderr 契約內容須可獨立擷取。使用 SLF4J 時檢查啟動無 NOP 或多重綁定警告，並從實際相依套件（如使用 JUL 的函式庫）發出事件，確認同一收集端只收到一次。 |
| [訊息求值](#java-log-arguments) | 以計次測試替身觀察昂貴參數；停用該層級時須為零次，啟用時核對實際輸出的格式值及順序。 |
| [例外堆疊](#java-log-throwable)與[層級](#java-log-levels) | 讓帶有安全原因鏈的技術故障穿過兩層，在收集端確認只出現一筆故障事件，核對層級、操作識別碼、例外型別與原始呼叫位置的堆疊。例外含敏感值時，改驗安全診斷表示的錯誤代碼與可安全保留的原始呼叫位置。另觸發預期業務拒絕，確認未產生 ERROR。 |
| [安全欄位](#java-log-safe-fields) | 使用合成敏感值測試物件參數、例外、cause 與 suppressed 例外，確認輸出無該值；將含 CR、LF 與控制字元的外部追蹤識別碼送到 MDC 或 ThreadContext 入口，確認輸入被拒絕。另以允許文字欄位測試輸出編碼，確認收集端只解析出一筆事件。 |
| [診斷脈絡](#java-log-context) | 在同一工作執行緒依序執行兩項不同識別碼的工作，讓第一項在巢狀脈絡內失敗，核對內外層、第二項與後續無脈絡工作的每筆紀錄；專案採用的非同步階段亦須走相同驗證路徑。 |

既有程式碼依[漸進採用](../../../workflow/rule-governance.md#gradual-adoption)處理，必要例外依[例外核准](../../../workflow/rule-governance.md#exception-approval)辦理。
