# LiveTrans 后端补齐盘点（BACKEND-GAPS）

- 日期：2026-11-27（布里斯班时间，UTC+10）
- 性质：**只读盘点**。没有改任何仓库，没有推送、开 PR、触发 CI、发消息或花钱。没有碰 `genanalucy/dongmeng`。`claude/face-to-face` 分支只读了文件。
- 对照了下面这些代码版本：
  - 后端 `RCJ-Ralph/livetrans-backend`：`main` @ `2667327`（2026-11-23）。另外读了这几个分支的 `router.go` 和新增文件：`feature/apple-sign-in` @ `7de0b0c`、`feature/app-store-subscriptions` @ `11f1ed9`（这个分支已经包含 Apple 登录）、`release/yilu-production-v21`（`router.go` 和 main 完全一样）、`internal-beta-integration`（路由比 main 少，是旧版）。其余 android/baseline/chore 分支和 iOS 接口无关，只看了分支名。
  - iOS `RCJ-Ralph/livetrans-ios`：`claude/face-to-face` @ `9d42d1f`。两份底稿 `docs/后端接口差距.md` 和 `docs/项目交接总览.md` 在 `main` 和这个分支上都有，大小一样。
  - Figma `jL2Tdc3GnKRVijxJgqPfVc`：只用 `get_metadata` 列了页面和画板（页面 8:145～8:149、80:1258 完整原型、466:31135 的 393 参考）。设计稿没有任何改动。
- 证据格式：`后端:路径:行号（分支）`、`iOS:路径:行号`。行号都是这次读到的文件里的实际行号。早先那份调研（`research/2026-11-27-backend-protocol.md`）有几处行号多了 2，以本表为准。
- 原文副本：这次读过的文件都存在 `/workspace/livetrans/backend-gaps/mirror/` 下，可以逐行核对。

---

## 0. 摘要

1. **P1 语言清单和置灰：后端缺接口。** Agent 用一个写死的白名单，只放行 zh/en/fr/vi 4 种（`server.go:67-72`），也没有任何接口告诉 App 支持哪些语言。iOS 把 27 种写死在代码里，选到哪种就原样发出去，不做检查。按 Ralph 的决定，白名单先保持 4 种，扩到 22 种要等同事回复。
2. **P2 面对面双向：后端缺。** 一个会话只能固定一个方向。`candidateLanguages` 必须为空。上游如果发来 `detected_language`，Agent 当成协议错误直接拆掉会话。会话中途也不能改方向。iOS 收到这个事件直接丢掉，翻译中的分屏（21:15858）还没做。方案还在等 Ralph 定，表里只写需求。
3. **P3 邮箱验证码登录：后端只有一部分基础设施，需要同事配合。** 6 位验证码、10 分钟有效期和 SMTP 发信的代码都在，但只用在「注册」上，而且路由被强制关闭（`router.go:101-106`，原因写在注释里：注册只能走滑块验证码）。没有「用验证码登录」的接口。iOS 目前用密码登录，后端是真实接通的。
4. **P4 历史同步：后端已有，但默认关着。** push/pull/删除/改标题这几个接口都写好了，存的是加密的逐条记录。但只有 `HISTORY_ENABLED=true` 并配好密钥时才挂上路由，默认是 `false`。生产环境开没开不知道，要问同事。iOS 完全没接，「存档」现在是一个空白弹层。
5. **其余：** Apple 登录和 App Store 订阅只在我们的 feature 分支上，没合进 main，也不知道部署了没有。额度和 Credits、Google 登录、项目、术语表、分享、录音存储、推送（APNs）、离线包、设置同步这些，后端都没有。注销账户、个人资料、设备列表、用量汇总，后端已经有了，但 iOS 还没接。

**状态统计（主表共 34 行）：**

| 后端状态 | 行数 | 行号 |
|---|---|---|
| 已有 | 6 | #2 #6 #8 #9 #25 #26 |
| 部分 | 11 | #5 #7 #10 #12 #17 #19 #22 #24 #27 #28 #29 |
| 缺 | 16 | #1 #3 #4 #11 #13 #14 #15 #16 #18 #20 #21 #23 #30 #31 #32 #33 |
| 不需要 | 1 | #34 |

其中 5 行还**要同事配合**，和上面的状态重叠：#2（扩语言）、#7（邮箱验证码路由策略）、#9（开启历史同步）、#19（部署订阅和 Apple 登录分支）、#20（额度计费规则）。

