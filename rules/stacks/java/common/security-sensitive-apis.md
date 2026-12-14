# Java 安全敏感 API

本文件只維護 Java 的具體要求；引用的共通規範同樣具有約束力。

本文件承接安全共通規範的[輸入、輸出與反序列化](../../../quality/security.md#input-output-and-deserialization)與[檔案上傳與交付](../../../quality/security.md#file-upload-and-delivery)，規範 Java 解析器、系統資源與密碼學 API。授權、身分與資料分類仍依共通規範辦理。

## 資料讀取與查詢

<a id="java-native-input"></a>

### 原生物件串流的信任邊界

依[輸入、輸出與反序列化](../../../quality/security.md#input-output-and-deserialization)執行。禁止將不受信資料送入 `ObjectInputStream`。先在串流外確認來源與完整性，再決定是否開啟物件串流。`java.beans.XMLDecoder` 可依 XML 內容建立物件與呼叫方法，也禁止處理不受信資料；物件串流過濾器不適用於此 API。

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

- Java 8：Oracle JDK 8u121 起支援以 `jdk.serialFilter` 設定 JVM 層過濾條件，須確認實際發行商與更新版支援並套用。無可用過濾機制時停用原生還原路徑。逐串流設定使用的 `sun.misc.ObjectInputFilter` 屬內部 API，依[JDK 內部實作與存取限制](version-policy.md#java-jdk-internals)辦理。8u311 起另回補以屬性設定過濾器工廠的子集。（[8u121 發行說明](https://www.oracle.com/java/technologies/javase/8u121-relnotes.html)、[8u311 發行說明](https://www.oracle.com/java/technologies/javase/8u311-relnotes.html)）
- Java 11：可用 Java 9 引入的標準 `java.io.ObjectInputFilter` 與 `ObjectInputStream.setObjectInputFilter`。設定個別串流時須保留適用的 JVM 限制。Oracle JDK 11.0.13 起也可用屬性設定過濾器工廠。（[JEP 290](https://openjdk.org/jeps/290)、[11.0.13 發行說明](https://www.oracle.com/java/technologies/javase/11-0-13-relnotes.html)）
- Java 17 起：可用 `jdk.serialFilterFactory` 或 `ObjectInputFilter.Config.setSerialFilterFactory` 依執行脈絡選擇或組合過濾器，可用 `ObjectInputFilter.merge` 保留任一過濾器的拒絕結果，以 `rejectUndecidedClass` 拒絕未判定的類別，並核對串流實際採用的限制。（[JEP 415](https://openjdk.org/jeps/415)）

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

DOM、SAX、Transformer 與 Schema 工廠須明確以 `setFeature(FEATURE_SECURE_PROCESSING, true)` 啟用安全處理。JDK 內建實作明確啟用此旗標時，預設會限制外部存取，仍可處理內部 DTD 與實體；其他提供者的限制須個別驗證。StAX 使用自身屬性。XPath 遇到不受信 XML 時，須先由已設定的 `DocumentBuilder` 解析為 DOM，再對節點求值。禁止直接呼叫會自行解析 `InputSource` 的 `XPath.evaluate` 或 `XPathExpression.evaluate` 多載。[JAXP 安全指南](https://docs.oracle.com/en/java/javase/21/security/java-api-xml-processing-jaxp-security-guide.html)

**違反**

```java
import javax.xml.parsers.*;
class Example {
    DocumentBuilder parser() throws ParserConfigurationException {
        DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
        // JDK 內建解析器只啟用安全處理時，仍接受 DOCTYPE 並可展開內部實體。
        factory.setFeature(javax.xml.XMLConstants.FEATURE_SECURE_PROCESSING, true);
        return factory.newDocumentBuilder();
    }
}
```

**符合**

```java
import javax.xml.XMLConstants;
import javax.xml.parsers.*;
import javax.xml.transform.*;
import javax.xml.transform.sax.SAXSource;
import org.xml.sax.InputSource;
import org.xml.sax.SAXException;

class Example {
    DocumentBuilder parser() throws ParserConfigurationException {
        DocumentBuilderFactory factory = DocumentBuilderFactory.newInstance();
        factory.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
        factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
        factory.setXIncludeAware(false);
        factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
        factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_SCHEMA, "");
        return factory.newDocumentBuilder();
    }

    void copy(InputStream xml, Result result)
            throws ParserConfigurationException, SAXException, TransformerException {
        SAXParserFactory sax = SAXParserFactory.newInstance();
        sax.setNamespaceAware(true);
        sax.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
        sax.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
        sax.setXIncludeAware(false);
        SAXParser parser = sax.newSAXParser();
        parser.setProperty(XMLConstants.ACCESS_EXTERNAL_DTD, "");
        parser.setProperty(XMLConstants.ACCESS_EXTERNAL_SCHEMA, "");
        SAXSource source = new SAXSource(parser.getXMLReader(), new InputSource(xml));

        TransformerFactory factory = TransformerFactory.newInstance();
        factory.setFeature(XMLConstants.FEATURE_SECURE_PROCESSING, true);
        factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_DTD, "");
        factory.setAttribute(XMLConstants.ACCESS_EXTERNAL_STYLESHEET, "");
        factory.newTransformer().transform(source, result);
    }
}
```

<a id="java-jdbc-binding"></a>

### JDBC 查詢值與識別字

依[輸入、輸出與反序列化](../../../quality/security.md#input-output-and-deserialization)執行。JDBC 須以 `PreparedStatement` 的 `?` 佔位符搭配對應型別的 setter 綁定不受信值，禁止先拼接值再呼叫 `prepareStatement`。佔位符不能代表表名、排序欄位或方向，這些位置須使用允許清單映射出的固定 SQL 片段。JPA、JdbcTemplate 等框架的參數機制由 Framework 規範維護。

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

依[輸入、輸出與反序列化](../../../quality/security.md#input-output-and-deserialization)執行。`ProcessBuilder` 的命令清單須以可信執行檔為首項，每個引數各占一項。禁止經 `sh -c`、`cmd /c` 或同類直譯器拼接不受信資料。目標程式支援時，可用 `--` 分隔選項與資料。Windows 會將清單重組為命令列，須依目標程式的解析規則驗證引數邊界；禁止以不受信引數執行 `.bat`／`.cmd` 批次檔。`Runtime.exec(String)` 會依空白切字，不得以自行加引號保存引數邊界。

使用管線時須同步安排讀取或重新導向標準輸出與錯誤輸出，限制保留量；不再供應輸入時關閉子程序的標準輸入。禁止先無限等待子程序，再排空可能塞滿的管線。`waitFor(timeout, unit)` 回傳 `false` 時須終止並在期限內確認停止，必要時使用 `destroyForcibly()` 並處理仍未終止的結果。正常結束後依程式契約判讀結束碼。中斷與清理依[例外與資源管理](exceptions-and-resources.md#java-interruption)，期限依[等待期限與逾時處置](concurrency-and-async.md#java-deadline-budget)。若命令會啟動其他程序，須另處理其生命週期；終止直接子程序不會連帶終止整棵程序樹。

**版本差異**

- Java 8：無 `ProcessHandle` 或 `ProcessBuilder.Redirect.DISCARD`。不保留的輸出可持續讀取後丟棄；需控制整棵程序樹時使用作業系統的程序群組或等效機制。（[Java 8 Process](https://docs.oracle.com/javase/8/docs/api/java/lang/Process.html)）
- Java 11：可使用 Java 9 引入的 `Redirect.DISCARD` 丟棄輸出，以及 `ProcessHandle.descendants()` 取得當下的後代程序快照；列舉後仍可能產生新程序。（[Redirect API](https://docs.oracle.com/en/java/javase/11/docs/api/java.base/java/lang/ProcessBuilder.Redirect.html)、[ProcessHandle API](https://docs.oracle.com/en/java/javase/11/docs/api/java.base/java/lang/ProcessHandle.html)）
- Java 17 起：沿用相同 API，仍須依程序所有權確認實際終止。

<a id="java-file-containment"></a>

### 路徑邊界、解壓與暫存檔

依[檔案上傳與交付](../../../quality/security.md#file-upload-and-delivery)執行。處理不受信檔名時，先拒絕含根或磁碟機前綴的路徑，再以正規化的可信絕對基底 `base` 計算 `base.resolve(name).normalize()`。須以 `Path.startsWith(base)` 按路徑元件檢查結果，檔案用途另拒絕基底本身。

`normalize()` 不會解析符號連結。讀取既存檔案時須對基底與目標取 `toRealPath()` 再比較，且開啟經核對的路徑。新檔不存在時須檢查既存父目錄的實體路徑，以 `CREATE_NEW` 建立末端檔案。檢查後若其他寫入者可替換路徑元件，兩次路徑查詢之間仍有競態；須改在排除不可信寫入者的私有目錄操作，或以支援的 `SecureDirectoryStream` 從可信目錄逐層相對開啟並禁止跟隨連結。

解壓時須對每個 `ZipEntry.getName()` 套用相同檢查以防 Zip Slip。解壓目錄須受控，禁止透過既存或封存內建立的連結繞過邊界。讀取項目時依[檔案上傳與交付](../../../quality/security.md#file-upload-and-delivery)限制實際展開量。

暫存檔及目錄須分別以 `Files.createTempFile`、`Files.createTempDirectory` 原子建立。JDK 內建 POSIX 提供者預設僅擁有者可存取，指定建立屬性時不得放寬。可使用共用暫存目錄，但須確認其他使用者無法替換所建立的項目，非 POSIX 平台另核對 ACL 及繼承權限。禁止以 `java.io.File.createTempFile` 建立含敏感內容的檔案，也禁止先建檔、刪除，再建立同名目錄。使用完畢依[資源所有權](exceptions-and-resources.md#java-resource-management)清除。

下例在其他使用者無法更動的基底目錄中解析既存檔案。

**違反**

```java
class Example {
    Path existing(Path root, Path name) {
        Path target = root.resolve(name).normalize();
        if (!target.toString().startsWith(root.toString())) {
            throw new IllegalArgumentException("檔案路徑超出範圍");
        }
        return target;
    }
}
```

**符合**

```java
class Example {
    Path existing(Path root, Path name) throws IOException {
        if (name.getRoot() != null) {
            throw new IllegalArgumentException("須使用相對路徑");
        }
        Path base = root.toRealPath();
        Path target = base.resolve(name).normalize();
        requireChild(base, target);
        Path real = target.toRealPath();
        requireChild(base, real);
        return real;
    }

    private void requireChild(Path base, Path target) {
        if (target.equals(base) || !target.startsWith(base)) {
            throw new IllegalArgumentException("檔案必須位於指定目錄內");
        }
    }
}
```

<a id="java-regex-input"></a>

### 正規表示式的回溯與輸入界線

將不受信文字交給 `Pattern`／`Matcher` 前，須先依欄位契約檢查長度上限。檢視模式能否在接近相符的輸入上反覆回溯，避免巢狀且重疊的量詞或重複分支造成正規表示式阻斷服務（ReDoS）。預先編譯模式只節省編譯成本，無法限制比對時間。

不受信的 pattern 不得直接傳給 `Pattern.compile`、`String.matches` 或其他接受正規表示式的 API。若輸入只代表字面文字，使用 `String.contains` 等字面 API，或將其以 `Pattern.quote` 處理後再嵌入受控模式。若 `String.replaceAll` 或 `Matcher.appendReplacement` 的替換值是字面資料，須以 `Matcher.quoteReplacement` 處理，避免把美元符號或反斜線解讀為群組引用或跳脫。

功能契約必須接受使用者模式時，須依[例外核准](../../../workflow/rule-governance.md#exception-approval)限定模式語法、模式與輸入長度，以及編譯與比對的資源預算。採用有可驗證時間上界的引擎或語法子集，或隔離於可強制終止的程序；僅對呼叫端設定等待逾時無法保證比對停止。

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

安全用途需要隨機值時，包括 token、密碼重設碼、隨機 nonce 與 salt，必須使用 `SecureRandom`。禁止使用 `Random`、`Math.random()`、`ThreadLocalRandom` 或 `SplittableRandom`。應讓提供者自行取得種子，不得以固定值、時間戳或其他可預測資料初始化安全亂數來源。輸出長度與允許猜測次數依用途決定。Java 17 的 `RandomGenerator.getDefault()` 與透過 `RandomGeneratorFactory` 取得的一般亂數實作也不得用於安全用途。一般採用 `new SecureRandom()`；選用 `getInstanceStrong()` 前須確認用途與提供者，並評估熵來源阻塞對呼叫路徑的影響。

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

機密不得出現在 `toString()`、例外訊息及日誌引數中，包含自動產生的字串表示。欄位選擇依[診斷字串與交換格式](value-objects.md#java-diagnostic-representation)。日誌參數、例外鏈與輸出編碼依[敏感欄位與日誌注入](logging.md#java-log-safe-fields)。

比對固定長度的驗證摘要或 MAC 時，須採用 `MessageDigest.isEqual(expected, supplied)`，以可信的固定長度預期值為第一引數，先依公開格式拒絕長度錯誤的輸入。此常數時間比較的目的在於避免依首個相異位元組的位置提前返回，不保證整條驗證流程耗時固定。[MessageDigest API](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/security/MessageDigest.html#isEqual(byte%5B%5D,byte%5B%5D))

<a id="java-crypto-selection"></a>

### 加密模式與密碼衍生

密碼學操作須透過 JCA／JCE 標準 API 使用核准的提供者。呼叫 `Cipher.getInstance` 須選擇完整的演算法規格，禁止依賴 `"AES"` 或 `"RSA"` 的提供者預設。對稱區塊密碼禁止 ECB 模式；禁止 DES 與 RC4（含 ARCFOUR）。RSA 加密須使用 OAEP，禁止 PKCS#1 v1.5 加密填充。標準名稱如 `RSA/ECB/OAEPWithSHA-256AndMGF1Padding` 的 ECB 是 RSA 命名慣例，不表示使用對稱區塊密碼的 ECB 模式。使用 OAEP 時須以 `OAEPParameterSpec` 明訂雙方同意的摘要與 MGF1 參數。此要求適用於加密填充，簽章另依簽章演算法規格。

禁止以 MD5 或 SHA-1 提供需抗碰撞的摘要，例如數位簽章或憑證摘要。新設計不得採用 HMAC-MD5 或 HMAC-SHA1。既有外部協定明定其中一種演算法且必須互通時，須依[例外核准](../../../workflow/rule-governance.md#exception-approval)記錄範圍與退場條件。

對稱加密須同時保護密文完整性，優先使用 AEAD，例如 `AES/GCM/NoPadding`。同一金鑰下，每次 GCM 加密必須使用不同 IV，配置須涵蓋多執行個體與重啟；使用隨機 IV 時須依每把金鑰的用量限制碰撞風險。GCM 預設採 12 位元組 IV 與 128 位元標籤。`GCMParameterSpec(tLen, iv)` 的 `tLen` 單位為位元，偏離上述長度須核對演算法規格、提供者與協定並記錄理由。解密須待 `doFinal` 成功驗證標籤後才可交付明文，禁止將 `CipherInputStream` 或分段 `update` 所得資料提前用於業務處理。[GCMParameterSpec API](https://docs.oracle.com/en/java/javase/17/docs/api/java.base/javax/crypto/spec/GCMParameterSpec.html)、[NIST SP 800-38D](https://csrc.nist.gov/pubs/sp/800/38/d/final)

既有協定必須使用 CBC 或 CTR 時，須以獨立的加密金鑰與 MAC 金鑰做 Encrypt-then-MAC，驗證範圍須涵蓋 IV／nonce、密文及影響解讀的標頭。須先依[驗證值比較](#java-secret-handling)比對 MAC，驗證失敗即停止，成功才可解密。CBC 的 IV 須以 `SecureRandom` 產生且不可預測；CTR 在同一金鑰下不得重用 nonce 或讓計數器區間重疊。

儲存密碼時禁止直接呼叫 `MessageDigest.digest`，即使加鹽也不可取代專用密碼雜湊。採用 PBKDF2 時須透過 `SecretKeyFactory` 與 `PBEKeySpec` 指定核准的 PRF、每筆獨立隨機 salt 與成本參數。金鑰長度與衍生成本由專案依演算法規格與風險決定。密碼保存與輪替依[秘密與憑據](../../../quality/security.md#secrets-and-credentials)。

**違反**

```java
import javax.crypto.Cipher;
import javax.crypto.SecretKey;
import java.security.GeneralSecurityException;
class Example {
    byte[] encrypt(SecretKey key, byte[] data) throws GeneralSecurityException {
        Cipher cipher = Cipher.getInstance("AES");
        cipher.init(Cipher.ENCRYPT_MODE, key);
        return cipher.doFinal(data);
    }
}
```

**符合**

```java
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import javax.crypto.Cipher;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

class Example {
    private final SecureRandom random = new SecureRandom();

    // 呼叫端管理每把金鑰的使用量；輸出格式為固定長度 IV，後接密文與標籤。
    byte[] encrypt(SecretKey key, byte[] data) throws GeneralSecurityException {
        byte[] iv = new byte[12];
        random.nextBytes(iv);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, key, new GCMParameterSpec(128, iv));
        byte[] sealed = cipher.doFinal(data);
        return java.nio.ByteBuffer.allocate(Math.addExact(iv.length, sealed.length))
                .put(iv).put(sealed).array();
    }
}
```

**版本差異**

- Java 8：JDK 內建提供者可使用 AES-GCM，配置 IV 與標籤時沿用上述要求。（[Java 8 SunJCE 演算法](https://docs.oracle.com/javase/8/docs/technotes/guides/security/SunProviders.html)）
- Java 11：SunJCE 自此版起也提供 AEAD 演算法 `ChaCha20-Poly1305`，同一金鑰下每次加密須使用唯一 nonce。（[JEP 329](https://openjdk.org/jeps/329)）
- Java 17 起：SunJCE 對上述兩種 AEAD 演算法的支援與 Java 11 相同。

## 驗收要求

共同驗收與 Java 語言增量均須經實際採用的 Java 型別、API、版本與框架銜接路徑執行，不因引用共通驗收而略過。依實際 JDK、提供者與作業系統選擇下列案例。

### 共同驗收

- [安全共通規範的驗收案例](../../../quality/security.md#acceptance)。

### Java 語言增量驗收

| 對應要求 | 語言增量驗收 |
| --- | --- |
| <a id="acceptance-java-native-input"></a>[原生物件串流的信任邊界](#java-native-input) | 核對不受信來源在建立串流前遭拒，受控資料可還原，契約外類別及超限的物件圖遭拒。 |
| <a id="acceptance-java-xml-factories"></a>[XML 解析與外部資源](#java-xml-factories) | 經實際解析、XPath、驗證與轉換入口處理含 DTD 及外部參照的測試資料，核對未載入實體、未讀取外部資源，且必要設定失敗時入口停止。 |
| <a id="acceptance-java-jdbc-binding"></a>[JDBC 查詢值與識別字](#java-jdbc-binding) | 以含單引號的合法資料驗證查詢結果，並確認未知排序選項在送出 SQL 前遭拒。 |
| <a id="acceptance-java-process-arguments"></a>[外部程式的參數與終止](#java-process-arguments) | 以含空白的合法引數核對邊界，並驗證輸出量大、逾時及非成功結束碼時的處置。 |
| <a id="acceptance-java-file-containment"></a>[路徑邊界、解壓與暫存檔](#java-file-containment) | 測試同前綴的相鄰目錄、絕對路徑、上層目錄與連結，確認每個解壓項目均受限，並檢查暫存檔建立時的權限及敏感檔案未經 `File.createTempFile` 建立。 |
| <a id="acceptance-java-regex-input"></a>[正規表示式的回溯與輸入界線](#java-regex-input) | 核對長度檢查先於比對，以含模式特殊字元的字面查詢及接近相符的上限長度資料驗證結果與耗時。 |
| <a id="acceptance-java-secure-random"></a>[安全用途的亂數來源](#java-secure-random) | 追查正式發碼與 salt 的產生路徑，核對亂數來源與初始化方式，避免以少量樣本未重複推論安全。 |
| <a id="acceptance-java-secret-handling"></a>[密碼緩衝區與驗證值比較](#java-secret-handling) | 驗證成功與失敗後緩衝區均清除，檢查診斷輸出與固定長度驗證值的實際比較入口。 |
| <a id="acceptance-java-crypto-selection"></a>[加密模式與密碼衍生](#java-crypto-selection) | 核對 transformation、每把金鑰的 IV 配置與每筆密碼的 salt／成本，確認 RSA 加密採明訂參數的 OAEP，GCM 標籤不符時不交付明文。CBC／CTR 相容路徑須驗證竄改 IV 或密文時 MAC 檢查失敗且未啟動解密。 |
