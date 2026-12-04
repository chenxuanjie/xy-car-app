# 模块卡配置 · Spike 方案书

**分支**：`spike/module-config-ui`  
**日期**：2026-12-04  
**目标**：用最小代价验证「能力清单 + 布局定义 + 校验器 + 渲染器」这条链路成立，而不是先做设计器。

---

## 1. 要验证什么

| # | 假设 | 怎么算验证通过 |
| --- | --- | --- |
| H1 | 一张卡片可以完全由两份 JSON 生成，不改 Dart 代码 | 改 layout.json 的控件顺序/数量，卡片随之变化 |
| H2 | 能力清单能承载类型/范围/单位/读写/枚举 | 滑杆用 capabilities 的 min/max/step，不在布局里重复 |
| H3 | 校验器能离线发现错误绑定 | 故意写错的布局被准确报出，且给出错误码 |
| H4 | 危险命令可以被策略校验拦住 | 去掉 hold/confirm 的急停被 V8 拒绝 |
| H5 | 运行时可以只做渲染 | 渲染器只有 5 个 kind 的分支，没有业务 if |

**不在本次范围**：设计器界面、拖拽、agent 生成、override 层、版本迁移器（只做了版本字段与拒绝渲染）。

---

## 2. 架构

```
assets/config/
  mech_drive.capabilities.json   ← 设备能做什么（模块方产出）
  mech_drive.layout.json         ← 卡长什么样（开发者/agent 产出）
  layout.schema.json             ← 布局文件自身的 JSON Schema（L1）
  broken.layout.json             ← 故意写错，仅用于演示校验

lib/src/ccy/config/
  module_config.dart     ← 模型 + 解析 + 演示运行时
  layout_validator.dart  ← L1/L2/L3 校验，纯函数
  config_loader.dart     ← 读资源 + 解析 + 调校验器
  module_card_view.dart  ← 5 种 kind 的渲染器
  config_preview_page.dart ← 预览页（卡片 + 校验结论 + 文件清单）
```

数据流：

```
capabilities.json ──┐
                    ├─→ ConfigLoader ─→ LayoutValidator ─→ ModuleCardView
layout.json ────────┘        │                   │                │
                             │                   └─ issues[]       └─ 绑定到 ModuleRuntime
                             └─ layout.schema.json（L1）
```

---

## 3. 文件格式

### 3.1 `capabilities.json`（能力清单）

```json
{
  "id": "urn:xycar:module:mech-drive",
  "title": "麦轮驱动",
  "version": 1,
  "properties": {
    "velocity": {
      "type": "number",
      "title": "线速度",
      "unit": "m/s",
      "minimum": -1,
      "maximum": 1,
      "multipleOf": 0.05,
      "readOnly": false
    },
    "gait": {
      "type": "string",
      "title": "驱动构型",
      "readOnly": false,
      "enum": [
        "mecanum",
        "diff",
        "wheel_leg",
        "biped"
      ],
      "enumNames": [
        "麦轮",
        "差速",
        "轮腿",
        "双足"
      ]
    },
    "heading_hold": {
      "type": "boolean",
      "title": "航向保持",
      "readOnly": false
    },
    "speed_actual": {
      "type": "number",
      "title": "实际速度",
      "unit": "m/s",
      "readOnly": true
    },
    "battery": {
      "type": "number",
      "title": "电压",
      "unit": "V",
      "readOnly": true
    }
  },
  "actions": {
    "estop": {
      "title": "急停",
      "danger": true,
      "hold": true,
      "confirm": false
    },
    "calibrate": {
      "title": "校准",
      "danger": false,
      "hold": false,
      "confirm": true
    }
  }
}
```

字段说明：

| 字段 | 含义 | 谁用 |
| --- | --- | --- |
| `id` / `title` / `version` | 模块标识与版本 | 运行时、布局引用 |
| `properties[].type` | number / integer / boolean / string | 形状校验 V4 |
| `minimum` / `maximum` / `multipleOf` | 范围与步长 | 滑杆边界，布局不重复写 |
| `unit` | 单位 | 渲染后缀 |
| `readOnly` | 只读 | 禁止绑可写控件 V6 |
| `enum` / `enumNames` | 枚举值与显示名 | 分段器选项 |
| `actions[].danger/hold/confirm` | 危险性与保护方式 | 策略校验 V8 |

### 3.2 `layout.json`（布局定义）

```json
{
  "version": 1,
  "minRuntime": "1.0.0",
  "module": "urn:xycar:module:mech-drive",
  "title": "麦轮驱动 ×4",
  "cards": [
    {
      "id": "main",
      "controls": [
        {
          "kind": "slider",
          "binding": "velocity",
          "label": "线速度"
        },
        {
          "kind": "segmented",
          "binding": "gait",
          "label": "驱动构型"
        },
        {
          "kind": "toggle",
          "binding": "heading_hold",
          "label": "航向保持"
        },
        {
          "kind": "readout",
          "binding": "speed_actual",
          "label": "实际速度"
        },
        {
          "kind": "action",
          "action": "estop",
          "label": "急停"
        }
      ]
    }
  ]
}
```

**约束**：布局只存参数名（`binding`），不存范围/单位/默认值。

### 3.3 `layout.schema.json`（布局文件的 schema，节选）