| 前端状态 | 行数 | 行号 |
|---|---|---|
| 真接 | 4 | #8 #17 #19 #26 |
| 部分 | 2 | #6 #24 |
| 假数据 | 2 | #7（用密码登录代替验证码）、#20（额度文案写死） |
| 没做 | 25 | 其余 |
| 不需要 | 1 | #34 |

**最大的缺口**（按前端优先级）：
1. #1 没有语言清单接口
2. #3 / #4 协议做不了面对面双向
3. #7 没有验证码登录
4. #9 历史同步默认关着，iOS 也没接
5. #20 / #21 没有额度和 Credits（Plans 页的额度文案写死了）

---

## 1. 主表

图例：后端状态 = 已有 / 部分 / 缺 / 要同事配合；前端状态 = 真接 / 假数据 / 没做（部分 = 接了一半）。

### P1 语言清单和置灰

| # | 页面 | 功能 | 需要的接口（路径、请求、返回字段） | 后端现状 | 后端证据 | 前端现状 | 优先级 |
|---|---|---|---|---|---|---|---|
| 1 | 主屏单向转盘（466:31136 / 21:15142）、面对面底栏（466:32400 / 21:15492） | 支持语言清单，不支持的置灰、点不了 | `GET /api/v1/languages`（建议公开或登录后可用）→ `{ "version": "...", "languages": [{ "code": "zh", "speech": true, "text": true }] }`。和 Agent 白名单**共用同一份数据** | **缺** | 后端:cloud-api/internal/http/router.go:85-176（main，全部路由里没有 languages）；后端:agent/internal/server/server.go:67-72（main，白名单 zh/en/fr/vi 写死在代码里） | **没做**：iOS:App/Languages/DialLanguage.swift:47-73 写死 27 种；iOS:App/Views/MainView.swift:108、117 只在翻译进行中禁用选择，没有「不支持」这种状态 | **P1** |
| 2 | 同上 | 选到不支持的语言时，开会话会被拒绝 | WS `/ws/translate` 第一帧 `start`：`sourceLanguage` / `targetLanguage` 必须在白名单里，否则返回 `INVALID_START` | **已有**（会拒绝，但不告诉 App 支持哪些）；扩到 22 种**要同事配合**（Ralph 已决定先不动） | 后端:agent/internal/server/server.go:631-637（parseStart 校验）、:674（isSupportedLanguage）、:711（main） | **没做**：iOS:App/TranslationController.swift:58-80 开会话前不检查；iOS:App/Views/MainView.swift:305 原样发 `bcp47`；出错只显示一行后端给的文字（TranslationController.swift:127-129） | **P1** |

### P2 面对面双向翻译

| # | 页面 | 功能 | 需要的接口（路径、请求、返回字段） | 后端现状 | 后端证据 | 前端现状 | 优先级 |
|---|---|---|---|---|---|---|---|
| 3 | 面对面·翻译中（21:15858 / 原型 80:7513） | 一路会话同时做 A→B 和 B→A，每句话标出语种，用来分上下屏 | WS `start` 要能表示「双向」（例如 `candidateLanguages: [A, B]` 或新 `mode`）。下行事件：`detected_language { language, segmentId, targetLanguage }`；字幕和 `tts` 都要带 `segmentId` 和 `targetLanguage` | **缺**（方案等 Ralph 定） | 后端:agent/internal/server/server.go:208、634（`candidateLanguages` 必须为空）；:465-468（收到上游的 `detected_language` 当协议错误并结束会话）；后端:agent/internal/ast/qwen.go:61-62（源语言写死，只有一个目标语）（main） | **没做**：iOS:App/TranslationController.swift:130-131 收到 `.detectedLanguage` 直接丢掉；iOS:App/Views/MainView.swift:13-14 注释写明 21:15858 还没做；协议层已经能解析：iOS:Packages/LiveTransCore/Sources/LiveTransCore/AgentProtocol.swift:55、84-88 | **P2** |
| 4 | 同上 | 会话中途换方向或改语言 | 例如 `{ "type": "session.update", "targetLanguage": ... }` | **缺** | 后端:agent/internal/server/server.go:555（只接受 finish）、:574（其它消息一律报 `INVALID_MESSAGE`）、:678 validateFinish（main） | **没做** | P2 |
| 5 | 同上（备选：开两路会话） | 一台手机开两路 Cloud 会话，各管一个方向 | 调两次 `POST /api/v1/translation-sessions` | **部分**：能开，但每个用户最多 2 路，会占掉另一台设备的名额（超出时顶掉最早那路，原因 `replaced_by_device`），用量也记两份。不推荐 | 后端:cloud-api/internal/auth/authorization.go:14-15（TTL 5 分钟，上限 2）、:65；router.go:110（main） | **没做** | P2 备选 |
| 6 | 主屏两种模式（会话收尾） | 失败时也要结束会话，释放名额 | `POST /api/v1/translation-sessions/{id}/end` | **已有** | 后端:cloud-api/internal/http/router.go:144；business.go:963-982（main） | **部分**：正常结束会调（iOS:App/TranslationController.swift:173-184），但 `fail()`（:198-201）不调，失败的会话要等 5 分钟 TTL 才释放名额 | P2 |

