# Reset Alerts · 首版系统设计

2026-12-04。服务只覆盖 Codex 和 Claude 的公开、额外使用额度重置。用户免费、无需登录，也无需连接 OpenAI 或 Anthropic 账号。首页回答一件事：现在要不要赶在重置前使用本期额度？

## iPhone 上看到什么

采用「一眼总览」。紧迫的事件占大卡，另一家占一行。主数字是本地时间或时间窗口，旁边放类型和适用范围。两家都无公告时，首页只显示各自的「暂无公告」。数据源断线时保留上次信息，显示「更新延迟」和最后检查时间。点卡片可看公告原句、发布者、原帖和公告时间。底栏依次为 Home、Codex、Claude、Settings。两个品牌 tab 使用各自图标，齿轮入口打开通知设置。

| 公告内容 | 首页主信息 | 默认锁屏提醒 |
| --- | --- | --- |
| 官方明确预告自动重置 | 预计时间或窗口 · 自动重置；只给出日期就只显示日期 | 发现时推送。例：「Codex 明晚自动重置 · 可提前使用本期额度」 |
| 官方发放可留用的重置 | 可留用 · 使用期限；未公布期限就显示「期限见 Usage」 | 发现时推送。例：「Claude 发放一次重置 · 12 月 10 日前可用」 |
| 官方只证实已经重置 | 已重置 · 适用计划 | 只有事后公告时，发送一次事实通知；已推过预告且如期完成则静默更新 |
| 有线索、缺少明确承诺 | 品牌页显示 High / Medium / Low 和原话 | 默认静默；官方确认、改期、取消另行处理 |

