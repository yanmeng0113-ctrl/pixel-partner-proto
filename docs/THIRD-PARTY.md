# 第三方与声明

## 引擎

本游戏使用 [Godot Engine](https://godotengine.org/) **4.4.1** 导出为 Web。Godot 采用 **MIT** 许可，详见 https://godotengine.org/license/ 。

## 字体

界面中文使用 **Noto Sans SC** 子集（由 Noto Sans CJK 裁剪），许可为 **SIL Open Font License 1.1**。全文见 `game/NotoSansSC-OFL.txt`。完整 `NotoSansCJK-Regular.ttc` 过大，不进试玩包；需要制作源字体时从 GitHub Release 标签 `source-assets-fonts` 下载。

## 识别模型

公开演示识别接口经 Cloudflare Workers AI 调用视觉模型。对外声明：**Built with Llama**。Worker 自身不落盘保存照片，但会把图像交给模型服务；保留与处理策略以 Cloudflare / 模型条款为准。客户端**不**放置共享密钥。

## 样本照片

见 `docs/CREDITS.md` 与游戏内「样本致谢」。
