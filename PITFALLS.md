# Graylog 7.0 Plugin Web UI - 完整坑位記錄

## 坑位一：JAR 中缺少 module.json

### 現象
```
Couldn't find module in plugin
```

### 根本原因
Graylog 7.0 通過 getResourceAsStream("/plugin.<className>.module.json") 加載插件前端資源。
這個文件由 Webpack 的 HtmlWebpackPlugin 生成，需要 graylog-plugin-web-parent POM 的 web-interface-build profile 正確激活。

### 錯誤根源
自定義 pom.xml 中的 <resources> 和 <profiles> 干擾了 parent POM 的默認行為：
- 自定義 <resources> 覆蓋了 parent POM 的 maven-resources-plugin 配置
- 自定義 frontend-maven-plugin profile 與 parent 的 web-interface-build profile 衝突

### 正確做法
```xml
<?xml version="1.0" encoding="UTF-8"?>
<project>
    <parent>
        <groupId>org.graylog.plugins</groupId>
        <artifactId>graylog-plugin-web-parent</artifactId>
        <version>7.0.0</version>
    </parent>

    <!-- 不要定義 <build><resources> -->
    <!-- 不要定義 <profiles> -->
    <!-- 完全依賴 parent POM 的 web-interface-build profile -->
    <build>
        <plugins>
            <plugin>
                <groupId>org.apache.maven.plugins</groupId>
                <artifactId>maven-compiler-plugin</artifactId>
            </plugin>
            <plugin>
                <groupId>org.apache.maven.plugins</groupId>
                <artifactId>maven-jar-plugin</artifactId>
            </plugin>
            <plugin>
                <groupId>org.apache.maven.plugins</groupId>
                <artifactId>maven-shade-plugin</artifactId>
            </plugin>
        </plugins>
    </build>
</project>
```

### 驗證
```bash
jar tf target/*.jar | grep "plugin.*module\.json"
# 預期輸出:
# plugin.com.graylog.correlation.CorrelationEnginePlugin.module.json
```

---

## 坑位二：React 雙實例問題

### 現象
```
TypeError: Cannot read properties of null (reading 'useState')
    at DashboardPage
```

### 根本原因
Webpack 的 splitChunks.cacheGroups.defaultVendors 將 React 打包進了插件 bundle。
Graylog 核心已經加載了 React，插件又加載一份，導致 hooks 上下文不一致。

### 正確配置
```javascript
// webpack.config.js
const { PluginWebpackConfig, loadBuildConfig } = require('graylog-web-plugin');

module.exports = new PluginWebpackConfig(
    __dirname,
    'com.graylog.correlation.CorrelationEnginePlugin',
    loadBuildConfig(path.resolve(__dirname, './build.config')),
    {
        optimization: {
            splitChunks: {
                chunks: 'all',
                cacheGroups: {
                    defaultVendors: false,  // 關鍵：禁用 vendor chunk
                    default: false,
                },
            },
        },
    }
);
```

### 最佳實踐
所有插件頁面組件必須使用 Class Component：
```javascript
// 正確
class DashboardPage extends React.Component {
    constructor(props) {
        super(props);
        this.state = { stats: null };
    }
    componentDidMount() { ... }
    render() { ... }
}

// 錯誤 - 禁止使用 Hooks
function DashboardPage() {
    const [stats, setStats] = useState(null);  // 會崩潰！
}
```

---

## 坑位三：前端 Props 接口錯誤

### 現象
UI 組件可以渲染但無法交互，或保存後數據為空。

### 根本原因
Graylog EventConditionForm 傳遞的 props 與標準 React 不同。

### Props 對照表

| 屬性 | 錯誤用法 | 正確用法 | 說明 |
|------|---------|---------|------|
| 配置數據 | `this.props.config` | `this.props.eventDefinition.config` | Graylog 傳遞整個 eventDefinition |
| 更新回調 | `onChange(newConfig)` | `onChange('config', newConfig)` | 第一個參數是字段名 |

### 正確代碼
```javascript
class CorrelationEngineForm extends React.Component {
    getConfig = () => {
        const { eventDefinition } = this.props;
        return (eventDefinition && eventDefinition.config) || {};
    };

    updateField = (field, value) => {
        const config = this.getConfig();
        // 關鍵：onChange(name, value) 而不是 onChange(object)
        this.props.onChange('config', { ...config, [field]: value });
    };

    render() {
        const config = this.getConfig();
        return (
            <input 
                value={config.search_within_ms || 300000}
                onChange={(e) => this.updateField('search_within_ms', parseInt(e.target.value))}
            />
        );
    }
}
```

---

## 坑位四：前後端字段名不匹配

### 現象
```
Unable to map property ruleName. 
Known properties include: search_within_ms, execute_every_ms, grouping_fields, ...
```

### 根本原因
後端使用 AutoValue + snake_case，前端使用 camelCase，兩者未正確映射。