表内通知均为文案示例。只有原文明确承诺才写「已公告」。预告过点且没有完成证据时显示「等待确认」。同一时间多条消息按最近的可行动截止时间排序；时间未定的官方预告仍可进入首页。自动重置仅影响公告明确覆盖的用量窗口，可能只覆盖某些计划。Banked 表示获得一次可留用的机会，在对应产品的 Usage 中使用；到期日取该次公告或账户页面，不预设 30 天。首页和推送用「本期额度」，避免误导用户花掉买来的 credits。[OpenAI 重置说明](https://help.openai.com/en/articles/20001498-how-resets-work-in-codex) · [Claude 重置说明](https://support.claude.com/en/articles/17007452-what-is-a-limit-reset)

## 公告从哪来

| 接入 | 提前信号 | 已发放、更正与证据 |
| --- | --- | --- |
| Codex Reset 公共 API | 每分钟检查 /api/forecast 的 official_signal，需要上下文时取 /api/feed。读取原帖作者、原话和明确的时间范围 | /api/timeline 对账。自动重置和 banked 分开处理，连接器只依赖已文档化字段。[API 契约](https://codex-reset.com/developers) |
| Claude Resets 公共 API | 每分钟条件读取 /api/v1/status，处理有官方来源的未完成公告 | 有变更时读取 /api/v1/resets，接入 sources、revision、撤回、适用计划、时间精度。上游人工核实，API 快速更新也可能晚于 X 原帖。[API 契约](https://clauderesets.com/api/docs) · [编辑方法](https://clauderesets.com/about) |

两个来源都是独立整理者，卡片分别链接原始公告与数据提供方。在使用其数据的卡片、详情、对外 JSON 与通知保留署名；锁屏正文放可辨认的来源域名，通知提供打开来源的操作。服务端请求带项目名及可访问的项目联系地址。遵守一分钟缓存和 Retry-After。X 采用按用量计费，因此首版不用其付费读取接口。维护者发现上游漏掉的公告时可从受保护的发布入口补入原帖，和自动事件走同一套去重与更正逻辑。[Codex 署名条件](https://codex-reset.com/developers) · [Claude 公平使用约定](https://clauderesets.com/api/docs) · [X API](https://docs.x.com/x-api/introduction)

## 从公告到锁屏

1. 一个 Cloudflare Worker Free 的定时任务每分钟醒来一次，为全部用户共用。连接器检查最新状态、缓存头和上游时间戳。初次同步回填历史并建立游标，只有新公告或仍有效事件的实质变化才触发推送。
2. D1 保存来源游标、事件和待发送记录。一次事务写入事件版本和待发送记录，并在成功后推进游标。事件同时保存公告时间、预计开始与结束、留用截止、时间精度／原始时区、适用计划、证据链接、发布者及来源署名。未知字段留空。用原始公告 ID 和来源事件映射归并同一件事，跨来源不确定的匹配留给维护者。
3. 来源身份、原文含义与时间都明确的记录自动发布。定性信号分三级：具名团队成员明确表示有重置意向但尚未定案为 High，附条件讨论为 Medium，可溯源但表述含糊为 Low。没有证据时显示「暂无公告」。含糊用语只进入品牌页；图标暗示、普通每周刷新、服务故障、用量翻倍均不能单独触发重置提醒。原帖改期或撤回时复用事件 ID，提高版本，只向原订阅范围发一次更正。
4. 客户端读取只读 GET /v1/overview 和 GET /v1/events/{id}，点击通知直接打开同一事件的最新版。客户端缓存最后成功结果。服务端以 provider + 事件 ID + 影响用户决定的版本为投递键；重试沿用折叠标识，丢弃过期提醒。网络中断后重复送达仍有可能。
5. 分别记录来源发布时间、首次发现、推送服务接收时间。目标是上游数据可见后一到两个轮询周期内提交新公告；原帖到上游入库、手机离线和专注模式造成的延迟单独计算。送达指标里不把推送服务接收计作手机展示。

## iPhone 分发与零成本

首发为 SwiftUI 原生 iPhone App，通过已有付费 Apple Developer 会员上架，公开售价为免费。这个项目新增会员支出为零，发布仍依赖团队会员有效。分类为 Utilities。下载和查看公告无需注册。

正式推送方案为 Firebase Spark 免费 Cloud Messaging，经 APNs 发送到 codex / claude 两个公开主题。设备在用户授权后注册并订退主题。后台只保存事件和发送记录，Worker Secrets 保存服务端推送凭据，Firebase 的 iOS 配置保存 APNs 密钥。主题投递优先考虑吞吐量，发布前用真机测延迟。[Apple 会员](https://developer.apple.com/programs/whats-included/) · [Firebase 套餐](https://firebase.google.com/pricing) · [FCM 主题推送](https://firebase.google.com/docs/cloud-messaging/topic-messaging)

当前工程已将公告同步部署到 Cloudflare Workers Free。iPhone 通过同一次 GET 读取两家数据，按来源保留最后成功的设备缓存。云端每分钟请求 Claude status 及 Codex forecast、timeline、feed，D1 保存两家快照、最后成功时间、上一次实际重置和逐条公告的版本。Codex 使用已验证的重置时钟，X 原帖另存发布时间。Claude 在上游只提供公告时间时标作 Reported。读取失败保留上次结果并标记延迟，429 按 Retry-After 退避。D1 迁移 0004、0005 安装推送队列。历史基线和 Reset watch 静默，同一事件的时间、类型或适用人群发生变化时才再次入队。Worker 通过 Firebase 项目 reset-alerts-qi 的 FCM HTTP v1 接口向两个品牌主题发送；暂时失败会重试，超过 24 小时或事件结束则跳过。iPhone 在 Settings 分别订阅，两项初始均关闭；点击通知读取对应公告。开发版可用启动参数 `-ResetAlertsQAPush` 在开启任一品牌后同时订阅独立测试主题 reset-alerts-qa。审核前仍需验收 Apple 签名、真机锁屏及通知跳转，人工补录、撤回和 Claude 全历史增量导入仍待实现。

线上总览为 [GET /v1/overview](https://reset-alerts-api.liuqi627.workers.dev/v1/overview)，公告详情使用同域的 `/v1/events/{id}`。数据存储在 `reset-alerts`，Worker 名为 `reset-alerts-api`。从 `backend` 目录使用 `pnpm install --frozen-lockfile` 安装依赖，`pnpm exec wrangler d1 migrations apply DB --remote` 应用待执行迁移，`pnpm run deploy` 发布 Worker。

## 免费额度与故障处理

后台只开 Workers Free 与 D1 Free。每分钟检查两家约为每天 1,440 次定时执行、5,760 次上游 GET（每轮四个接口）。用户数增长不会增加上游轮询。Free 的动态请求额度为每天 100,000，单次 CPU 为 10 ms，子请求上限为 50；D1 为每日读 500 万行、写 10 万行。网页静态资源可直接免费分发。定时执行、上游子请求与面向用户的动态请求分别计量。所有数字为设计时核对的套餐值。[Workers 限制](https://developers.cloudflare.com/workers/platform/limits/) · [D1 定价](https://developers.cloudflare.com/d1/platform/pricing/) · [静态托管](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/)

原生 topic 的服务端发送量随公告数增长。接近免费配额时先减少历史同步，必要时延迟投递。恢复后跳过失效消息。生产后台采用免费套餐，无需常开 Mac、付费 AI 或新购域名。

## 上线验收

- 用历史原帖回放预告、已执行、banked、改期、撤回、旧文重新抓到六种情况；同一事件多源转载只发一条。同一官方域名下的帮助文章修改不算新公告。
- 在无 App 登录的真机上验收授权、两家独立订退、应用关闭时的锁屏通知、点击来源、更正、过期，以及手机时区切换。拒绝推送后仍可阅读首页。
- 故意让一侧上游返回 429 或过期缓存，仅该品牌显示更新延迟；恢复后补抓窗口内缺失事件。验证免费限额触发时停发或降速，账单仍为零。
- 正式承诺通知速度前，分别记录「原帖 → 上游」「上游 → 本服务」「本服务 → 测试机」三段延迟。仅有事后公告的事件无法提供提前用额度的窗口。
