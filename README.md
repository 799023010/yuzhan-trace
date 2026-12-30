# 语栈·Trace

![Windows](https://img.shields.io/badge/Windows-10%2F11-0078D4?logo=windows&logoColor=white)
![Offline](https://img.shields.io/badge/数据-仅存本机-2EA043)
![License](https://img.shields.io/badge/License-MIT-green)
![Release](https://img.shields.io/badge/Release-v1.2.0-brightgreen)

> 完全本地运行的微信聊天记录整理与查阅工具。**只读微信原件，不联网、不上传、不发送消息。**

把本机微信聊天记录整理成可查找、可预览、可导出的本地资料库；所有标记、备注与导出留痕只写在语栈自己的侧车数据库里，微信原件始终保持原样。

## 能做什么

| 模块 | 说明 |
| --- | --- |
| **会话与聊天记录** | 按联系人 / 群聊浏览聊天内容，支持消息回跳与上下文查看。 |
| **微信式查找** | 按文件、图片与视频、链接、日期、群成员（仅群聊）筛选，快速定位消息。 |
| **通讯录与资料库** | 联系人档案、收好的图片与文件，带真实缩略图与一键预览。 |
| **独立预览窗口** | 图片、PDF、docx / xlsx / CSV / 文本 / 网页、压缩包、语音均以独立弹窗打开，支持缩放、旋转、翻页；旧版 .doc / .xls 可调用系统打开。 |
| **导出** | 按会话与时间范围导出网页（HTML）、表格（CSV）或数据（JSON），可选连同原件打包。 |
| **数据分析** | 会话概览、消息体量与资料归档统计。 |
| **待办与整理** | 从新消息中自动挑出候选，由你本人审核决定是否收进待办；隐藏会话可恢复，也可彻底移出本机视图。 |
| **智能体连接（MCP）** | 设置中打开开关后，向本机智能体开放 7 项只读能力（stdio JSON-RPC）。**默认关闭**，关闭即撤销，人工确认类操作一律拒绝。 |
| **规则与能力** | 调整读取条数、图片/语音还原、待办回看、保存与下载策略；不改动微信原件。 |

## 界面预览

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/setup.png" alt="首次连接向导" width="100%" /><br />
      <sub>首次连接向导：自动定位微信文件夹</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/settings.png" alt="设置与智能体连接" width="100%" /><br />
      <sub>设置：极简入口与 MCP 开关</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/rules.png" alt="规则与能力" width="100%" /><br />
      <sub>规则与能力：读取、整理与保存策略</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/preview.png" alt="独立预览窗口" width="100%" /><br />
      <sub>独立预览窗口：缩放、旋转、适合窗口</sub>
    </td>
  </tr>
</table>

## 快速开始

1. 前往 [Releases](https://github.com/799023010/yuzhan-trace/releases/latest) 下载 `YuzhanTrace-Windows-v1.2.zip`。
2. 解压后双击 `语栈Trace.exe`（无需安装，绿色运行）。
3. 跟随首次连接向导：定位微信文件夹 → 自动识别并解密 → 加载好友与聊天记录。

运行环境：Windows 10 / 11，微信 4.x。首次解密只在本机进行，耗时取决于聊天记录体量。

## 安全边界

- **只读原件**：聊天记录、图片与文件均只读自微信数据目录，不修改、不删除、不回写。
- **完全离线**：不联网，不上传任何聊天内容、密钥或路径。
- **不代操作**：不发送消息、不代登录、不连接微信服务器。
- **本机侧车**：隐藏、彻底删除、备注、标签、待办与导出留痕仅存于本机 `workspace.db`；「彻底删除」只是把会话加入本机不显示名单并清理本机标记，微信原件不受影响。
- **MCP 默认关闭**：开启后也仅限 7 项只读查询，无窗口、不监听端口，需要人工确认的操作直接拒绝。

## 从源码构建

```bash
flutter pub get
flutter run
flutter build windows --release
```

源码构建产物名为 `echotrace.exe`，交付包中更名为 `语栈Trace.exe`。`pubspec.yaml` 的包名、`windows/runner/Runner.rc` 的 `CompanyName` / `ProductName`、本机数据目录 `<文档目录>\EchoTrace` 均为兼容锚点，改动会导致既有配置与数据路径失效，请勿随品牌改名。

特殊启动参数（一般无需手动使用）：`--mcp`（只读 stdio 服务）、`--preview <描述文件>`（独立预览窗口）、`-e` / `--export`（命令行导出）。

## 版权与鸣谢

- **本项目由 AI 进行二次开发**：在开源项目 [EchoTrace](https://github.com/ycccccccy/echotrace)（MIT 许可，现已停止维护）的基础上，由 AI 辅助完成界面重设计、功能收敛、独立预览窗口、只读 MCP 接入与代码精简重构，并经人工核验与测试。
- 感谢 EchoTrace 原作者 [@ycccccccy](https://github.com/ycccccccy) 及社区贡献。
- 上游参考致谢：[chatlog](https://github.com/sjzar/chatlog)（微信数据解密思路）、[WxDatDecrypt](https://github.com/recarto404/WxDatDecrypt)（图片解密参考）、[@sai595870682](https://github.com/sai595870682)（内联图片与语音解析思路）。
- 许可：**MIT**（沿用上游 EchoTrace 的 MIT 许可），可自由使用、修改与分发，但需自行承担风险。

## 免责声明

> [!WARNING]
> **请在使用前仔细阅读以下内容。下载或运行本软件即视为你已理解并接受本声明。**

1. **用途限制**：本工具仅供个人在合法合规前提下整理、查阅**本人有权访问**的聊天记录（如个人备份与自查）。**严禁**用于未经他人同意获取、窥探、传播他人聊天内容，或用于任何侵犯隐私、非法取证、商业牟利及其他违反《个人信息保护法》《数据安全法》《网络安全法》等法律法规的行为。因使用不当产生的一切法律责任由使用者自行承担。
2. **风险自担**：软件按「现状（AS IS）」提供，不附带任何明示或默示担保。微信客户端与数据格式可能随时变化，可能出现解析失败、显示不全、遗漏或异常；尽管设计为只读，任何对本地数据的操作都存在不可预见风险，**建议操作前自行做好微信数据备份**。作者与贡献者不对任何直接或间接损失（包括但不限于数据丢失、隐私泄露、设备损坏、业务中断）承担责任。
3. **非官方声明**：本项目与腾讯公司、微信团队无任何关联、授权、合作或背书；「微信」「WeChat」等商标归其各自权利人所有。
4. **第三方与智能体**：若你自行开启 MCP 并接入第三方智能体，聊天内容可能由你配置的智能体服务处理，请自行评估该服务的隐私政策与合规风险；本软件本身不对外发送任何数据。
5. **合规义务**：请遵守你所在地区的适用法律与微信软件使用协议，负责任地使用本工具。