### 字段對照表

| 前端顯示 | 前端字段名 | 後端 AutoValue | 說明 |
|---------|-----------|---------------|------|
| Comment | `comment` | `comment()` | 描述文本 |
| Sequence Type | `sequence_type` | `sequenceType()` | ANY/ORDERED/NEGATIVE |
| Search Within | `search_within_ms` | `searchWithinMs()` | 毫秒 |
| Execute Every | `execute_every_ms` | `executeEveryMs()` | 毫秒 |
| Group By | `grouping_fields` | `groupingFields()` | 字符串數組 |
| Stream Conditions | `stream_conditions` | `streamConditions()` | 結構化數組 |

### StreamCondition 結構
```javascript
stream_conditions: [
    {
        stream_id: '000000000000000000000001',
        stream_title: '',
        search_query: '*',
        threshold_type: 'more',  // more | less | exactly
        threshold: 1,
        is_negative: false,
    }
]
```

---

## 坑位五：缺少 EventProcessorParameters

### 現象
```
IOException encountered while parsing
EventProcessorParameters{type=correlation-engine-v1} not found
```

### 根本原因
Graylog 保存 Event Definition 時會創建 Job Definition，其中的 parameters 字段需要對應的 EventProcessorParametersWithTimerange 實現。

### 解決方案
```java
@AutoValue
@JsonTypeName(CorrelationEngineProcessorConfig.TYPE_NAME)
@JsonDeserialize(builder = CorrelationEngineProcessorParameters.Builder.class)
public abstract class CorrelationEngineProcessorParameters 
        implements EventProcessorParametersWithTimerange {

    @Override
    public EventProcessorParametersWithTimerange withTimerange(DateTime from, DateTime to) {
        return toBuilder().timerange(AbsoluteRange.create(from, to)).build();
    }

    public abstract Builder toBuilder();
    public static Builder builder() { return Builder.create(); }

    @AutoValue.Builder
    public static abstract class Builder 
            implements EventProcessorParametersWithTimerange.Builder<Builder> {
        @JsonCreator
        public static Builder create() {
            RelativeRange timerange;
            try {
                timerange = RelativeRange.create(3600);
            } catch (InvalidRangeParametersException e) {
                throw new RuntimeException(e);
            }
            return new AutoValue_CorrelationEngineProcessorParameters.Builder()
                    .type(CorrelationEngineProcessorConfig.TYPE_NAME)
                    .timerange(timerange);
        }
        public abstract CorrelationEngineProcessorParameters build();
    }
}
```

### 註冊
```java
registerJacksonSubtype(CorrelationEngineProcessorParameters.class,
        CorrelationEngineProcessorConfig.TYPE_NAME);
```

---

## 坑位六：loadBuildConfig 路徑變更

### 現象
```
Module not found: Error: Can't resolve 'graylog-web-plugin/lib/loadBuildConfig'
```

### 根本原因
Graylog 7.0 的 graylog-web-plugin 將 loadBuildConfig 從 lib/ 移動到 index.js 直接導出。

### 錯誤導入
```javascript
const loadBuildConfig = require('graylog-web-plugin/lib/loadBuildConfig');
```

### 正確導入
```javascript
const { loadBuildConfig, PluginWebpackConfig } = require('graylog-web-plugin');
```

---

## 坑位七：缺少 generate:apidefs 腳本

### 現象
```
Command "generate:apidefs" not found
```

### 解決方案
在 package.json 中添加：
```json
{
    "scripts": {
        "build": "webpack --bail",
        "generate:apidefs": "echo 'No API definitions to generate'",
        "test": "echo 'No tests configured'"
    }
}
```

---

## 坑位八：舊數據兼容性

### 現象
升級插件後，已有的 Event Definitions 無法加載，出現 UnknownPropertyException。

### 解決方案
在 AutoValue 類上添加 @JsonIgnoreProperties：
```java
@JsonIgnoreProperties(ignoreUnknown = true)
@AutoValue
@JsonTypeName(TYPE_NAME)
public abstract class CorrelationEngineProcessorConfig implements EventProcessorConfig {
    ...
}
```

---

## 快速部署檢查清單

```bash
# 1. 構建前清理
rm -rf target/web/build target/classes/web node_modules

# 2. 構建
mvn clean package -DskipTests

# 3. 驗證 JAR
jar tf target/*.jar | grep "plugin.*module\.json"  # 必須有
jar tf target/*.jar | grep "web/index.html" || echo "PASS"  # 必須無

# 4. 部署
docker compose stop graylog
cp target/*.jar ./plugins/
docker compose up -d graylog

# 5. 驗證日誌
docker compose logs --tail=20 graylog | grep "Loaded plugin"

# 6. 瀏覽器驗證
# - 導航欄有 Correlation Engine
# - Event Definitions 有 Correlation Engine 選項
# - 表單可交互
# - 可以保存
```
