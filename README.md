# 语栈·Trace

完全本地运行的微信聊天记录整理与查阅工具。首次连接后在本机建立侧车索引，聊天记录、图片与文件均只读取微信原件，不改动原件、不上传、不联网、不发送消息。

## 主要功能

- **会话与聊天记录**：按联系人/群聊浏览、微信式查找（文件、图片与视频、链接、日期、群成员）。
- **通讯录与资料库**：联系人档案、图片与文件缩略图、独立预览入口。
- **独立预览窗口**：点击图片、PDF、Office 文档、表格、文本、压缩包等，单独拉起预览进程，支持缩放、旋转与翻页。
- **导出**：选择会话与时间范围，导出为网页（HTML）、表格（CSV）或数据（JSON），可选连同原件打包。
- **数据分析**：会话概览、消息体量与资料归档统计。
- **智能体连接（MCP）**：设置中打开开关后，可通过标准 stdio MCP 向本机智能体提供 7 项只读能力；默认关闭，关闭即撤销。
- **规则与能力**：调整读取、整理与保存策略；所有操作不影响微信原件。

## 只读与安全边界

- 微信原件全程只读；隐藏、彻底删除、备注、待办与导出留痕仅写在语栈本机侧车 `workspace.db`。
- 「彻底删除」只把会话加入本机不显示名单并清理本机侧车数据，不触碰微信原件。
- MCP 服务不带 GUI、不监听端口、不联网；需要人工确认的操作一律拒绝。
- 配置目录由 Windows 资源元数据决定，固定为 `%APPDATA%\com.example\echotrace`；数据侧车位于 `<文档目录>\EchoTrace`。这两处是兼容锚点，不得随品牌改动。

## 构建与运行

```bash
flutter pub get
flutter run
flutter build windows --release
```

构建产物默认名为 `echotrace.exe`（CMake 项目名与 pubspec 包名为兼容锚点）；交付包中主程序更名为 `语栈Trace.exe`。

特殊启动参数（一般无需手动使用）：

- `--mcp`：以无窗口 stdio 方式启动只读 MCP 服务。
- `--preview <描述文件路径>`：启动独立预览窗口。
- `-e` / `--export`：隐藏的命令行导出入口。

## 目录结构

- `lib/main.dart`：入口，分发 GUI / MCP / 独立预览 / CLI 导出。
- `lib/yuzhan/`：主界面、状态、侧车数据库、只读契约、导出与预览桥接。
- `lib/cli/`：MCP stdio 服务、独立预览窗口、文档解析器。
- `lib/core/`：语义组件、规则配置、只读校验与通用工具。
- `windows/runner/`：Windows 原生入口与资源元数据（`Runner.rc` 的 `CompanyName`/`ProductName` 必须保持稳定）。
- `test/`：单元测试。

## 鸣谢

本项目由开源项目 [EchoTrace](https://github.com/ycccccccy/echotrace)（MIT 许可）二次开发而来，感谢原作者及社区贡献。

同时感谢为微信数据读取与解析提供参考的开源项目：[chatlog](https://github.com/sjzar/chatlog)、[WxDatDecrypt](https://github.com/recarto404/WxDatDecrypt)。

## 许可

MIT（沿用上游 EchoTrace 的 MIT 许可）。
