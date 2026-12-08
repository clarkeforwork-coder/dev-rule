# Java 測試與斷言

本文件只維護 Java 的具體要求；引用的共通規範同樣具有約束力。

本文件承接[共通測試策略](../../../quality/testing.md)，說明 Java 測試框架選擇、斷言、測試資料及執行隔離的要求。

## 測試框架與斷言

<a id="java-test-framework"></a>

### 測試框架與案例發現

預設使用 JUnit 5（Jupiter），JUnit 4 僅供既有專案過渡。同一模組混用兩者前，必須記錄遷移範圍與結束條件，並確認兩套註解標記的案例都出現在建置測試報告。Maven 的 `dev-rule.test-framework` 選擇須與模組決策一致；Gradle 由專案配置測試框架。接入方式見 [Java 工具決策](../../../../docs/decisions/0005-java-tooling.md)與[工具說明](../../../../tools/java/README.md)。

**版本差異**

- Java 8／11：JUnit 5.x 最低執行版本為 Java 8，可直接使用 Jupiter 註解與 Lambda 斷言；測試依賴須相容於實際執行測試的 JDK。（[JUnit 5 支援版本](https://docs.junit.org/5.12.2/user-guide/#overview-java-versions)）
- Java 17 起：測試執行環境達到 JUnit 6 的最低版本；專案決定升級時須核對工具與測試引擎相容性。升級到 JUnit 6 時，Vintage 引擎已棄用；仍混用兩種框架的模組須訂出遷移最後一個 JUnit 4 案例並移除 Vintage 的條件。（[JUnit 6.0 發行說明](https://docs.junit.org/6.0.0/release-notes/)）

<a id="java-test-value-assertions"></a>

### 以具體斷言比對結果

每個測試案例必須有能使錯誤結果失敗的斷言，可委派給共用斷言方法。須依契約選擇具體斷言，例如用 `assertEquals(expected, actual)` 比對值、用 `assertArrayEquals` 比對陣列內容；不得以 `assertTrue(expected.equals(actual))` 隱藏預期值與實際值。回傳布林值的業務判斷可直接用 `assertTrue` 或 `assertFalse`。禁止僅呼叫受測方法便讓案例通過。

浮點近似結果須依契約指定允許誤差，例如用 `assertEquals(expected, actual, delta)` 表達絕對誤差上限；契約要求精確相等時不得任意加入容差。JUnit 4 的 `assertEquals(double, double)` 已棄用，4.13.2 的實作會直接呼叫 `fail`。legacy 案例比較近似值時須使用帶 `delta` 的多載。見 [JUnit 4.13.2 Assert 原始碼](https://github.com/junit-team/junit4/blob/r4.13.2/src/main/java/org/junit/Assert.java#L657-L670)。

`BigDecimal` 的尺度屬契約時用 `assertEquals`，僅比較數值時用 `assertEquals(expected.stripTrailingZeros(), actual.stripTrailingZeros())`，失敗時會顯示兩個正規化後的數值，可能採科學記號（例如 `100` 顯示為 `1E+2`）。例如 `2.0` 與 `2.00` 在前者不相等，在後者相等。詳見 [BigDecimal 判同語意](numbers-dates-text.md#java-decimal-equivalence)。

<a id="java-test-exception-assertions"></a>

### 限定拋出例外的操作與型別

預期例外時須用 `assertThrows` 指定契約要求的型別，只將應拋出的操作放入 Lambda；測試資料須在 Lambda 外建立，以免準備階段的例外使案例誤過。`assertThrows` 接受指定型別及其子型別；契約限定確切型別時，須比對回傳例外的 `getClass()`，或使用 Jupiter 5.8 起提供的 `assertThrowsExactly`。例如驗證 `service.submit(order)` 時，先建立 `order` 再傳入 `() -> service.submit(order)`；若將 `new Order(...)` 放進同一個 Lambda，建構時拋出的例外也會被斷言接受。見 [Jupiter 5.8 Assertions API](https://docs.junit.org/5.8.0/api/org.junit.jupiter.api/org/junit/jupiter/api/Assertions.html)。

訊息或原因屬契約時，須對回傳例外檢查相應部分。例如轉譯失敗必須保留原始原因時，可用 `assertSame(original, thrown.getCause())`。禁止只捕捉例外而不斷言，也不得使用 `try { …; fail(); } catch (...) { … }` 驗證預期例外。例外轉譯契約見[明確的故障分類](exceptions-and-resources.md#java-exception-classification)。

JUnit 4 過渡案例須使用自 4.13 起提供的 `org.junit.Assert.assertThrows`；仍使用較早版本的模組須先升級到相容版本。不得用 `@Test(expected = …)` 或 `@Rule ExpectedException` 驗證預期例外，以免把其他陳述式拋出的例外也算作目標操作的結果。見 [JUnit 4 Assert API](https://junit.org/junit4/javadoc/4.13.2/org/junit/Assert.html)。

## 測試資料與依賴

<a id="java-test-parameterized-cases"></a>

### 具名參數案例與邊界值

同一契約以多組資料驗證時，預設使用 `@ParameterizedTest`。單一輸入可用 `@ValueSource`，輸入與預期值成對可用 `@CsvSource`，須建立領域物件時可用 `@MethodSource`。資料列須提供可獨立核對的預期結果；顯示名稱須能辨識失敗的輸入或情境。依[層級與案例選擇](../../../quality/testing.md#test-levels-and-cases)選取適用邊界，例如數量至少為 1 時，應分別驗證 0、1 與 2。

以下 Jupiter 片段假設測試已建立庫存服務 `inventory`，其最低可接受數量為 1。片段需 `junit-jupiter-params`，未納入本庫 `examples` 編譯。

```java
@ParameterizedTest(name = "{0}（數量 {1}）")
@CsvSource({"低於下限, 0, false", "恰為下限, 1, true", "高於下限, 2, true"})
void acceptsOrderQuantity(String scenario, int quantity, boolean expected) {
    assertEquals(expected, inventory.acceptsQuantity(quantity));
}
```

**版本差異**

- Java 8／11：沒有 record 與 `instanceof` 型別模式；可用 `final` 類別承載案例，先檢查型別再轉型。使用 Jupiter 5.8 以上時，可用 `assertInstanceOf` 檢查型別並取得轉型後的結果，再比對內容。（[JEP 395](https://openjdk.org/jeps/395)、[JEP 394](https://openjdk.org/jeps/394)、[Jupiter 5.8 Assertions API](https://docs.junit.org/5.8.0/api/org.junit.jupiter.api/org/junit/jupiter/api/Assertions.html)）
- Java 17 起：可用 `record` 承載一列具名案例。結果採 `sealed` 型別時，依契約列出各結果分支，可用 `instanceof` 型別模式取得資料並斷言。（[JEP 395](https://openjdk.org/jeps/395)、[JEP 409](https://openjdk.org/jeps/409)、[JEP 394](https://openjdk.org/jeps/394)）
- Java 21 起：可用正式的模式比對 `switch` 窮舉封閉的結果型別，並以 record 模式取出元件。每個案例仍須比對該輸入預期的分支與內容。（[JEP 441](https://openjdk.org/jeps/441)、[JEP 440](https://openjdk.org/jeps/440)）

<a id="java-test-doubles"></a>

### 替身邊界與互動驗證

測試替身只可替換專案擁有的邊界，例如透過專案的通知發送介面模擬供應商逾時。不得直接 mock 第三方 SDK 型別；依賴 SDK 本身的行為須在經過該 SDK 的整合路徑驗證。值物件、record 與集合必須使用實例，不得 mock 其存取方法、相等行為或元素遍歷。預設驗證回傳值或狀態，例如讀取測試用儲存庫中的訂單。只有互動本身是契約時才驗證呼叫，例如訂單遭拒後不得發送通知；次數、順序與替身可證明的範圍依[斷言與替身](../../../quality/testing.md#assertions-and-doubles)。

## 執行隔離與失敗處置

<a id="java-test-controlled-execution"></a>

### 控制時間、亂數與非同步完成

驗證業務時間時須依[可控制的時間基準](numbers-dates-text.md#java-clock-source)注入時鐘，例如以 `Clock.fixed` 建立到期當下的案例。使用亂數產生資料時，預設以固定種子建立案例專屬的亂數來源。隨機化測試可每次產生種子，但須在失敗報告記錄可重播該案例的種子。受測行為若依賴亂數，須能注入其來源；案例資料不得依賴 `Math.random()`、`ThreadLocalRandom` 或跨案例共用的產生器。

禁止以 `Thread.sleep` 等待非同步結果；同步點、完成條件與等待期限依[可控制的併發驗收](concurrency-and-async.md#java-controlled-verification)。例如在測試方法內對 `future.get(timeout, unit)` 的回傳值斷言，讓逾時或工作例外直接使案例失敗。

<a id="java-test-state-isolation"></a>

### 隔離案例狀態與執行順序

測試間不得共享可變的靜態狀態，包含以 `static final` 指向的可變集合。各案例須自行建立可變的前置資料；使用 Jupiter 的 `@TestInstance(PER_CLASS)` 時，也須防止執行個體欄位將資料帶入下一案例。案例不得依賴 `@Order` 取得其他案例留下的狀態，單獨、換序及平行執行須得到相同結果。案例若須改變 JVM 系統屬性、預設 `Locale` 或時區，須保存原值，並以 `finally` 或 `@AfterEach` 在失敗時也能還原。Jupiter 平行執行時，存取同一資源的案例須以相同資源鍵宣告 `@ResourceLock`，或將改變全域設定的測試類別標記為 `@Isolated`。

例如兩個購物車案例各加入一個商品，均預期件數為 1；若測試資料共用同一份清單，第二個執行的案例會得到 2。

**違反**

```java
class CartFixture {
    private static final List<String> items = new ArrayList<>();

    static int countAfterAdding(String item) {
        items.add(item);
        return items.size();
    }
}
```

**符合**

```java
class CartFixture {
    static int countAfterAdding(String item) {
        List<String> items = new ArrayList<>();
        items.add(item);
        return items.size();
    }
}
```

<a id="java-test-disabled-failures"></a>

### 停用標記與失敗追蹤

使用 Jupiter 的 `@Disabled` 或 JUnit 4 的 `@Ignore` 時，註解值必須寫明原因與可追蹤的工作項目，例如 `@Disabled("庫存沙箱停機，追蹤 INV-42")`。將案例移出合併門檻須依[案例獨立與穩定性](../../../quality/testing.md#test-independence-and-stability)處理。使用 Jupiter `Assumptions`、條件註解（例如 `@DisabledOnOs`）或 JUnit 4 `Assume` 略過案例時，須說明實際環境限制，不得用以避開失敗。

不得吞掉例外或斷言失敗。契約仍有效時，不得藉由擴大可接受的例外型別、放寬誤差或刪除狀態比對使案例通過；承諾已變更時，依[案例維護](../../../quality/testing.md#test-maintenance)核對理由並同步更新預期。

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
| [替身邊界](#java-test-doubles)、[控制執行](#java-test-controlled-execution)、[案例隔離](#java-test-state-isolation) | 確認值物件、record 與集合使用實例。以相同時鐘與資料種子單跑及換序執行；可用 Jupiter `MethodOrderer.Random` 排列方法，記錄排序種子以重現順序。核對結果與必要的外部互動；對非同步故障與未完成情境確認測試能在期限內回報失敗。 |

既有程式碼與必要例外依[規範治理](../../../workflow/rule-governance.md)處理，不自行降低要求。