### P3 邮箱验证码登录

| # | 页面 | 功能 | 需要的接口（路径、请求、返回字段） | 后端现状 | 后端证据 | 前端现状 | 优先级 |
|---|---|---|---|---|---|---|---|
| 7 | 登录·输入邮箱（495:30793）→ 登录·验证码（495:30726） | 邮箱 + 6 位验证码登录，没有账户就自动注册 | `POST /api/v1/auth/email-codes { email }` → `202 { expires_at, resend_after }`；`POST /api/v1/auth/email-codes/confirm { email, code }` → `{ access_token, refresh_token, token_type, expires_in, created }`（返回字段和 `issueTokens` 一致，business.go:689） | **部分 + 要同事配合**：生成 6 位码、10 分钟有效期、加盐哈希、发信的代码都有，但只用于「注册」（需要用户名和密码），而且路由被强制返回 503 `registration_verification_not_enabled`。注释写明这是同事的策略：注册只能走滑块验证码 | 后端:cloud-api/internal/http/router.go:95-106；business.go:205-210；auth/email_registration.go:20、25、106-154、187-196；`internal/mail/smtp_sender.go` 存在（只看了文件树，没逐行读）（main） | **假数据（换成了密码登录）**：页面接的是密码登录。iOS:App/Views/EmailLoginView.swift:4-5、25 写着「暂时使用账户密码登录」，:92 → iOS:App/AppModel.swift:49-52 → iOS:Packages/LiveTransCore/Sources/LiveTransCore/CloudAPI.swift:128-132 | **P3** |
| 8 | 同上（现状） | 用户名、邮箱或手机号 + 密码登录 | `POST /api/v1/auth/login { identifier, password }` → 令牌；`POST /auth/refresh`；`POST /auth/logout` | **已有** | 后端:cloud-api/internal/http/router.go:127-132；business.go:617-653、677-690（main） | **真接**：iOS:Packages/LiveTransCore/Sources/LiveTransCore/CloudAPI.swift:128-151、205-215（自动刷新令牌） | P3 |

### P4 历史同步（存档）

