# 课程助手 (Course Helper) - Bernie-Tancang 分支

一个用于管理学习通与雨课堂课程的多功能客户端。

> **声明**：本项目基于原作者 [AneryCoft/course_helper](https://github.com/AneryCoft/course_helper) 进行二次开发。原项目具备完整的基础架构，本分支用于优化交互体验、修复已知缺陷，并增加自动化辅助能力。在此对原作者及所有开源贡献者表示感谢。

---

## 当前状态说明

- 雨课堂动态二维码签到机制已升级：当前服务端对 `source=21` 的动态二维码签到增加了 `ticket` 校验，并引入 `/api/v3/app/qr-code/verify` 流程。
- 本分支已适配新版扫码链路：`/app/scan` → `/api/v3/app/qr-code/verify`（`qrContent` + `qrTime`）→ `ticket` → `/lesson/checkin`。
- 为兼容旧的一键直签能力，全局设置中新增 `source=91` 开关。该来源当前可绕过 `ticket` 校验，但属于服务端遗留兼容逻辑，可能随时失效。
- 若 `source=91` 失效：
  - 关闭全局设置中的 `一键签到使用 source=91`；
  - 动态二维码签到改用右上角扫码入口，走 `source=21 + verify + ticket` 流程；
  - 普通签到、位置签到等功能仍可正常使用。
- 本分支不提供任何绕过微信 OAuth 身份校验的方案；动态二维码签到的可用性取决于雨课堂服务端策略。

---

## 二创版更新内容

本分支在保留原有核心逻辑的基础上，进行了以下重构与增强：

1. **多账号独立签到逻辑重构**
   - 修复原版多账号一键签到时不同课程账号被强制拉入同一课堂的问题。
   - 每个账号独立查询自身正在进行的课堂，实现“各签各课”，避免跨班旁听。

2. **位置签到坐标偏移与地图兜底**
   - 获取教师设定的签到中心点和半径后，在半径范围内生成随机偏移坐标，降低固定中心点提交特征。
   - 若接口未返回中心点，则允许调用内置百度地图组件手动选点并提交。

3. **接入大语言模型自动答题**
   - 支持 OpenAI 兼容格式的 Chat Completions API，例如 DeepSeek、通义千问、智谱等。
   - 支持单选、多选、判断、填空、主观题，并通过严格 JSON 约束解析答案。
   - 支持强制附加当前 PPT 图片 URL，供多模态模型识别图片选项。
   - 填空题限制模型仅返回答案文本；多选题自动拆分 `AB`、`A,B` 等格式。

4. **延时卡点提交**
   - 可在全局设置中配置倒计时剩余时间触发答题。
   - 若配置的延时大于题目总时长，至少保留 5 秒答题窗口，避免收到题目立即提交。
   - AI 请求失败时允许重试，并在失败后释放题目，避免后续无法再答。

5. **PPT 刷新与状态修复**
   - 课堂 PPT 页面顶部新增刷新按钮，强制重新拉取课件并恢复到当前课堂页码。
   - 修复跨课堂复用旧 `lessonToken` 的问题，token 与 `lessonId` 绑定。

6. **全局设置与测试工具**
   - 新增全局设置页面：模拟假课、Debug 工具入口、`source=91` 开关、AI 接口配置、延时答题配置。
   - 新增开发者测试页：扫码接口测试、直签 `source=91/21` 测试、位置漂移模拟、地图选点、AI 答题独立测试。

7. **构建环境升级**
   - Gradle 9.5.0、AGP 9.1.1+、JDK 17。
   - 修复旧插件依赖 `jcenter()` 导致的编译失败。
   - 关闭无效的 Lint 检查，避免新版打包阶段的解析崩溃。
   - 移除启动赞助弹窗，更新“关于”页作者与仓库信息。

---

## 功能支持

- [x] 多账号操作

**学习通：**
- [x] 签到（五种签到类型，支持验证码、人脸识别）
- [x] 选人（选中通知）
- [x] 主题讨论
- [x] 评分
- [x] 投票
- [x] 问卷
- [x] 随堂练习（自动提交答案）
- [ ] 作业
- [x] 群聊签到（查看参与列表）
- [x] IM 协议

**雨课堂：**
- [x] 动态二维码签到（支持新版 `scan → verify → ticket → checkin`，并保留 `source=91` 兼容直签）
- [x] 位置签到（支持中心点随机漂移 + 地图手动选点）
- [x] PPT 展示（查看整个 PPT、顶部强制刷新）
- [x] 课堂答题（AI 自动答题 + 延时提交）
- [x] 多账号各签各课，防串班

---

## 平台支持

| 平台      | 状态       | 说明                             |
|-----------|------------|----------------------------------|
| Android   | 可用       | 在 Release 中获取安装包（推荐自编译） |
| iOS       | 未签名     | 需自行签名                       |
| Windows   | 需自行构建 | 部分功能（如扫码）暂不可用       |
| HarmonyOS | 需自行构建 | 需 HarmonyFlutterSDK，原生插件适配成本较高 |

---

## 编译指南 (Android)

环境要求：
- **Flutter SDK**：最新 Stable 版本
- **JDK**：17
- **Android Gradle Plugin (AGP)**：9.1.1 及以上
- **Gradle**：9.5.0

编译命令：

```bash
flutter clean
flutter pub get
flutter build apk --release
```

产物位置：

```text
build/app/outputs/flutter-apk/app-release.apk
```

如仅修改 `lib` 下 Dart 代码，通常无需 `flutter clean`：

```bash
flutter pub get
flutter build apk --release
```

---

## 百度地图 AK 配置

如需使用位置签到和地图选点：

1. 前往 [百度地图开放平台](https://lbsyun.baidu.com/) 创建 Android 应用；
2. 获取 Android AK；
3. 填入 `android/app/src/main/AndroidManifest.xml` 中 `com.baidu.lbsapi.API_KEY` 对应的 `android:value`。

> 提示：默认 debug.keystore 密码为 `android`，提取 SHA1 时使用。

---

## AI 自动答题配置

1. 打开 App → 右上角“设置”；
2. 填写兼容 OpenAI 格式的 API 地址，例如：
   - `https://api.deepseek.com/chat/completions`
   - `https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions`
3. 填写 API Key；
4. 填写模型名称，例如：
   - 纯文本：`deepseek-chat`
   - 多模态：`qwen-vl-max`、`glm-4v`、`gpt-4o`
5. 开启“自动答题”；
6. 若题目/选项为图片，开启“强制发送 PPT 图片给 AI”，并使用支持视觉的模型；
7. 按需设置延时答题时间。

> 说明：延时设置表示“倒计时还剩多少时间开始答题”。例如总限时 120 秒，填 `1分0秒`，则在剩余 60 秒时触发 AI；填 `0` 表示收到题目立即答题。

---

## 雨课堂签到 source 说明

- `source=21`：官方动态二维码来源，需要 `ticket`，扫码流程会自动走 verify + ticket。
- `source=91`：服务端遗留兼容来源，当前免 `ticket`。全局设置中可开关。
- 位置签到固定 `source=27`。

推荐策略：
1. 默认开启 `source=91` 用于一键直签；
2. 若返回 `50700` / `50070` 或提示需要扫码，关闭 `source=91`；
3. 使用右上角扫码入口扫描当前动态二维码，走新版 `source=21 + ticket` 流程。

---

## 致谢

- 原作者：[AneryCoft](https://github.com/AneryCoft)
- [Yuuki](https://github.com/SoyBeanMilkx) 提供学习通脱壳包
- [CookiesHax](https://github.com/CookiesHax) 提供基础数据包

---

## 声明与开源协议

**课程助手** 仅用于编程学习与技术交流，请勿用于任何违反学校规定的行为。开发者不对使用本软件造成的任何后果（如账号封禁、成绩异常等）负责。

本项目采用 **GNU General Public License v3.0** 进行许可。
- 您有权使用、修改和分发本代码，但必须严格遵守 GPL v3 条款。
- 任何分发行为（包括提供二进制文件、托管源码或作为服务运行）都必须同时提供完整的对应源代码，并保留原始版权声明。