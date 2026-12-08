# Java 安全敏感 API

本文件只維護 Java 的具體要求；引用的共通規範同樣具有約束力。

本文件承接[安全共通規範](../../../quality/security.md)，規範 Java 原生物件串流、解析器、系統資源與密碼學 API。授權、身分與敏感資料分類依共通文件辦理。

## 資料讀取與查詢

<a id="java-native-input"></a>

### 原生物件串流的信任邊界

禁止將不受信資料送入 `ObjectInputStream`。先在串流外確認來源與完整性，再決定是否開啟物件串流。檔案位於本機或資料來自內部佇列，均不足以證明內容可信。

相容既有格式而必須還原可信資料時，須在第一次讀取物件前設定有效的 `ObjectInputFilter` 或對應版本的過濾機制。依契約允許必要類別並拒絕其他類別（模式末尾以 `!*` 收尾），同時限制深度、參照數、陣列長度與已讀位元組數（`maxdepth`、`maxrefs`、`maxarray`、`maxbytes`）。過濾器只在特定讀取點觸發，例如直接編碼的字串不經類別過濾，故輸入總長須另設上限。物件欄位與還原後的不變條件依[資料還原](value-objects.md#java-value-restoration)驗證。

下例為既有日期快照建立過濾器，限制值僅示範此格式；呼叫端仍須先驗證來源、限制輸入大小，並在讀取前套用過濾器。

**違反**

```java
class Example {
    ObjectInputFilter dateSnapshotFilter() {
        // 封鎖少數類別後放行其餘類別，且沒有限制物件圖大小。
        return ObjectInputFilter.Config.createFilter("!java.util.HashMap;*");
    }
}
```

**符合**

```java
class Example {
    ObjectInputFilter dateSnapshotFilter() {
        return ObjectInputFilter.Config.createFilter(
                "maxdepth=2;maxrefs=4;maxarray=1;maxbytes=256;java.util.Date;!*");
    }
}
```

**版本差異**

- Java 8：Oracle JDK 8u121 起支援以 `jdk.serialFilter` 設定 JVM 層過濾條件，須確認實際發行商與更新版支援並套用。無可用過濾機制時停用原生還原路徑。8u311 起另回補以屬性設定過濾器工廠的子集。（[8u121 發行說明](https://www.oracle.com/java/technologies/javase/8u121-relnotes.html)、[8u311 發行說明](https://www.oracle.com/java/technologies/javase/8u311-relnotes.html)）
- Java 11：可用 Java 9 引入的標準 `java.io.ObjectInputFilter` 與 `ObjectInputStream.setObjectInputFilter`。設定個別串流時須保留適用的 JVM 限制。Oracle JDK 11.0.13 起也可用屬性設定過濾器工廠。（[JEP 290](https://openjdk.org/jeps/290)、[11.0.13 發行說明](https://www.oracle.com/java/technologies/javase/11-0-13-relnotes.html)）
- Java 17 起：可用 `jdk.serialFilterFactory` 或 `ObjectInputFilter.Config.setSerialFilterFactory` 依執行脈絡選擇或組合過濾器，須核對串流實際採用的限制。（[JEP 415](https://openjdk.org/jeps/415)）

<a id="java-xml-factories"></a>

### XML 解析與外部資源

處理不受信 XML 時，須在建立解析器前停用 DTD 處理與外部實體解析，以免發生 XXE。各工廠分別設定，必要設定遇到不支援或失敗時須停止該入口。下表的 `ACCESS_EXTERNAL_*` 與 `FEATURE_SECURE_PROCESSING` 均為 `javax.xml.XMLConstants` 常數，空字串表示禁止所有外部協定。

| 工廠 | 設定位置與要求 |
| --- | --- |
| `DocumentBuilderFactory` | 呼叫 `setFeature("http://apache.org/xml/features/disallow-doctype-decl", true)` 拒絕 DOCTYPE，並以 `setXIncludeAware(false)` 停用 XInclude。以 `setAttribute(ACCESS_EXTERNAL_DTD, "")` 及 `setAttribute(ACCESS_EXTERNAL_SCHEMA, "")` 封鎖外部來源。 |
| `SAXParserFactory` | 同樣以 `setFeature` 拒絕 DOCTYPE 並停用 XInclude。取得 `SAXParser` 後，以其 `setProperty` 將 `ACCESS_EXTERNAL_DTD`、`ACCESS_EXTERNAL_SCHEMA` 均設為空字串。 |
| `XMLInputFactory` | 以 `setProperty(XMLInputFactory.SUPPORT_DTD, false)` 停用 DTD，並設定 `XMLInputFactory.IS_SUPPORTING_EXTERNAL_ENTITIES` 為 `false`、`ACCESS_EXTERNAL_DTD` 為空字串。 |
| `TransformerFactory` | 以 `setAttribute` 將 `ACCESS_EXTERNAL_DTD`、`ACCESS_EXTERNAL_STYLESHEET` 設為空字串，限制樣式表的 import、include 與文件讀取。樣式表須來自可信來源。 |
| `SchemaFactory` | 編譯可信 schema 前，以 `setProperty` 將 `ACCESS_EXTERNAL_DTD`、`ACCESS_EXTERNAL_SCHEMA` 設為空字串，限制 schema 的 import 與 include；在實際使用的 `Validator` 上也明確設定這兩項。 |

轉換器與驗證器的外部存取限制不能拒絕內部 DTD。傳入不受信 XML 時，須使用已套用上表限制的解析器，例如用已設定的 `XMLReader` 建立 `SAXSource`。DOM／SAX 的 DOCTYPE feature URI 取決於提供者，須以部署使用的實作驗證。自訂 resolver 不得自行連線或提供未核准的來源。

DOM、SAX、Transformer 與 Schema 工廠須明確以 `setFeature(FEATURE_SECURE_PROCESSING, true)` 啟用安全處理，以套用實作的處理限制。此旗標不能單獨保證拒絕 DOCTYPE 或各種外部存取，StAX 須使用自身屬性。[JAXP 安全指南](https://docs.oracle.com/en/java/javase/21/security/java-api-xml-processing-jaxp-security-guide.html)

<a id="java-jdbc-binding"></a>

### JDBC 查詢值與識別字

使用 JDBC 時，須以 `PreparedStatement` 的 `?` 佔位符搭配相應型別的 setter 綁定不受信值，禁止先拼接值再呼叫 `prepareStatement`。佔位符只能表示值。動態表名、排序欄位與排序方向須從允許清單映射到程式內固定的 SQL 片段，拒絕未知選項。JPA、JdbcTemplate 等框架的參數機制由 Framework 規範維護。

**違反**

```java
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
class Example {
    int count(Connection db, String region) throws SQLException {
        String sql = "SELECT COUNT(*) FROM stores WHERE region = '" + region + "'";
        try (PreparedStatement query = db.prepareStatement(sql);
             ResultSet rows = query.executeQuery()) {
            rows.next();
            return rows.getInt(1);
        }
    }
}
```

**符合**

```java
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
class Example {
    int count(Connection db, String region) throws SQLException {
        String sql = "SELECT COUNT(*) FROM stores WHERE region = ?";
        try (PreparedStatement query = db.prepareStatement(sql)) {
            query.setString(1, region);
            try (ResultSet rows = query.executeQuery()) {
                rows.next();
                return rows.getInt(1);
            }
        }
    }
}
```

## 程序、檔案與文字處理

<a id="java-process-arguments"></a>

### 外部程式的參數與終止

啟動外部程式時，須以 `ProcessBuilder` 固定可信的執行檔路徑，將每個引數作為獨立清單元素傳入。禁止經 `sh -c`、`cmd /c` 或同類直譯器拼接不受信資料。須依目標程式的引數語意驗證值，防止檔名等資料成為命令選項。`Runtime.exec(String)` 會依空白切字，不具備 shell 引號分組語意，不得以自行加引號保存引數邊界。

使用管線時須同步安排讀取或重新導向標準輸出與錯誤輸出，限制保留量；不再供應輸入時關閉子程序的標準輸入。禁止先無限等待子程序，再排空可能塞滿的管線。`waitFor(timeout, unit)` 回傳 `false` 時須終止並在期限內確認停止，必要時使用 `destroyForcibly()` 並處理仍未終止的結果。正常結束後依程式契約判讀結束碼。中斷與清理依[例外與資源管理](exceptions-and-resources.md#java-interruption)，期限依[等待期限與逾時處置](concurrency-and-async.md#java-deadline-budget)。

<a id="java-file-containment"></a>

### 路徑邊界、解壓與暫存檔

處理不受信檔名時，先拒絕含根或磁碟機前綴的路徑，再以可信的絕對基底 `base` 計算 `base.resolve(name).normalize()`。須以 `Path.startsWith(base)` 按路徑元件檢查結果，檔案用途另拒絕基底本身。基底亦須正規化；不得以字串前綴判斷目錄歸屬。

`normalize()` 不會解析符號連結。讀取既存檔案時須對基底與目標取 `toRealPath()` 再比較，且開啟經核對的路徑。新檔不存在時須檢查既存父目錄的實體路徑，以 `CREATE_NEW` 建立末端檔案。檢查後若其他寫入者可替換路徑元件，兩次路徑查詢之間仍有競態；須改在排除不可信寫入者的私有目錄操作，或以支援的 `SecureDirectoryStream` 從可信目錄逐層相對開啟並禁止跟隨連結。

解壓時須對每個 `ZipEntry.getName()` 套用相同檢查以防 Zip Slip。解壓目錄須受控，禁止透過既存或封存內建立的連結繞過邊界。讀取項目時依[檔案上傳與交付](../../../quality/security.md#file-upload-and-delivery)限制實際展開量。

暫存檔須由 `Files.createTempFile` 在受控位置建立，禁止先猜檔名再開檔。建立時須限制存取權，例如 POSIX 檔案系統以 `PosixFilePermissions.asFileAttribute` 指定僅擁有者可讀寫，其他平台須確認目錄 ACL 與檔案繼承權限。使用完畢依[資源所有權](exceptions-and-resources.md#java-resource-management)清除。

<a id="java-regex-input"></a>

### 正規表示式的回溯與輸入界線

將不受信文字交給 `Pattern`／`Matcher` 前，須先依欄位契約檢查長度上限。檢視模式能否在接近相符的輸入上反覆回溯，避免巢狀且重疊的量詞或重複分支造成正規表示式阻斷服務（ReDoS）。預先編譯模式只節省編譯成本，無法限制比對時間。

不受信的 pattern 不得直接傳給 `Pattern.compile`、`String.matches` 或其他接受正規表示式的 API。若輸入只代表字面文字，使用 `String.contains` 等字面 API，或將其以 `Pattern.quote` 處理後再嵌入受控模式。

**違反**

```java
class Example {
    boolean containsLabel(String text, String label) {
        return java.util.regex.Pattern.compile(label).matcher(text).find();
    }
}
```

**符合**

```java
class Example {
    boolean containsLabel(String text, String label) {
        // 此欄位契約以 UTF-16 碼元限制長度，搜尋內容按字面比對。
        if (text.length() > 256 || label.isEmpty() || label.length() > 32) {
            throw new IllegalArgumentException("標籤搜尋長度不符");
        }
        return text.contains(label);
    }
}
```

## 憑據與密碼學

<a id="java-secure-random"></a>

### 安全用途的亂數來源

安全用途需要隨機值時，包括 token、密碼重設碼、隨機 nonce 與 salt，必須使用 `SecureRandom`。禁止使用 `Random`、`Math.random()`、`ThreadLocalRandom` 或 `SplittableRandom`。應讓提供者自行取得種子，不得以固定值、時間戳或其他可預測資料初始化安全亂數來源。輸出長度與允許猜測次數依用途決定。

**違反**

```java
class Example {
    void fillToken(byte[] token) {
        new java.util.Random().nextBytes(token);
    }
}
```

**符合**

```java
class Example {
    private final java.security.SecureRandom random = new java.security.SecureRandom();

    void fillToken(byte[] token) {
        random.nextBytes(token);
    }
}
```

<a id="java-secret-handling"></a>

### 密碼緩衝區與驗證值比較

密碼輸入優先採用可覆寫的 `char[]`，例如 `Console.readPassword()`。擁有者須在 `finally` 以 `Arrays.fill(password, '\0')` 清除陣列；若交給會複製密碼的 `PBEKeySpec`，也須在使用後呼叫 `clearPassword()`。`String` 不可變且無法主動清除，轉為陣列不會消除原字串，覆寫陣列也只能清除該份副本。

機密不得出現在 `toString()`、例外訊息及日誌引數中，包含自動產生的字串表示。欄位選擇依[診斷字串與交換格式](value-objects.md#java-diagnostic-representation)。

比對固定長度的驗證摘要或 MAC 時，須採用 `MessageDigest.isEqual(expected, supplied)`，以可信的固定長度預期值為第一引數，先依公開格式拒絕長度錯誤的輸入。此常數時間比較的目的在於避免依首個相異位元組的位置提前返回，不保證整條驗證流程耗時固定。[MessageDigest API](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/security/MessageDigest.html#isEqual(byte%5B%5D,byte%5B%5D))

<a id="java-crypto-selection"></a>

### 加密模式與密碼衍生

密碼學操作須透過 JCA／JCE 標準 API 取得專案核准的提供者實作。呼叫 `Cipher.getInstance` 時須明列演算法、模式及填充，禁止依賴僅指定 AES 時的提供者預設。禁止 ECB 模式、DES、RC4（含 ARCFOUR），以及以 MD5 或 SHA-1 達成安全目的。

使用 AEAD（例如 `AES/GCM/NoPadding`）時，同一金鑰下每次加密必須使用不同 IV。IV 配置須涵蓋多執行個體與重啟情境；採隨機 IV 時使用 `SecureRandom` 並依每把金鑰的用量限制碰撞風險。解密須待 `doFinal` 成功驗證標籤後才可交付明文，驗證失敗須丟棄結果。

儲存密碼時禁止直接呼叫 `MessageDigest.digest`，即使加鹽也不可取代專用密碼雜湊。採用 PBKDF2 時須透過 `SecretKeyFactory` 與 `PBEKeySpec` 指定核准的 PRF、每筆獨立隨機 salt 與成本參數。金鑰、IV、驗證標籤長度及衍生成本由專案依演算法規格與風險決定。密碼保存與輪替依[秘密與憑據](../../../quality/security.md#secrets-and-credentials)。

## 驗收要求

共同驗收與 Java 語言增量均須經實際採用的 Java 型別、API、版本與框架銜接路徑執行，不因引用共通驗收而略過。依實際 JDK、提供者與作業系統選擇下列案例。

### 共同驗收

- [安全共通規範的驗收案例](../../../quality/security.md#acceptance)。

### Java 語言增量驗收

| 對應要求 | 語言增量驗收 |
| --- | --- |
| <a id="acceptance-java-native-input"></a>[原生物件串流的信任邊界](#java-native-input) | 核對不受信來源在建立串流前遭拒，受控資料可還原，契約外類別及超限的物件圖遭拒。 |
| <a id="acceptance-java-xml-factories"></a>[XML 解析與外部資源](#java-xml-factories) | 經實際解析、驗證與轉換入口處理含 DTD 及外部參照的測試資料，核對未載入實體、未讀取外部資源，且必要設定失敗時入口停止。 |
| <a id="acceptance-java-jdbc-binding"></a>[JDBC 查詢值與識別字](#java-jdbc-binding) | 以含單引號的合法資料驗證查詢結果，並確認未知排序選項在送出 SQL 前遭拒。 |
| <a id="acceptance-java-process-arguments"></a>[外部程式的參數與終止](#java-process-arguments) | 以含空白的合法引數核對邊界，並驗證輸出量大、逾時及非成功結束碼時的處置。 |
| <a id="acceptance-java-file-containment"></a>[路徑邊界、解壓與暫存檔](#java-file-containment) | 測試同前綴的相鄰目錄、絕對路徑、上層目錄與連結，確認每個解壓項目均受限，並檢查暫存檔建立時的權限。 |
| <a id="acceptance-java-regex-input"></a>[正規表示式的回溯與輸入界線](#java-regex-input) | 核對長度檢查先於比對，以含模式特殊字元的字面查詢及接近相符的上限長度資料驗證結果與耗時。 |
| <a id="acceptance-java-secure-random"></a>[安全用途的亂數來源](#java-secure-random) | 追查正式發碼與 salt 的產生路徑，核對亂數來源與初始化方式，避免以少量樣本未重複推論安全。 |
| <a id="acceptance-java-secret-handling"></a>[密碼緩衝區與驗證值比較](#java-secret-handling) | 驗證成功與失敗後緩衝區均清除，檢查診斷輸出與固定長度驗證值的實際比較入口。 |
| <a id="acceptance-java-crypto-selection"></a>[加密模式與密碼衍生](#java-crypto-selection) | 核對 transformation、每把金鑰的 IV 配置與每筆密碼的 salt／成本，驗證標籤不符時不交付明文。 |
