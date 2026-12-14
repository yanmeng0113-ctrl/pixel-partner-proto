# 第三方与声明

## 引擎

本游戏使用 [Godot Engine](https://godotengine.org/) **4.4.1** 导出为 Web。Godot 采用 **MIT** 许可，详见 https://godotengine.org/license/ 。

## 字体

界面和伙伴名字共用 **Pixel Partner Sans SC**，由 Noto Sans CJK SC 2.004 子集化为 WOFF2，在原有界面字符之外覆盖《通用规范汉字表》全部 8,105 个汉字。许可为 **SIL Open Font License 1.1**，全文保留在字体元数据及 `game/NotoSansSC-OFL.txt`。超出字库的名字仍以原字保存。

重新生成字体时，下载 [源字体归档](https://github.com/yanmeng0113-ctrl/pixel-partner-proto/releases/tag/source-assets-fonts) 和 [Unicode 17.0.0 Unihan 数据](https://www.unicode.org/Public/17.0.0/ucd/Unihan.zip)，准备 FontTools 4.63.0 与 Brotli，再运行 `python qa/build_name_font.py source-assets.zip Unihan.zip game/NotoSansSC-Subset.woff2 new-font.woff2`。脚本校验两个归档的指纹，保留现有字体覆盖后写出新文件。

## 识别模型

公开站点经 Cloudflare Workers 将压缩照片交给 Kimi（月之暗面）识别。Worker 自身不落盘保存照片，模型服务商按其服务条款处理。仓库还支持可选的 Cloudflare Workers AI 路线（Built with Llama）及豆包路线。切换生产供应商时，同次更新游戏告知和网页选图框，并在恢复上传前核对两处。

## 样本照片

见 `docs/CREDITS.md` 与游戏内「样本致谢」。

## 场景、图标与音频

2026-12-13 重新绘制的 7 张场景和 16 枚图标使用 OpenAI 图像生成工具制作。背景音乐、环境声与交互音效采用原创旋律、振荡器和程序噪声合成，无第三方录音采样。

## 伙伴立绘

2026-12-12 版共 31 对初始与进化形象，使用 OpenAI 图像生成工具绘制，经图集拆分、透明边界校正和尺寸归一化后导入。以下三对参考样本照片改绘为 Q 版像素形象，保留作者署名与相应许可。其余 28 对按游戏花色设定绘制。

- 三花猫 BC-10 / PE-18，原照 [Terragio67](https://commons.wikimedia.org/wiki/File:Calico_cat,_-_Assisi,_Italy.jpg)，改绘沿用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。
- 哈士奇 BD-06 / PE-26，原照 [localpups](https://commons.wikimedia.org/wiki/File:3218-siberian-husky-dog_(19881570453).jpg)，[CC BY 2.0](https://creativecommons.org/licenses/by/2.0/)。
- 青蛙 PS-03 / PE-09，原照 [Ryan Hodnett](https://commons.wikimedia.org/wiki/File:Green_Frog_(Lithobates_clamitans)_-_Guelph,_Ontario_03.jpg)，改绘沿用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。