| # | 页面 | 功能 | 需要的接口（路径、请求、返回字段） | 后端现状 | 后端证据 | 前端现状 | 优先级 |
|---|---|---|---|---|---|---|---|
| 9 | 存档·月视图 / 单日 / 列表 / 记录详情（466:32845、466:34109、466:34892，页面 8:146） | 历史记录多端同步 | `POST /api/v1/history/sync/push { operations: [{ operation_id, kind: turn.upsert / session.delete / title.patch, session_id, turn_id, payload(base64) }] }` → `{ cursors }`；`GET /history/sync/pull?cursor=` → `{ changes: [{ cursor, session{ id, created_at, deleted_at, title }, turn{ id, session_id, created_at, payload } }], next_cursor, has_more }`；`DELETE /history/sessions/{id}`（需要 `Idempotency-Key`）；`PATCH /history/sessions/{id}/title` | **已有，但要开关**。只有 `HISTORY_ENABLED=true` 并配好 `HISTORY_ROOT_KEY` / `HISTORY_KEY_VERSION` 才挂路由，默认 `false`。生产环境开没开，要问同事 | 后端:cloud-api/internal/http/router.go:150-155；history.go:34-114、132-195、222-272；config/config.go:181（默认 false）、:301-304；API.md:3-16（main） | **没做**：「存档」是空白弹层，iOS:App/Views/MainView.swift:131-144；CloudAPI.swift 里没有任何 history 接口 | **P4** |
| 10 | 记录详情（20:3574、21:4502 字幕段） | 记录要有标题、语言对、时长、逐句原文和译文、时间戳 | 放在 turn 的 `payload` 里，由 iOS 定义 JSON，例如 `{ src_lang, tgt_lang, source, translation, start_ms, end_ms, speaker }` | **部分**：服务端只存加密后的不透明 payload（每条密文不超过 256 KB），每个用户最多 1000 个会话、10000 条记录。payload 结构由客户端定 | 后端:cloud-api/internal/domain/history.go:15-18、23-51、64（main） | **没做** | P4 |
| 11 | 存档·搜索 / 筛选（80:18937、504:31711 语言 / 项目 / 日期） | 全文搜索，按语言、项目、日期筛选 | 先拉到本地再搜；服务端搜不了 | **缺**（payload 是加密的，服务端搜不了） | 后端:router.go:150-155 只有同步接口；domain/history.go:23-24 注释写明「不带明文元数据」（main） | **没做** | P4 之后 |
| 12 | 隐私·删除全部记录 / 导出全部记录（20:4208 / 20:4177） | 一键删除全部、导出全部 | `DELETE /api/v1/history`（批量）；导出可以用 pull 拉全量 | **部分**：只能一个会话一个会话删；导出可以用 pull | 后端:router.go:153；history.go:132-195（main） | **没做** | 其余 |
| 13 | 记录·播放中 / 波形 / 人声增强 / 处理中（音频上传）（80:20994、80:21016、441:29939） | 存录音、回放、波形 | 上传和下载音频（例如预签名 URL） | **缺**：没有音频存储接口。`feedback/artifacts` 只记一个 `object_key`，是反馈用的，保留 14 天，不是录音 | 后端:router.go:85-176（没有音频路由）；business.go:1017-1034（main） | **没做** | 其余 |
| 14 | 项目列表 / 新建项目 / 项目页 / 术语表（80:22892～500:31459） | 项目（名称、颜色、默认语言）、把记录移到项目、术语表 | `/api/v1/projects` 增删改查；`/api/v1/glossaries` | **缺** | 后端:router.go:85-176 没有；代码搜索 `glossary` 0 结果，`project_id` 在 cloud-api 里 0 结果（main，GitHub 只索引默认分支） | **没做** | 其余 |
| 15 | 浮层·分享记录（499:30881） | 分享链接（可设有效期、是否含音频） | `POST /api/v1/history/sessions/{id}/share` → `{ url, expires_at }` | **缺** | 后端:router.go:85-176 没有（main） | **没做** | 其余 |
| 16 | 编辑联系人（502:31296）、地点 | 记录附带联系人卡片、地点 | 可以放进 turn 或 title 的 payload，不需要新接口 | **缺**（没有专门字段，可以借用 payload） | 后端:domain/history.go:23-51（main） | **没做** | 其余 |

### 其余（订阅、账户、设置、隐私、锁屏）

