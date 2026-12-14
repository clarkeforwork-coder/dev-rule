# Java 程式碼格式

本文件只維護 Java 的具體要求；引用的共通規範同樣具有約束力。

## 原始碼排版與提交

<a id="java-format-output"></a>

### 統一格式輸出

Java 原始碼以本庫固定的 google-java-format AOSP 輸出為唯一排版標準，每層縮排四格。禁止手動對齊欄位或參數。審查者可要求改善命名或拆解難讀的運算，工具已決定的換行、空格與大括號位置直接交由格式檢查裁決。CI 必須阻擋輸出有差異的變更。其他規範主題的 Markdown 範例為說明各該條文而精簡，不受 JV-FM-001 約束；將片段納入專案時須套用格式。名稱及 Javadoc 內容依[命名、套件與文件](naming-packages-docs.md)。

**違反**

```java
class Invoice {
int total(int price,int tax){return price+tax;}
}
```

**符合**

```java
class Invoice {
    int total(int price, int tax) {
        return price + tax;
    }
}
```

**版本差異**

- Java 8／11：以獨立 JDK 21 執行格式工具，編譯仍使用專案宣告的語言與 API 基線。
- Java 17 起：JDK 17 建置也須另供 JDK 21 執行格式工具；Java 21 建置可共用同一 JDK。

<a id="java-format-imports"></a>

### 明列使用的 import

一般與靜態 import 都須明列使用的名稱，禁止萬用字元及未使用的 import。排序與分組由格式工具決定；它會移除未使用的明列項目，萬用字元則須開發者改寫。測試中的 JUnit 或 AssertJ 斷言同樣須明列靜態 import。

**違反**

```java
import java.util.*;
import java.time.Clock;

class InvoiceDates {
    List<String> labels() {
        return Collections.emptyList();
    }
}
```

**符合**

```java
import java.util.Collections;
import java.util.List;

class InvoiceDates {
    List<String> labels() {
        return Collections.emptyList();
    }
}
```

<a id="java-format-scope"></a>

### 排除產生碼與外部原始碼

google-java-format 不支援以 `// @formatter:off` 停用局部排版，禁止用 IDE 指令保留手工格式。產生碼應調整產生器，vendor 碼應保留上游版本。將兩者放在獨立目錄；需要排除時，列出實際目錄並註明原因與來源，保留手寫檔案及測試的格式檢查。設定方式見[格式工具入口](../../../../tools/java/format/README.md)。

<a id="java-format-adoption"></a>

### 分離排版與行為變更

純格式修改須獨立提交並分開送審。使用 squash merge 時，以專屬 PR 提交純格式變更；同一 PR 內另有行為變更時，須使用保留獨立 commit 的合併方式。既有專案先確認格式範圍與排除目錄，再以一次性純格式 commit 整理，記錄工具版本並驗證原有測試。建議將合併後主幹上實際保留的純格式 commit 完整雜湊加入 `.git-blame-ignore-revs`，供 `git blame --ignore-revs-file .git-blame-ignore-revs` 追溯。本機亦可設定 `git config blame.ignoreRevsFile .git-blame-ignore-revs`。暫時無法整批導入時，依[漸進導入](../../../workflow/rule-governance.md#gradual-adoption)只檢查相對合併基準有變動的整個檔案，記錄何時恢復全量門檻。

## 驗收要求

共同驗收與 Java 語言增量均須經實際採用的 Java 型別、API、版本與框架銜接路徑執行，不因引用共通驗收而略過。

### 共同驗收

- 依[規範驗證](../../../quality/rule-verification.md#verification-coverage)核對合併門檻與人工審查責任。

### Java 語言增量驗收

| 對應要求 | 語言增量驗收 |
| --- | --- |
| [統一格式輸出](#java-format-output)與[import](#java-format-imports) | 在實際建置入口提交排版差異及萬用字元 import，兩者均須阻擋。改用明列名稱並套用格式後須通過，再執行一次不得有差異。 |
| [排除範圍](#java-format-scope)與[導入](#java-format-adoption) | 以未修改的舊檔、已修改的手寫檔與排除目錄內的檔案驗證範圍，核對格式化提交未混入行為變更。 |
