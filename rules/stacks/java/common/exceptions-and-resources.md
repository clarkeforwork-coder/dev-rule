# Java 例外與資源管理

本文件只維護 Java 的具體要求；引用的共通規範同樣具有約束力。

本文件承接[錯誤處理](../../../coding/error-handling.md)，定義 Java 例外傳遞、中斷及資源生命週期的共同要求。預期業務失敗依[狀態與結果建模](states-and-results.md)使用明確結果型別；元件建立及延遲讀取的所有權另依[類別、介面與物件建立](classes-and-construction.md)與[集合與資料所有權](collections-and-ownership.md)。

## 例外契約與捕捉責任

<a id="java-exception-classification"></a>

### 明確的故障分類

例外型別須能表達契約所需的故障分類，避免無必要的籠統宣告或拋出，例如一律使用 `throws Exception` 或沒有明確語意的 `RuntimeException`。既有標準或第三方例外足以表達且符合架構隔離時，不強制自訂例外。需要邊界轉換時，須保留原始原因，不改變故障語意，也不將預期業務失敗改用例外表示。

**違反**

```java
// 已知只有讀取故障，卻以籠統的 Exception 宣告契約。
class Example {
    String read(Path path) throws Exception {
        return Files.readString(path);
    }
}
```

**符合**

```java
// 使用 IOException 明確表達讀取的技術故障。
class Example {
    String read(Path path) throws IOException {
        return Files.readString(path);
    }
}
```

**版本差異**