| # | 页面 | 功能 | 需要的接口（路径、请求、返回字段） | 后端现状 | 后端证据 | 前端现状 | 优先级 |
|---|---|---|---|---|---|---|---|
| 17 | 欢迎·登录（466:40017 / 431:30183） | 通过 Apple 登录（上架必需） | `POST /api/v1/auth/apple { identity_token, nonce }` → `{ access_token, refresh_token, created }` | **部分**：只在 `feature/apple-sign-in` 和 `feature/app-store-subscriptions` 分支上，**没合进 main**，部署情况不明；要跑迁移 000015 | 后端:cloud-api/internal/http/router.go:139（feature/app-store-subscriptions）；cloud-api/internal/http/apple.go（同分支）；main 的 router.go:122-129 没有这条路由 | **真接**：iOS:Packages/LiveTransCore/Sources/LiveTransCore/CloudAPI.swift:137-143；iOS:App/Views/WelcomeView.swift:66-87 | 其余（上架必需，排前面） |
| 18 | 欢迎·登录 | 用 Google 登录 | `POST /api/v1/auth/google { id_token }` → 令牌 | **缺** | 后端:router.go:122-129（main）；所有分支的 router.go 对比下来都没有 | **没做**：iOS:App/Views/WelcomeView.swift:33-35 只弹一句「后端还没有 Google 登录接口」 | 其余 |
| 19 | 选择方案（466:38470）、订阅（21:5803）、恢复购买（80:28969） | App Store 订阅、恢复购买、服务器通知 | `POST /api/v1/purchases/apple { signed_transactions[] }` → `{ subscription{ plan, product_id, expires_at, original_transaction_id }, applied, skipped }`；`GET /subscriptions/current`；`POST /app-store/notifications { signedPayload }` | **部分 + 要同事配合部署**：只在 `feature/app-store-subscriptions` 分支上，没合 main；要跑迁移 000016，还要配 `APP_STORE_PRODUCTS` 等变量 | 后端:router.go:141、155-156；http/appstore.go:99-102、119-240；domain/appstore.go:10-16（feature/app-store-subscriptions） | **真接**：iOS:CloudAPI.swift:160-167；iOS:App/Subscriptions/SubscriptionStore.swift:55-67、105-141 | 其余（上架必需） |
| 20 | 选择方案卡面、主屏「额度用到 80%」/「额度用完」（21:18351、21:6623、21:18471）、用量·已用完（21:14260） | 按方案给额度：Free 30 / Pro 300 / Max 1200 Credits 每月，外加每周实时对话额度；用完时 Agent 断开或提示 | `GET /api/v1/account/quota` → `{ plan, period_start, period_end, credits_total, credits_used, weekly_seconds_total, weekly_seconds_used }`；Agent 和 Cloud 在会话中按额度计量、用尽时断开（新错误码，例如 `QUOTA_EXHAUSTED`） | **缺 + 要同事配合**（计费规则）：权益只看有效期，没有额度；用量是客户端自己上报的秒数，服务端不核对 | 后端:cloud-api/internal/http/business.go:749-785（只有到期时间和剩余秒数）、:983-999（`usage-records` 由客户端上报）；代码搜索 `credits` 在 cloud-api 里 0 结果（main） | **假数据**：额度文案写死，iOS:App/Subscriptions/PlansView.swift:151-153、269-273 | 其余（排其余里最前） |
| 21 | 用量·消费上限（21:14348）、Credits 包 | Credits 余额账本、Credits 包（消耗型商品）、消费上限 | `GET /account/credits`、`POST /purchases/apple` 支持消耗型商品 | **缺** | 后端:domain/appstore.go:16 只认 pro/max（feature/app-store-subscriptions）；main 没有 credits | **没做** | 其余 |
| 22 | 用量（466:38676） | 已用时长、会话次数、明细 | `GET /api/v1/account/overview` → `{ username, entitlement{ kind, starts_at, expires_at, active, remaining_seconds }, usage{ audio_seconds, session_count, last_used_at } }`；`GET /account/usage?limit=&offset=` | **部分**：有累计用量和明细，没有按方案算的额度（见 #20） | 后端:router.go:135-136；business.go:757-816（main） | **没做**：CloudAPI.swift 里没有调用 | 其余 |
| 23 | 全部账单 / 收据（21:16741、21:22691） | App 内账单列表、收据 | `GET /api/v1/billing/transactions` | **缺**：subs 分支有存交易的表，但没有对外的列表接口 | 后端:router.go:141、155-156（feature/app-store-subscriptions，只有购买和查询当前订阅）；`store/appstore.go` 存在（没逐行读） | **没做** | 其余 |
| 24 | 设置首页 / 个人资料 / 账户（466:35768、11:165、18:1294） | 显示和修改用户名、邮箱、手机 | `GET /users/me`；`GET /account/identity` → `{ username, email, masked_phone }`；`PATCH /account/identity { username, email, phone, current_password }` | **部分**：都有，但修改**必须带当前密码**，只用 Apple 登录的账户没有密码，改不了 | 后端:router.go:133、137-138；business.go:818-870（:840 要求 current_password）（main） | **部分**：`me()` 只在订阅里用来取用户 ID（iOS:App/Subscriptions/SubscriptionStore.swift:64）；没有设置页，菜单只有「订阅方案」「退出登录」（iOS:App/Views/MainView.swift:150-154） | 其余 |
| 25 | 浮层·删除账户（431:30157） | App 内注销账户（上架必需） | `DELETE /api/v1/account { username }` → 204 | **已有**（用用户名确认，**不需要密码**） | 后端:cloud-api/internal/http/business.go:872-905；router.go:139（main） | **没做**：CloudAPI.swift 里没有 | 其余（上架必需） |
| 26 | 退出登录·确认（21:11696） | 退出登录 | `POST /api/v1/auth/logout { refresh_token }` | **已有** | 后端:router.go:132；business.go:716（main） | **真接**：iOS:CloudAPI.swift:145-151；iOS:App/Views/MainView.swift:153 | 其余 |
| 27 | 登录设备 / 退出设备（21:853、21:958） | 看登录过的设备，远程退出某一台 | **已补（待部署）**：备份仓库 feature/account-devices（000019 迁移）。登录 / 换令牌时带 X-LiveTrans-* 请求头报平台、型号、App 版本、模拟器或虚拟机种类；单台退出 `DELETE /users/me/devices/{id}`，其余全部退出 `POST /users/me/devices/sign-out-others`。不显示城市（不按 IP 查位置） | **部分**：有列表，没有远程退出 | 后端:router.go:134；business.go:739-747（main）；所有路由里都没有删除设备的 | **没做** | 其余 |
| 28 | 两步验证·输入手机号 / 验证码（502:31773、502:31801） | 短信两步验证 | `POST /auth/phone-verifications`（以及 `/confirm`） | **部分（空壳）**：路由在，但默认用的是一个禁用实现，永远返回 503 `verification_not_enabled`（或 500） | 后端:router.go:91-100；business.go:59-66、654-676（main） | **没做** | 其余 |
| 29 | 反馈问题 / 已发送（21:6753、21:6830） | 提交文字反馈和附件 | `POST /feedback/consents { granted }`；`POST /feedback/artifacts { consent_id, object_key }` | **部分**：只记同意状态和对象 key，没有上传通道，也没有文字反馈字段 | 后端:router.go:147-149；business.go:1001-1048（main） | **没做** | 其余 |
| 30 | 翻译模型 / 播报声音 / 调节语速 / 字幕显示（18:586、20:3692、20:3785、609:31863） | 选翻译模型、播报声音、语速；设置多端同步 | `start` 允许带 `voice`、`speed`、`model`；`GET/PUT /api/v1/settings` | **缺**：`start` 要求 `voice` 必须为空，模型写死 | 后端:agent/internal/server/server.go:209、634（`Voice` 必须为空）；agent/internal/ast/qwen.go:17、61（模型写死）（main） | **没做** | 其余 |
| 31 | 离线语言包（466:39384）、断网自动切离线（21:6363） | 下载离线语言包 | `GET /api/v1/offline-packs` → `[{ code, size, url, version }]` | **缺** | 后端:router.go:85-176 没有（main） | **没做**（订阅文案里提到「离线语言包」：iOS:App/Subscriptions/PlansView.swift:152-153） | 其余 |
| 32 | 锁屏·实时活动·翻译进行中（466:40091）、通知（18:483） | 锁屏实时活动和灵动岛；推送 | 翻译时 App 在前台录音，实时活动可以在本机更新，**不一定要后端**。远程推送更新或一般通知才需要 `POST /api/v1/devices/push-token` 和 APNs | **缺**（只有远程推送需要） | 代码搜索 `apns`、`push_token`、`ActivityKit` 都是 0 结果（main）；router.go:85-176 没有 | **没做**：iOS 文件树里没有 ActivityKit 或实时活动代码；project.yml 没有 `NSSupportsLiveActivities` | 其余 |
| 33 | 共享链接 / 连接器（21:17048、21:16285，连接器已归档为「非 iOS」） | 设置里的共享链接管理 | 同 #15 | **缺** | 同 #15 | **没做** | 其余 |
| 34 | （iOS 不需要）App 更新、兑换码 | 安卓 APK 自更新；兑换码开通权益 | `GET /api/v1/app-update`；`POST /api/v1/redemptions` | **不需要**：后端有，但 iOS 更新走 App Store，iOS 上也不能用兑换码当付费入口 | 后端:router.go:90、141；http/app_update.go（main） | **不需要** | — |


