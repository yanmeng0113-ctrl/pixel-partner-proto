# 第三方与声明

## 引擎

本游戏使用 [Godot Engine](https://godotengine.org/) **4.4.1** 导出为 Web。Godot 采用 **MIT** 许可，详见 https://godotengine.org/license/ 。

## 字体

界面中文使用 **Noto Sans SC** 子集（由 Noto Sans CJK 裁剪），许可为 **SIL Open Font License 1.1**。全文见 `game/NotoSansSC-OFL.txt`。完整 `NotoSansCJK-Regular.ttc` 过大，不进试玩包；需要制作源字体时从 GitHub Release 标签 `source-assets-fonts` 下载。

## 识别模型

公开站点经 Cloudflare Workers 将压缩照片交给 Kimi（月之暗面）识别。Worker 自身不落盘保存照片，模型服务商按其服务条款处理。仓库还支持可选的 Cloudflare Workers AI 路线（Built with Llama）及豆包路线。切换生产供应商时，同次更新游戏告知和网页选图框，并在恢复上传前核对两处。

## 样本照片

见 `docs/CREDITS.md` 与游戏内「样本致谢」。