- Java 8：沒有 `Files.readString`（Java 11 引入），以 `Files.readAllBytes` 搭配 UTF-8 `CharsetDecoder` 維持同一保證；解碼器預設回報無效輸入，仍須以 `IOException` 表達讀取或解碼故障。（[`Files.readString` API `@since 11`](https://docs.oracle.com/en/java/javase/11/docs/api/java.base/java/nio/file/Files.html#readString(java.nio.file.Path))、[`CharsetDecoder` API `@since 1.4`](https://docs.oracle.com/javase/8/docs/api/java/nio/charset/CharsetDecoder.html)）

**符合（Java 8）**

```java
import java.nio.ByteBuffer;
// 使用 IOException 明確表達讀取的技術故障。
class Example {
    String read(Path path) throws IOException {
        return StandardCharsets.UTF_8.newDecoder()
                .decode(ByteBuffer.wrap(Files.readAllBytes(path))).toString();
    }
}
```

<a id="java-checked-unchecked"></a>

### Checked 與 Unchecked 的選擇

須依故障語意及呼叫端的處理責任選擇，同類契約維持一致慣例。需要呼叫端明確處置或向上宣告的技術故障可使用 Checked Exception；由統一入口處理的故障或程式缺陷，可使用適當的 Unchecked Exception。不得只為省略宣告或捕捉而任意轉換，也不得僅依例外是否受編譯器檢查，就判定能否恢復或重試。

**違反**

```java
// 呼叫端須明確處置讀取故障，卻僅為省略宣告而轉成未受檢查例外。
class Example {
    String read(Path path) {
        try { return Files.readString(path); }
        catch (IOException failure) { throw new UncheckedIOException(failure); }
    }
    void display(Path path, Consumer<IOException> reportFailure) {
        try { System.out.println(read(path)); }
        catch (UncheckedIOException failure) { reportFailure.accept(failure.getCause()); }
    }
}
```

**符合**

```java
// 讀取故障維持受檢查契約，呼叫端明確捕捉並交給故障處置元件。
class Example {
    String read(Path path) throws IOException {
        return Files.readString(path);
    }
    void display(Path path, Consumer<IOException> reportFailure) {
        try { System.out.println(read(path)); }
        catch (IOException failure) { reportFailure.accept(failure); }
    }
}
```

**版本差異**

- Java 8：沒有 `Files.readString`（Java 11 引入），以 `Files.readAllBytes` 搭配 UTF-8 `CharsetDecoder` 維持同一保證；解碼器預設回報無效輸入，仍須保留受檢查契約並交由呼叫端明確處置。（[`Files.readString` API `@since 11`](https://docs.oracle.com/en/java/javase/11/docs/api/java.base/java/nio/file/Files.html#readString(java.nio.file.Path))、[`CharsetDecoder` API `@since 1.4`](https://docs.oracle.com/javase/8/docs/api/java/nio/charset/CharsetDecoder.html)）

**符合（Java 8）**

```java
import java.nio.ByteBuffer;
// 讀取故障維持受檢查契約，呼叫端明確捕捉並交給故障處置元件。
class Example {
    String read(Path path) throws IOException {
        return StandardCharsets.UTF_8.newDecoder()
                .decode(ByteBuffer.wrap(Files.readAllBytes(path))).toString();
    }
    void display(Path path, Consumer<IOException> reportFailure) {
        try { System.out.println(read(path)); }
        catch (IOException failure) { reportFailure.accept(failure); }
    }
}
```

<a id="java-catch-scope"></a>

### 捕捉範圍與處置相符

優先捕捉具體例外並縮小 `try` 範圍，不得將不同來源的故障一律轉成同一業務結果。最外層入口可依責任統一處理尚未處理的例外，但仍須保留分類，不得假裝恢復成功。不得以廣泛捕捉 `Throwable` 或 `Error` 掩蓋嚴重故障並繼續操作。

**違反**

```java
// 廣泛捕捉把讀取故障與格式錯誤都當成檔案不存在。
class Example {
    Optional<Integer> read(Path path) {
        try {
            return Optional.of(Integer.parseInt(Files.readString(path).trim()));
        } catch (Exception failure) {
            return Optional.empty();
        }
    }
}
```

**符合**

```java
// 僅將檔案不存在轉為缺值，其餘故障依原分類傳遞。
class Example {
    Optional<Integer> read(Path path) throws IOException {
        String value;
        try {
            value = Files.readString(path);
        } catch (NoSuchFileException failure) {
            return Optional.empty();
        }
        return Optional.of(Integer.parseInt(value.trim()));
    }
}
```

**版本差異**

- Java 8：沒有 `Files.readString`（Java 11 引入），以 `Files.readAllBytes` 搭配 UTF-8 `CharsetDecoder` 維持同一保證；解碼器預設回報無效輸入，仍須只將 `NoSuchFileException` 轉成缺值，其餘故障依原分類傳遞。（[`Files.readString` API `@since 11`](https://docs.oracle.com/en/java/javase/11/docs/api/java.base/java/nio/file/Files.html#readString(java.nio.file.Path))、[`CharsetDecoder` API `@since 1.4`](https://docs.oracle.com/javase/8/docs/api/java/nio/charset/CharsetDecoder.html)）

**符合（Java 8）**

```java
import java.nio.ByteBuffer;
// 僅將檔案不存在轉為缺值，其餘故障依原分類傳遞。
class Example {
    Optional<Integer> read(Path path) throws IOException {
        String value;
        try {
            value = StandardCharsets.UTF_8.newDecoder()
                .decode(ByteBuffer.wrap(Files.readAllBytes(path))).toString();
        } catch (NoSuchFileException failure) {
            return Optional.empty();
        }
        return Optional.of(Integer.parseInt(value.trim()));
    }
}
```

<a id="java-interruption"></a>

### 保留中斷意圖

`InterruptedException` 須依呼叫契約向上傳遞；無法傳遞而在本層捕捉時，須恢復中斷旗標並停止或依明確取消契約處理。不得吞掉中斷後照常執行或自動重試，必要清理不得掩蓋中斷意圖。

**違反**

```java
// 無法向上宣告中斷時吞掉例外並繼續工作。
class Example implements Runnable {
    public void run() {
        try {
            Thread.sleep(1000);
        } catch (InterruptedException failure) {
        }
        doWork();
    }
    void doWork() {}
}
```

**符合**

```java
// 無法向上宣告中斷時恢復旗標並停止工作。
class Example implements Runnable {
    public void run() {
        try {
            Thread.sleep(1000);
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            return;
        }
        doWork();
    }
    void doWork() {}
}
```

## 資源所有權與失敗清理

本組由共通規範承接的要求：[部分取得與所有權移交](../../../coding/resource-lifecycle.md#partial-acquisition)。

<a id="java-resource-management"></a>

### 優先使用語言資源管理機制

由目前操作負責關閉且支援 `AutoCloseable` 的資源，優先使用 `try-with-resources`，讓使用範圍與關閉時機對應，涵蓋正常完成及例外退出。借用或框架管理的資源依所有權契約處理，不得擅自關閉。其他生命週期須明訂可靠的釋放方式，不以垃圾回收代替必要的資源管理。

**違反**

```java
// 自行開啟的資源只在正常完成時關閉，讀取失敗會洩漏。
class Example {
    int read(Path path) throws IOException {
        InputStream input = Files.newInputStream(path);
        int value = input.read();
        input.close();
        return value;
    }
}
```

**符合**

```java
// 使用 try-with-resources 涵蓋正常完成與例外退出的關閉。
class Example {
    int read(Path path) throws IOException {
        try (InputStream input = Files.newInputStream(path)) {
            return input.read();
        }
    }
}
```

**版本差異**

- Java 8：既有資源變數須在 `try-with-resources` 中宣告別名，以維持同一關閉保證；仍須由擁有者關閉，不能因別名而接管借用資源。（[JEP 213，Java 9 引入既有變數語法](https://openjdk.org/jeps/213)）
- Java 11：可用 Java 9 起的 `try (input)` 直接管理 `final` 或 effectively final 既有變數；仍須確認關閉所有權，取得後立即進入受管理範圍。（[JEP 213](https://openjdk.org/jeps/213)）
- Java 21 起：可將自行擁有的 `ExecutorService`（Java 19 起）及 `HttpClient`（Java 21 起）納入 `try-with-resources`；仍須依整體生命週期關閉，不得在單次請求結束時關閉共享實例。（[`ExecutorService.close` API `@since 19`](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html#close())、[`HttpClient.close` API `@since 21`](https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html#close())、[`HttpClient` 關閉的 Implementation Note](https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html#closing)）

**符合（Java 8）**

```java
// 自行取得的既有資源透過別名交由 try-with-resources 關閉。
class Example {
    int read(Path path) throws IOException {
        InputStream input = Files.newInputStream(path);
        try (InputStream owned = input) {
            return owned.read();
        }
    }
}
```

**符合（Java 11）**

```java
// 自行取得的既有資源直接交由 try-with-resources 關閉。
class Example {
    int read(Path path) throws IOException {
        InputStream input = Files.newInputStream(path);
        try (input) {
            return input.read();
        }
    }
}
```

**符合（Java 21）**

```java
// 操作擁有執行器並接收工作結果，離開範圍時關閉執行器。
class Example {
    int read(Path path) throws InterruptedException, ExecutionException {
        try (ExecutorService ioExecutor = Executors.newSingleThreadExecutor()) {
            Future<Integer> result = ioExecutor.submit(() -> {
                try (InputStream input = Files.newInputStream(path)) {
                    return input.read();
                }
            });
            return result.get();
        }
    }
}
```

<a id="java-suppressed-failures"></a>

### 保留操作與清理失敗

操作與清理同時失敗時，須保留原始例外及清理例外的關係，不得覆蓋或遺失 suppressed exceptions。使用 `try-with-resources` 時須保留其記錄的清理例外，自行清理時也須維持故障關係。不得以 `finally` 中的 `return` 或其他控制流程掩蓋原結果；單獨發生的清理失敗也須依資源契約判斷完成保證與回報方式，不得默默忽略。

**違反**

```java
// finally 的清理失敗覆蓋原本的操作失敗。
class Example {
    static class Resource implements AutoCloseable {
        public void close() throws IOException { throw new IOException("清理失敗"); }
    }
    void execute() throws IOException {
        Resource resource = new Resource();
        try {
            throw new IOException("操作失敗");
        } finally {
            resource.close();
        }
    }
}
```

**符合**

```java
// try-with-resources 保留操作失敗並將清理失敗列為 suppressed。
class Example {
    static class Resource implements AutoCloseable {
        public void close() throws IOException { throw new IOException("清理失敗"); }
    }
    void execute() throws IOException {
        try (Resource resource = new Resource()) {
            throw new IOException("操作失敗");
        }
    }
}
```

**版本差異**

- Java 8：既有資源須在 `try-with-resources` 中宣告別名，以維持操作例外與 suppressed 清理例外的同一保證；仍須保留兩者關係，不改回會覆蓋原故障的 `finally`。（[JEP 213，Java 9 引入既有變數語法](https://openjdk.org/jeps/213)）
- Java 11：可用 Java 9 起的 `try (resource)` 管理 `final` 或 effectively final 既有變數；仍須保留操作失敗與 suppressed 清理失敗，語法簡化不改變故障關係。（[JEP 213](https://openjdk.org/jeps/213)）

**符合（Java 8）**

```java
// 既有資源以別名納入管理，清理失敗仍列為 suppressed。
class Example {
    static class Resource implements AutoCloseable {
        public void close() throws IOException { throw new IOException("清理失敗"); }
    }
    void execute() throws IOException {
        Resource resource = new Resource();
        try (Resource owned = resource) {
            throw new IOException("操作失敗");
        }
    }
}
```

**符合（Java 11）**

```java
// 直接使用既有資源變數，清理失敗仍列為 suppressed。
class Example {
    static class Resource implements AutoCloseable {
        public void close() throws IOException { throw new IOException("清理失敗"); }
    }
    void execute() throws IOException {
        Resource resource = new Resource();
        try (resource) {
            throw new IOException("操作失敗");
        }
    }
}
```

<a id="java-resource-close-contract"></a>

### 有效期與關閉契約

依[有效期與關閉契約的共通要求](../../../coding/resource-lifecycle.md#resource-close-contract)執行。Java `AutoCloseable` 資源不可在非同步工作仍使用時提前關閉，不無依據假設所有 `close()` 都可重複呼叫。

**違反**

```java
// 資源由提交方法關閉，非同步工作仍可能需要使用它。
class Example {
    CompletableFuture<Void> read(Path path, Executor ioExecutor) throws IOException {
        try (InputStream input = Files.newInputStream(path)) {
            return CompletableFuture.runAsync(() -> {
                try { input.read(); }
                catch (IOException failure) { throw new UncheckedIOException(failure); }
            }, ioExecutor);
        }
    }
}
```

**符合**

```java
// 非同步工作自行取得並關閉資源，回傳結果鏈讓呼叫端處置故障。
class Example {
    CompletableFuture<Void> read(Path path, Executor ioExecutor) {
        return CompletableFuture.runAsync(() -> {
            try (InputStream input = Files.newInputStream(path)) {
                input.read();
            } catch (IOException failure) {
                throw new UncheckedIOException(failure);
            }
        }, ioExecutor);
    }
}
```

**版本差異**

- Java 8：`ExecutorService` 尚未實作 `AutoCloseable`（Java 19 才加入），以擁有者在 `finally` 發出 `shutdown()` 並依契約執行 `awaitTermination`／取消及逾時回報，維持同一生命週期保證；仍須等工作停止使用資源後才釋放資源，此方式也適用 Java 11／17。（[`ExecutorService.close` API `@since 19`](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html#close())）
- Java 11：Java 11 引入的 `HttpClient` 在 Java 11／17 沒有關閉客戶端的 API，以長生命週期擁有者管理共用客戶端、追蹤請求完成並關閉回應串流，維持同一所有權保證；仍須讓資源有效期涵蓋實際使用，不能虛構 `close()` 或以丟棄參照代替必要清理。（[`HttpClient` API `@since 11`、`close` API `@since 21`](https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html#close())）
- Java 21 起：`ExecutorService.close()`（Java 19 起）與 `HttpClient.close()`（Java 21 起）會等待終止，沒有逾時參數，未消耗或關閉的 HTTP 回應串流也可能阻礙關閉；不得將 `close()` 當成有期限的取消，仍須按契約安排等待、逾時處置及資源釋放順序；執行期差異，範例不驗證。（[`ExecutorService.close` API `@since 19`](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/util/concurrent/ExecutorService.html#close())、[`HttpClient.close` API `@since 21`](https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html#close())、[`HttpClient` 關閉的 Implementation Note](https://docs.oracle.com/en/java/javase/21/docs/api/java.net.http/java/net/http/HttpClient.html#closing)）

<a id="java-failure-coverage"></a>

### 失敗路徑驗收

例外處理或資源生命週期新增及變更時，須依影響驗證故障分類、原因保留、中斷傳遞與適用的資源釋放路徑，涵蓋部分初始化及清理失敗，並確認所有權與實際使用期間一致，不僅驗證成功流程。涉及框架管理的生命週期時須驗證實際配置，不能只靠替身推定正確；不要求每個方法套用全部情境。

<a id="java-closing-requirements"></a>

## 補充要求

故障日誌與對外回應仍須遵守[日誌、稽核與可觀測性](../../../quality/observability.md#diagnostic-logging-and-tracing)及[資料契約](../../../interfaces/data-contracts.md#public-error-contract)，不因保留例外原因而直接對外揭露內部資訊。記錄故障時的 Java 多載與堆疊處理依[記錄例外與保留堆疊](logging.md#java-log-throwable)。

## 驗收要求

共同驗收與 Java 語言增量均須經實際採用的 Java 型別、API、版本與框架銜接路徑執行，不因引用共通驗收而略過。依變更影響及實際使用路徑選擇案例，測試層級及證據依[共通測試策略](../../../quality/testing.md#test-levels-and-cases)與[規範驗證](../../../quality/rule-verification.md#verification-coverage)。

### 共同驗收

- [部分取得與所有權移交](../../../coding/resource-lifecycle.md#acceptance-partial-acquisition)。
- [有效期與關閉契約](../../../coding/resource-lifecycle.md#acceptance-close-contract)。

### Java 語言增量驗收

<a id="acceptance-java-failure-coverage"></a>

依[失敗路徑驗收](#java-failure-coverage)核對本次案例涵蓋受影響的 Java 故障、中斷、部分初始化與清理路徑；依賴框架的保證須經實際生命週期驗證，不只測替身或成功流程。

| 對應要求 | 語言增量驗收 |
| --- | --- |
| <a id="acceptance-java-exception-contract"></a>[明確的故障分類](#java-exception-classification)、[Checked 與 Unchecked 的選擇](#java-checked-unchecked)、[捕捉範圍與處置相符](#java-catch-scope) | 核對 Java 例外型別、Checked／Unchecked 宣告、邊界轉換及 `try`／捕捉範圍與處置責任一致；以適用故障來源驗證業務失敗、技術故障與程式缺陷沒有混淆，包裝後仍保留原始原因。 |
| <a id="acceptance-java-interruption"></a>[保留中斷意圖](#java-interruption) | 對可中斷的 Java 操作送出中斷，確認 `InterruptedException` 依契約向上傳遞；無法傳遞時恢復中斷旗標並停止或取消。核對沒有吞掉後繼續等待、執行或重試，必要清理仍完成。 |
| <a id="acceptance-java-resource-closing"></a>[優先使用語言資源管理機制](#java-resource-management) | 以正常完成、提前退出及操作失敗路徑核對 Java 自行擁有的 `AutoCloseable`／`try-with-resources` 資源確實釋放，借用或框架管理資源未被擅自關閉；非區域生命週期有明確釋放責任，不依賴垃圾回收。 |
| <a id="acceptance-java-suppressed-failures"></a>[保留操作與清理失敗](#java-suppressed-failures) | 模擬 Java 操作與清理同時失敗，確認原始故障及 suppressed exceptions 或相應關係可追查，沒有被 `finally` 控制流程覆蓋；另驗證只有清理失敗時的完成判定與回報。 |

既有程式碼、工具限制與必要例外依[規範治理](../../../workflow/rule-governance.md)處理，不自行放寬要求。