---

## 2. 底稿哪里已经过时（对照代码）

底稿 `docs/后端接口差距.md`（下面简称「差距」）是 2026-11-23 对照 dongmeng `main` 写的。`docs/项目交接总览.md`（下面简称「总览」）§6-B 在第 210-216 行。

| 底稿位置 | 底稿写法 | 代码实际 | 证据 |
|---|---|---|---|
| 差距:34 | 历史同步「只存整段文字（加密），没有结构化句段和时间戳」 | 实际是**按会话、按条**存，每条有 `created_at`，payload 是客户端自定义的加密内容。句段和时间戳可以由 iOS 放进 payload，只是服务端搜不了 | 后端:domain/history.go:23-51；http/history.go:34-114（main） |
| 差距:63；总览 §6-B 第 3 条 | 「修改资料」`PATCH /account/identity` 和「注销账户」`DELETE /account` **都要求当前密码** | 只说对了一半：修改资料要密码（:840），**注销账户只要输入用户名确认，不要密码**（:872-900）。所以只用 Apple 登录的账户也能注销，只是改不了资料 | 后端:business.go:833-905（main） |
| 差距:20 | 两步验证「有手机号验证接口，未确认能否用于两步验证」 | 已经确认：这是个空壳，默认实现永远返回 `verification_not_enabled`，不能用 | 后端:business.go:59-66、654-676；router.go:91-100（main） |
| 差距:18 | 「邮箱验证接口已停用」 | 对，而且更彻底：路由层强制返回 503，配置也打不开（注释写着 `EMAIL_VERIFICATION_ENABLED` 已经不起作用）。这套接口是「注册」用的，不是「登录」 | 后端:router.go:95-106（main） |
| 差距 全文；总览 §6-B | **没有提**语言清单和白名单问题，也**没有提**面对面双向在协议上做不到 | 白名单只有 4 种、没有清单接口、`candidateLanguages` 和 `detected_language` 都被拒绝。这是现在 P1、P2 的核心缺口 | 后端:server.go:67-72、465-468、631-637（main） |
| 差距:9-11；总览 §1 | Apple 登录和订阅「已在备份仓库实现」 | 实现在 **feature 分支**，`main` 上没有，`release/yilu-production-v21` 的 router.go 也和 main 一样，部署状态不明 | main 和 feature 分支的 router.go 对比（subs 分支多出 :139、:141、:155-156） |
| 后端 `cloud-api/API.md:51` | 「one active session per user」 | 代码里是每个用户最多 **2 个**活跃会话（为两台设备准备），超出就顶掉最早的那个 | 后端:auth/authorization.go:14-15、65；router.go:110（main） |
| 总览 §6-A 第 2 条 | 存档「接后端历史同步 `/api/v1/history/sync/*`」 | 接口在，但**默认关着**（`HISTORY_ENABLED` 默认 false），要先确认生产环境开了没有 | 后端:config/config.go:181（main） |
| 差距:51 | 「有 `GET /users/me/devices`，没有远程退出某台设备的接口」 | 仍然准确 | 后端:router.go:134（main） |

