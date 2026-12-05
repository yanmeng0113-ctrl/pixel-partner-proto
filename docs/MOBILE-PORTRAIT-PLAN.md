# 竖屏布局（已实施 · 2026-12-05）

## 目标
手机竖屏也能完整进入首页并走通收服入口，不再被「请横屏」遮罩拦截。

## 实现要点
1. `game/web_shell.html`：移除全屏 `#pp-rotate` 遮罩与 orientation 拦截逻辑。
2. `project.godot`：`stretch/aspect=expand`，`handheld/orientation=sensor`。
3. `main.gd`：按窗口纵横比切换 `content_scale_size`（竖屏 720×1280 / 横屏 1280×720）；主页 `BoxContainer` 竖排（宠物区上、按钮下），按钮拉满宽；收服入口双卡片竖排；样本库网格 2 列。

## 验收
- 约 430×932（iPhone 14 Pro Max CSS）竖屏可点「收服新伙伴」进入「遇见 · 拍照收服」，并可「返回小屋」。
- 横屏布局与既有行为保持可用。
- 本轮不做真机相机/识别实拍；不调用生产识别额度。
