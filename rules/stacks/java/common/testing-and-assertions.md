# Java 測試與斷言

本文件只維護 Java 的具體要求；引用的共通規範同樣具有約束力。

本文件承接[共通測試策略](../../../quality/testing.md)，說明 Java 測試框架選擇、斷言、測試資料及執行隔離的要求。

## 測試框架與斷言

<a id="java-test-framework"></a>

### 測試框架與案例發現

預設使用 JUnit 5（Jupiter），JUnit 4 僅供既有專案過渡。同一模組混用兩者前，必須記錄遷移範圍與結束條件，並確認兩套註解標記的案例都出現在建置測試報告。Maven 的 `dev-rule.test-framework` 選擇須與模組決策一致；Gradle 由專案配置測試框架。接入方式見 [Java 工具決策](../../../../docs/decisions/0005-java-tooling.md)與[工具說明](../../../../tools/java/README.md)。

JUnit 5 的執行環境最低為 Java 8。Java 8 專案可直接使用 Jupiter 註解與 Lambda 斷言，測試資料及測試依賴仍須相容於實際測試 JDK。見 [JUnit 5 支援版本](https://docs.junit.org/5.12.2/user-guide/#overview-java-versions)。

<a id="java-test-value-assertions"></a>

### 以具體斷言比對結果

每個測試案例必須有能使錯誤結果失敗的斷言，可委派給共用斷言方法。須依契約選擇具體斷言，例如用 `assertEquals(expected, actual)` 比對值、用 `assertArrayEquals` 比對陣列內容；不得以 `assertTrue(expected.equals(actual))` 隱藏預期值與實際值。回傳布林值的業務判斷可直接用 `assertTrue` 或 `assertFalse`。禁止僅呼叫受測方法便讓案例通過。

浮點近似結果須依契約指定允許誤差，例如用 `assertEquals(expected, actual, delta)` 表達絕對誤差上限；契約要求精確相等時不得任意加入容差。`BigDecimal` 的尺度屬契約時用 `assertEquals`，僅比較數值時用 `assertEquals(0, expected.compareTo(actual))`。例如 `2.0` 與 `2.00` 在前者不相等，在後者相等。詳見 [BigDecimal 判同語意](numbers-dates-text.md#java-decimal-equivalence)。

<a id="java-test-exception-assertions"></a>

### 限定拋出例外的操作與型別

預期例外時須用 `assertThrows` 指定契約要求的型別，只將應拋出的操作放入 Lambda；測試資料須在 Lambda 外建立，以免準備階段的例外使案例誤過。`assertThrows` 接受指定型別及其子型別；契約限定確切型別時，須比對回傳例外的 `getClass()`，或使用 Jupiter 的 `assertThrowsExactly`。

訊息或原因屬契約時，須對回傳例外檢查相應部分。例如轉譯失敗必須保留原始原因時，可用 `assertSame(original, thrown.getCause())`。禁止只捕捉例外而不斷言；Jupiter 案例不得使用 `try { …; fail(); } catch (...) { … }` 驗證預期例外。例外轉譯契約見[明確的故障分類](exceptions-and-resources.md#java-exception-classification)。

## 測試資料與依賴

<a id="java-test-parameterized-cases"></a>

### 具名參數案例與邊界值

同一契約以多組資料驗證時，預設使用 `@ParameterizedTest`。單一輸入可用 `@ValueSource`，輸入與預期值成對可用 `@CsvSource`，須建立領域物件時可用 `@MethodSource`。資料列須提供可獨立核對的預期結果；顯示名稱須能辨識失敗的輸入或情境。依[層級與案例選擇](../../../quality/testing.md#test-levels-and-cases)選取適用邊界，例如數量至少為 1 時，應分別驗證 0、1 與 2。

例如庫存服務的最低可接受數量為 1 時，以下 Jupiter 測試片段讓報告直接顯示失敗的邊界。

```java
@ParameterizedTest(name = "{0}（數量 {1}）")
@CsvSource({"低於下限, 0, false", "恰為下限, 1, true", "高於下限, 2, true"})
void acceptsOrderQuantity(String scenario, int quantity, boolean expected) {
    assertEquals(expected, inventory.acceptsQuantity(quantity));
}
```

**版本差異**

- Java 8／11：多欄案例可由靜態方法回傳 `Stream<Arguments>`；需要具名資料型別時用一般類別。檢查不同結果型別時，先驗證 `instanceof` 再轉型並比對內容。
- Java 17 起：可用 `record` 承載一列具名案例。結果採 `sealed` 型別時，依契約列出各結果分支，可用 `instanceof` 型別模式取得資料並斷言。
- Java 21 起：可用正式的模式比對 `switch` 窮舉封閉的結果型別，並以 record 模式取出元件。每個案例仍須比對該輸入預期的分支與內容。

<a id="java-test-doubles"></a>

### 替身邊界與互動驗證

測試替身只可替換專案擁有的邊界或外部依賴，例如通知發送介面。值物件、record 與集合必須使用實例，不得 mock 其存取方法、相等行為或元素遍歷。預設驗證回傳值或狀態，例如讀取測試用儲存庫中的訂單。只有互動本身是契約時才驗證呼叫，例如訂單遭拒後不得發送通知；次數、順序與替身可證明的範圍依[斷言與替身](../../../quality/testing.md#assertions-and-doubles)。

## 執行隔離與失敗處置

<a id="java-test-controlled-execution"></a>

### 控制時間、亂數與非同步完成

驗證業務時間時須依[可控制的時間基準](numbers-dates-text.md#java-clock-source)注入時鐘，例如以 `Clock.fixed` 建立到期當下的案例。使用亂數產生案例資料時，每個案例須以固定種子建立自己的亂數來源，不得共用會隨前一案例推進的產生器。

禁止用 `Thread.sleep` 猜測非同步工作已完成。須以可控制的同步點或有期限的完成條件等待，並讓等待逾時或工作失敗使案例失敗。例如用 `Future.get(timeout, unit)` 取得工作結果再斷言；使用 `CountDownLatch.await(timeout, unit)` 時須斷言其回傳值並檢查工作結果。期限與取消依[等待期限與逾時處置](concurrency-and-async.md#java-deadline-budget)。

<a id="java-test-state-isolation"></a>

### 隔離案例狀態與執行順序

測試間不得共享可變的靜態狀態，包含以 `static final` 指向的可變集合。各案例須自行建立可變的前置資料；使用 Jupiter 的 `@TestInstance(PER_CLASS)` 時，也須防止執行個體欄位將資料帶入下一案例。案例不得依賴 `@Order` 取得其他案例留下的狀態，單獨執行及調換順序須得到相同結果。

**違反**

```java
class CartFixture {
    private static final List<String> items = new ArrayList<>();

    static List<String> cartWith(String item) {
        items.add(item);
        return items;
    }
}
```

**符合**

```java
class CartFixture {
    static List<String> cartWith(String item) {
        List<String> items = new ArrayList<>();
        items.add(item);
        return items;
    }
}
```

<a id="java-test-disabled-failures"></a>

### 停用標記與失敗追蹤

使用 Jupiter 的 `@Disabled` 或 JUnit 4 的 `@Ignore` 時，註解值必須寫明原因與可追蹤的工作項目，例如 `@Disabled("庫存沙箱停機，追蹤 INV-42")`。將案例移出合併門檻須依[案例獨立與穩定性](../../../quality/testing.md#test-independence-and-stability)處理。不得吞掉例外或斷言失敗，也不得藉由擴大可接受的例外型別、放寬誤差或刪除狀態比對讓失敗案例通過。

## 驗收要求

共同驗收與 Java 語言增量均須經實際採用的 Java 型別、API、版本與框架銜接路徑執行，不因引用共通驗收而略過。依受影響的模組、測試框架與支援版本核對案例及建置報告。

### 共同驗收

- [執行門檻與驗收](../../../quality/testing.md#execution-gates-and-acceptance)。
- [可控制的併發驗收](../../../quality/testing.md#controlled-interleaving)。

### Java 語言增量驗收

| 對應要求 | 語言增量驗收 |
| --- | --- |
| [測試框架與案例發現](#java-test-framework)、[停用標記與失敗追蹤](#java-test-disabled-failures) | 核對模組決策、測試註解與實際執行清單；混用期間兩種框架各有執行證據，停用項目能追溯原因及修復工作。 |
| [具體斷言](#java-test-value-assertions)、[例外斷言](#java-test-exception-assertions)、[參數案例](#java-test-parameterized-cases) | 選取受影響的邊界，確認回傳錯值、未拋出或拋錯型別時對應案例會失敗，報告能定位到資料列。 |
| [替身邊界](#java-test-doubles)、[控制執行](#java-test-controlled-execution)、[案例隔離](#java-test-state-isolation) | 以相同時鐘與種子單跑及換序執行，核對結果與必要的外部互動；對非同步故障與未完成情境確認測試能在期限內回報失敗。 |

既有程式碼與必要例外依[規範治理](../../../workflow/rule-governance.md)處理，不自行降低要求。