---

## 3. 需要同事配合的事项

1. **扩大语言白名单**（4 种扩到 22 种）：Ralph 正在问。改的是 `agent/internal/server/server.go:67-72`，同时要决定语言清单接口放在 Agent 还是 Cloud API。
2. **邮箱验证码登录**：现在的策略是「注册只能走滑块验证码」，而且邮箱验证路由被锁死（router.go:101-106）。要做验证码登录（没账户就自动注册），等于改他的注册策略，必须先和他对齐。另外生产环境的 SMTP 有没有配（文档在 `docs/operations/email-registration-smtp.md`）也要确认。
3. **开启历史同步**：生产环境要设 `HISTORY_ENABLED=true`、`HISTORY_ROOT_KEY`、`HISTORY_KEY_VERSION`，跑迁移 000007 和 000011。密钥由他或 Ralph 本人配置，AI 不碰。
4. **部署两个 feature 分支**（Apple 登录、App Store 订阅）：要跑迁移 000015、000016，配好环境变量，再决定什么时候合进 main 并提 PR 给他。
5. **额度和 Credits 的计费规则**：Agent 要在会话中计量并在用尽时断开，`usage-records` 也要从「客户端上报」改成服务端计量。这会动核心计费，必须和他一起定。
6. **面对面双向**：如果走「一路会话、Agent 里同时跑两个方向」的方案，会改 Agent 的协议和上游用量（大约翻倍）。这个方案还在等 Ralph 考虑，定了以后也要让同事知道。

---

## 4. 待确认问题

1. 生产地址 `https://47-129-170-16.sslip.io`（iOS:App/AppModel.swift:28）现在跑的是哪个分支？`HISTORY_ENABLED` 开了没有？Apple 登录和订阅的迁移跑了没有？
2. 语言清单接口放哪：放在 Cloud API（`/api/v1/languages`，Agent 从同一份配置读白名单），还是放在 Agent（和 `/ws/translate` 同一个主机）？两边要用**同一份**数据，否则又会对不上。
3. 清单里要不要区分「能语音」和「只能文字」？例如希腊语、乌克兰语在上游只有文字。如果 App 只做语音翻译，只放 `speech=true` 的就够了。
4. 邮箱验证码登录时，新用户的用户名怎么生成？（现在的注销账户要输入用户名确认，business.go:882-900。）
5. 历史记录的 payload 格式由 iOS 定，安卓要不要用同一套格式（两边同步同一个账户时会互相读到）？
6. 额度单位：设计稿写「1 Credit = 60 秒」。按音频秒数算，还是按上游计费的 token 算？静音要不要算？
7. 实时活动只做本机更新（不要后端），还是要做远程推送更新（要 APNs，也要 Apple 开发者账号的推送证书）？