```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "title": "XY-CAR module card layout",
  "type": "object",
  "required": [
    "version",
    "module",
    "cards"
  ],
  "additionalProperties": false,
  "properties": {
    "version": {
      "type": "integer",
      "minimum": 1
    },
    "minRuntime": {
      "type": "string"
    },
    "module": {
      "type": "string",
      "minLength": 1
    },
    "title": {
      "type": "string"
    },
    "cards": {
      "type": "array",
      "minItems": 1,
      "items": {
        "type": "object",
        "required": [
          "id",
          "controls"
        ],
        "additionalProperties": false,
        "properties": {
          "id": {
            "type": "string",
            "minLength": 1
          },
          "controls": {
            "type": "array",
            "items": {
              "type": "object",
              "required": [
                "kind"
              ],
              "additionalProperties": false,
              "properties": {
                "kind": {
                  "enum": [
                    "slider",
                    "toggle",
                    "segmented",
                    "readout",
                    "action"
                  ]
                },
                "binding": {
                  "type": "string"
                },
                "action": {
                  "type": "string"
                },
                "label": {
                  "type": "string"
                }
              }
            }
          }
        }
      }
    }
  }
}
```

---

## 4. 校验规则

| 码 | 含义 | 例子 |
| --- | --- | --- |
| `L1-structure` | 不符合 layout.schema.json | 缺 `cards` |
| `V0-runtime-too-old` | `minRuntime` 高于运行时 | 布局要求 2.0.0，运行时 1.0.0 |
| `V1-unknown-kind` | 未知控件类型 | `kind: "joystick"` |
| `V2-unknown-binding` | 参数不存在 / module 不匹配 | 绑了 `no_such_param` |
| `V3-missing-slot` | 必填槽缺失 | slider 没有 binding |
| `V4-shape-mismatch` | 形状不匹配 | 开关绑 number |
| `V5-duplicate-binding` | 同卡重复绑定 | 两个滑杆都绑 velocity |
| `V6-readonly-writable` | 只读参数绑了可写控件 | 遥测绑 slider |
| `V7-unknown-action` | 命令不存在 | 引用未声明的 action |
| `V8-danger-unprotected` | 危险命令没有 hold/confirm | 急停未声明保护 |

---

## 5. 渲染器词表（本次实现 5 个）

| kind | 绑定槽 | 适用参数 | 呈现 |
| --- | --- | --- | --- |
| `slider` | binding | number / integer | 标签 + 数值 + 自绘滑杆 |
| `toggle` | binding | boolean | 标签 + 切角开关 |
| `segmented` | binding | string + enum | 标签 + 分段器 |
| `readout` | binding | 任意（多用于只读） | 标签 + 等宽数值 |
| `action` | action | 命令 | 标签 + 切角按钮（danger 用主色+警告图标） |

---

## 6. 验收标准

1. `flutter test test/config_validator_test.dart` 全绿（≥10 条）
2. `flutter analyze` 无 error
3. Web 构建成功，设置页「开发 → 模块卡配置预览」能看到卡片
4. 「校验失败示例」能显示 V5 + V4 两条错误
5. 拖动滑杆，读数与「实际速度」随之变化（演示遥测）

---

## 7. 后续（不在本次）

- 设计器（三栏 WYSIWYG）
- `override` 层与 `version` 迁移器
- agent 生成 + 自动校验闭环
- 把 5 个 kind 扩到 15 个
- 接真实 Store，替换 `ModuleRuntime`
---

## 8. 全形状词表（2026-12-04 追加）

对照 `03-screenshots/ctl` 的 9 个形状，控件词表扩到 9 个 kind：

| kind | 对应形状 | 绑定类型 | 呈现 |
| --- | --- | --- | --- |
| `slider` | S1 单极标量 | number / integer | 标签+读数+单位，方块手柄滑杆 |
| `slider_bipolar` | S1b 双极标量 | number（含负区间） | 以 0 为中心的填充 + −1/0/1 刻度 |
| `vector2` | S2 二维向量 | vector2 | 方形操作区 + 方形游标 + X/Y 读数 + 回中 |
| `segmented` | S3 枚举 | string + enum | 整组描边、选中填色 |
| `toggle` | S4 布尔 | boolean | 胶囊开关 |
| `action` | S5 瞬时触发 | 命令 | 整行按钮；`hold:true` 时变成按住 800ms 进度条 |
| `readout` | S6 只读遥测 | 任意（只读） | 色点 + 标签 + 读数 |
| `channels` | S7 通道数组 | array | CH / 目标 / 实际 / 状态 表格 |
| `threshold` | S8 阈值对 | range_pair | 双方形手柄 + 告警区间 + 三处刻度 |

新增数据类型：`vector2`（{x,y}）、`array`（通道行列表）、`range_pair`（{low,high}）。

---

## 9. 假模块：测试台 · 全形状

`assets/config/demo_all.capabilities.json` + `demo_all.layout.json` 定义了一个覆盖全部 9 个形状的模块：

```
PWM 滑杆 1000–2000 US          → S1
横滚 −1..1（双极）              → S1b
平移 TRACK（二维）              → S2
运动构型（麦轮/差速/轮腿/双足）  → S3
航向保持                        → S4
执行 / 标定（PRESS）            → S5
A–D 四通道（RUN/DERATE/STALE）  → S7
距离 / 电流 / 温度（只读）       → S6
避障阈值 0–30（告警/停机）       → S8
急停（HOLD 800ms，危险）        → S5 保压
```

入口：设置 → 开发 → 全形状演示。
