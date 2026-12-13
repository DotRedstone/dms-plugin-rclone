# Rclone Monitor 维护约定

- 先检查 `git status --short` 和 [README](README.md)。保留未提交改动，使用中文 Conventional Commits。
- `RcloneMonitor.qml` 管理共享轮询与进程。`Remote.js` 负责 RC 请求和响应分帧，`RcloneLogic.js` 负责纯数据转换。界面文案统一维护在 `UiText.js`。
- 使用 DMS 2 已提供的 Theme 令牌和插件组件。新增文案同步中英文，文件名和错误信息按纯文本渲染。
- 代码、文档和测试只使用合成数据。凭据不得进入命令行、日志或仓库。真实 RC 验证仅查询状态，控制动作使用隔离模拟服务。
- 按 README 运行单元测试和 Quickshell 集成测试。检查设置页、横竖顶栏、弹窗及插件日志。扫描发现、组件加载和实际顶栏启用分别验证。