---

## 5. 附：Figma 页面和画板对照（只读）

| 设计页 | 主要画板 |
|---|---|
| ① 翻译主界面 8:145 | 主界面 20:4991、选择语言 21:15142、实时翻译中 21:4816、回看历史 21:9370；面对面 21:15393 / 21:15492 / 21:15858；状态胶囊；耳机与麦克风；网络与额度 21:6363 / 21:18351 / 21:6623 / 21:18471 |
| ② 翻译存档 8:146 | 月视图、连续月份、年视图、列表；搜索；单日详情；记录详情（播放、波形、译文、人声增强、重命名、删除）；项目 21:14478～142:37103 |
| ③ 账户与订阅 8:147 | 设置首页 13:204、个人资料 11:165、账户 18:1294；订阅 21:5803、选择方案 21:18600～、支付成功、收据；用量 21:13805、消费上限 21:14348；账单与付款；取消订阅、恢复购买 |
| ④ 功能偏好 8:148 | 翻译模型 18:586、播报声音 20:3692；启动界面 18:738、通知 18:483；离线语言包 21:8457；存储 21:12378、连接器 21:16285、共享链接 21:17048 |
| ⑤ 隐私与安全 8:149 | 权限 20:207～；隐私 20:4087、导出 20:4177、删除全部 20:4208；安全 21:685、登录设备 21:853；反馈 21:6753；关于 21:15034 |
| 完整原型 80:1258 | 另外还有：⓪ 登录与引导 431:30182（欢迎 431:30183、输入邮箱 495:30793、验证码 495:30726、引导选语言 495:30909）；锁屏实时活动 441:30252、隐藏内容 671:32233；两步验证 502:31773 / 502:31801；分享记录 499:30881；术语表 500:31060 |
| 393 参考 466:31135 | 12 屏：主界面、翻译中、面对面、存档 3 屏、设置首页、选择方案、用量、离线语言包、欢迎·登录 466:40017、锁屏实时活动 466:40091 |


---

## 6. 线上探测（2026-11-27，Claude Code，不带账号的空请求，没改任何数据）

判断方法：不存在的路由返回 404；存在但要登录的返回 401。对照组 `/api/v1/users/me` 返回 401、随便编的路径返回 404，方法有效。

| 检查项 | 调试服 `47-129-170-16.sslip.io` | 结论 |
|---|---|---|
| `GET /api/v1/health` | 200 `{"service":"cloud-api","status":"ok"}` | 服务正常 |
| `GET /api/v1/history/sync/pull` | **401** | **历史同步在调试服上已开启**（#9 在调试服上不再是「默认关」） |
| `POST /api/v1/auth/apple` | 404 | Apple 登录没部署（#17） |
| `GET /api/v1/subscriptions/current`、`POST /api/v1/purchases/apple` | 404 | 订阅没部署（#19） |
| `GET /api/v1/languages` | 404 | 语言清单还没有（#1，`feature/language-list` 在做） |
| `POST /api/v1/auth/registration-verifications` | 503 `registration_verification_not_enabled` | 和 #7 一致 |

正式域名 `yszn.nlplayer.org`：所有请求（包括 `/api/v1/health` 和首页）都返回 `308`，`Location` 指回同一个地址，连跳 5 次还在原地，响应头 `Server: cloudflare`。请求没到 cloud-api，**这个域名现在访问不到 API**，要问同事是没启用还是配置问题（例如 Cloudflare SSL 模式和源站的 HTTPS 跳转打架）。

探不出来的：部署的是哪个分支 / 提交、迁移跑到第几号，只能问同事。

## 7. 进度

- #6 失败时 `/end`：已在 iOS 修（`feature/language-list` 那一批，待 CI）。
- #1 语言清单：后端 `feature/language-list`（livetrans-backend）、iOS `claude/face-to-face`，待 CI。
