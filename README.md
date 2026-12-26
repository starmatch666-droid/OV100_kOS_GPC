# OV100_kOS_GPC

适用于 **KSP 1.12.5 + JNSQ 2.7×** 的 **OV-100（Benjee10 Shuttle Orbiter）** 机载 kOS 飞控计算机补丁与自动再入着陆（Entry → TAEM/HAC → Final/Flare → Rollout）脚本套件。

## 包含内容

- `GameData/OV100_kOS_GPC/OV100_kOS_GPC.cfg`：ModuleManager 补丁，为 `benjee10_shuttle_forwardFuselage` 驾驶舱内置 `kOSProcessor`（`diskSpace = 250000`，默认启动脚本 `/boot/ov100_gpc.ks`，`KOSNameTag = OV100_GPC`）。
- `Ships/Script/boot/ov100_gpc.ks`：非侵入式开机待命画面（不会在读档时自动接管飞行）。
- `Ships/Script/shuttle_land.ks`：再入、能量管理、虚拟 HAC、跑道对准、拉平接地与滑跑制动主程序。
- `Ships/Script/lib/`：模块化可复用函数库（便于后续扩展发射/交会/对接阶段）：
  - `ov100_config.ks`：JNSQ 2.7× 行星常量、KSC 09/27 跑道精确坐标与关键调参项。
  - `ov100_geo.ks`：大圆距离/方位、跑道坐标系投影、马赫数估算与滤波工具。
  - `ov100_aero.ks`：迎角/滚转姿态构建、速率限制、分体式方向舵减速板、货舱门与 `RealChuteModule` 减速伞安全封装（兼容中英文界面标签）。
  - `ov100_guidance.ks`：自动跑道选择、迎角剖面、双段下滑道、虚拟 HAC 与拉平控制律。
  - `ov100_hud.ks`：40×20 终端安全尺寸的纯 ASCII NASA GPC 遥测界面与着陆报告。
- `Ships/Script/tools/validate_ov100.py`：离线静态检查与气动坐标系验证工具。

## 依赖

- [kOS](https://github.com/KSP-KOS/KOS)（已验证 `v1.6.0.1`）
- [ModuleManager](https://forum.kerbalspaceprogram.com/topic/50533-18x-112x-module-manager-423-july-03th-2023-it-does-things/)
- 推荐：[Trajectories](https://github.com/neuoy/KSPTrajectories)（`v2.4.5`，脚本通过 `ADDONS:TR` 读取落点预测；缺失时自动降级为导航模式）
- 可选：`kOSPropMonitor`（终端界面已预留 40×20 MFD 边距）
- 载具/行星包：`JNSQ`、`Benjee10_shuttleOrbiter`（可选 `RealChute` 尾锥减速伞）

## 安装

将本仓库中的 `GameData/OV100_kOS_GPC` 与 `Ships/Script` 复制到 KSP 安装根目录并重启游戏即可。

## 使用方法

1. 完成离轨点火、确认货舱门已关闭。
2. **关闭** AtmosphereAutopilot（AA）与 MechJeb Smart A.S.S.，保持 **1× 速度**。
3. 打开驾驶舱 `OV100_GPC` 终端，输入以下任一命令：

```kerboscript
RUNPATH("0:/shuttle_land.ks").        // 自动选择 KSC 09 / 27
RUNPATH("0:/shuttle_land.ks", "09").  // 强制 KSC 09（向东 90°）
RUNPATH("0:/shuttle_land.ks", "27").  // 强制 KSC 27（向西 270°）
```

### 运行时快捷键

| 按键 | 功能 |
|---|---|
| `1` | 强制切换至 KSC 跑道 `09` |
| `2` | 强制切换至 KSC 跑道 `27` |
| `B` | 循环切换减速板模式：`AUTO` / `OPEN` / `SHUT` |
| `Q` | 立即退出并把控制权交回飞行员 |

## JNSQ KSC 跑道参数

数据核对自 `GameData/JNSQ/JNSQ_Configs/MechJeb2.cfg`：
- 行星半径：`1,600,000 m`，大气层顶：`85,000 m`
- **KSC Runway 09**：`0.01779, -91.84733` → `0.01779, -91.75900`（海拔 `318 m`，全长 `~2,467 m`）
- **KSC Runway 27**：反向（向西 `270°`）

## 许可

本项目原创部分采用 **STARM Noncommercial License 1.0**（详见 [LICENSE](LICENSE)）。
