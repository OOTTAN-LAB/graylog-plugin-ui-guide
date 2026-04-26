# Graylog 7.0 插件前端 UI 部署指南

## 概述

本文檔記錄開發 Graylog 7.0 插件 Web UI 時遇到的所有坑位、原因和解決方案，以及快速部署流程。

---

## 坑位一：JAR 中缺少 module.json

### 現象
瀏覽器打開 Graylog，導航欄和 Event Definitions 都看不到插件前端組件。

### 根本原因
Graylog 7.0 通過 getResourceAsStream("plugin.<className>.module.json") 加載插件前端。
module.json 由 Webpack 的 HtmlWebpackPlugin 生成，但 parent POM 的 web-interface-build profile 需要特定條件激活。

### 正確配置
```xml
<!-- 不要定義 <resources> 和 <profiles>，完全依賴 parent POM -->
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
```

---

## 坑位二：React 雙實例問題（useState is null）

### 現象
Cannot read properties of null (reading 'useState')

### 根本原因
插件 Webpack 配置中的 splitChunks 將 React 打包進了 vendor chunk。

### 正確配置
```javascript
module.exports = new PluginWebpackConfig(
    __dirname,
    'your.plugin.class',
    loadBuildConfig(...),
    {
        optimization: {
            splitChunks: {
                chunks: 'all',
                cacheGroups: {
                    defaultVendors: false,
                    default: false,
                },
            },
        },
    }
);
```

### 最佳實踐
所有插件組件必須使用 Class Component，禁止使用 React Hooks

---

## 坑位三：前端 Props 接口錯誤

### 對照表
| 屬性 | 錯誤用法 | 正確用法 |
|------|---------|---------|
| 配置數據 | this.props.config | this.props.eventDefinition.config |
| 更新回調 | onChange(newConfig) | onChange('config', newConfig) |

---

## 坑位四：後端字段名與前端不匹配

### 對照表
| 前端舊名 | 前端新名 | 後端 AutoValue |
|---------|---------|---------------|
| ruleName | comment | comment() |
| correlationType | sequence_type | sequenceType() |
| searchWithinMs | search_within_ms | searchWithinMs() |
| executeEveryMs | execute_every_ms | executeEveryMs() |
| groupByFields | grouping_fields | groupingFields() |

---

## 坑位五：缺少 EventProcessorParameters 實現

### 現象
IOException encountered while parsing

### 解決方案
創建 CorrelationEngineProcessorParameters 實現 EventProcessorParametersWithTimerange 接口，並在 Module 中註冊 Jackson subtype。

---

## 坑位六：loadBuildConfig 路徑錯誤

### 錯誤導入
const loadBuildConfig = require('graylog-web-plugin/lib/loadBuildConfig');

### 正確導入
const { loadBuildConfig, PluginWebpackConfig } = require('graylog-web-plugin');

---

## 快速部署流程

```bash
# 清理
rm -rf target/web/build node_modules target/classes/web

# 構建
mvn clean package -DskipTests

# 驗證
jar tf target/*.jar | grep "plugin.*module\.json"

# 部署
docker compose stop graylog
cp target/*.jar ./plugins/
docker compose up -d graylog
```

---

## 驗證清單

| 檢查項 | 預期結果 |
|--------|---------|
| JAR 包含 module.json | 找到文件 |
| 導航欄 | 顯示 Correlation Engine 菜單 |
| Event Definition Types | 有 Correlation Engine 選項 |
| 表單可交互 | 可以修改字段 |
| 保存成功 | 無紅色錯誤提示 |
