## v1.2.8 更新说明

### 雨课堂接口适配
- 适配新版动态二维码签到流程：`/api/v3/app/scan` → `/api/v3/app/qr-code/verify` → `ticket` → `/api/v3/lesson/checkin`
- 扫码请求兼容 `scan_url` 与旧字段 `url`
- 动态码校验请求携带 `X-App-Flow: v3`，请求体包含 `qrContent`、`qrTime`
- 签到接口 `checkIn` 支持 `ticket`、`source`、`joinIfNotIn` 参数
- 新增全局设置开关 `source=91`：开启时一键签到走 `source=91`；关闭时走 `source=21`，动态码需扫码 + ticket 流程

### 多账号与防串班
- 一键签到改为每个账号独立查询自己的 `on-lesson` 课堂，各自签到
- 测试假课（`test_123` / `lessonId=114514`）强制直签，不查课表
- `lessonToken` 与 `lessonId` 绑定，避免进入其他课堂时复用旧 token
- 位置签到仅处理当前在该课堂内的账号，避免异班账号被强行加入

### 位置签到
- 获取教师中心点和半径后，在半径内生成随机偏移坐标提交
- 无法获取中心点时，提供百度地图手动选点兜底

### AI 自动答题
- 支持 OpenAI 兼容 Chat Completions API
- 自动补全 `/chat/completions` 路径
- 支持强制附带当前 PPT 图片 URL，用于图片选项/图片题
- 多选题支持拆分 `AB`、`A,B` 等格式
- 按 `problemId` 精确匹配题目，提交前校验当前题目
- 延时大于题目总限时至少保留 5 秒答题时间
- AI 请求失败自动重试一次，失败后释放题号
- 增加请求超时设置

### PPT 与界面
- PPT 顶部新增“刷新课件”按钮
- 全局设置新增 `source=91`、AI 配置、强制读图、延时答题
- Debug 测试页支持扫码、直签 source 91/21、位置漂移模拟、地图选点、AI 答题测试
- 移除启动赞助弹窗，更新关于页作者与仓库信息

### 构建环境
- 升级至 Gradle 9.5.0 / AGP 9.1.1+ / JDK 17
- 修复 `jcenter()` 依赖和 Lint 检查
- 应用版本号更新至 1.2.8

### 已知问题
- 雨课堂服务端可能随时调整动态码和 ticket 校验策略
- 若 `source=91` 失效，请关闭该开关并使用扫码入口走 `source=21 + ticket`
- 位置签到和地图选点依赖百度地图 AK
