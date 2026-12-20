# 连续朗读（朗读队列）移植计划

日期：2026-12-15。状态：**已改用系统朗读控件 TextReader 实现（§13），真机（API 26）部分验收**。§6–§7、§12.2–§12.4 记录的是先前自建引擎方案（已移除），保留作背景；现行实现与验收结果以 §13 为准。API 23 未测，P5 未开始。

- 源码基线：`db91dc46`（v0.6.0）。
- 安卓参考：`upstream/master` `4b4e9f5d`，功能来源为上游 #552（连续朗读、后台媒体控制、朗读模板、朗读队列、速度调节）与 #708（按问题顺序连续朗读并跳过已读回答）；核心代码在 `shared-reading` 模块。
- 本计划只描述行为和结构；安卓代码仅作行为参考，不参与鸿蒙构建（两仓库均为 AGPL-3.0，移植逻辑无许可证障碍）。

## 1. 目标与范围

把当前“单篇一次性朗读”升级为“连续朗读”：从一条回答／文章／想法开始，读完自动进入队列下一条，可在应用内与系统媒体控制中暂停、继续、上一条、下一条、调速，切到后台继续播放。

**首版范围（P1–P4）**

- 朗读队列：从详情页开始，队列沿“来源列表”或“问题回答顺序”向后延伸，跳过已读回答，默认 5 条、上限 100 条。
- 分句朗读：按句边界切块，块是暂停／继续的检查点；解除当前 10000 字截断。
- 播放控制：暂停／继续、上一条／下一条、点选队列任一条、播放中调速；失败自动跳过并提示。
- 全局播放条与队列面板，离开详情页、切换 Tab 不中断朗读。
- 后台播放与系统媒体控制（AVSession：锁屏、控制中心、耳机／蓝牙），音频打断后按系统提示恢复。

**后续范围（P5，可独立取舍）**

- 朗读模板：字段选择与排序（内容类型／标题／作者／正文／发布时间／点赞数／评论区）、评论条数与排序、是否读评论作者、自定义过渡语。
- 连续阅读页（`ContinuousAnswerPage`）的逐答朗读改为可连播。

**不在本计划内**：朗读位置高亮与跟随滚动、朗读进度持久化与重启恢复、定时关闭。

## 2. 安卓行为基线（需对齐）

| 方面 | 安卓实现（`upstream/master`） | 说明 |
| --- | --- | --- |
| 状态机 | `ContinuousReadingPlayer.kt` | 状态 Idle／Initializing／Loading／Playing／Paused／Error；意图 Play／Pause／ResumeAfterInterruption；`generation` 使过期加载与回调失效 |
| 分块 | `splitReadingSpeechIntoChunks(text, maxLength = 120)` | 优先句末标点（含收尾引号括号），超长无句末时退到逗号分号，再硬切；不拆代理对 |
| 切篇 | `finishItem()` / `skipFailedItem()` | 读完一条加载下一条并在开头插入过渡语；加载或合成失败提示后跳过 |
| 重试 | `onFailed` | 请求错误直接跳过；合成错误、引擎错误各重建引擎一次，再失败分别跳过／进入 Error |
| 打断 | `onInterrupted` / `onInterruptionEnded` | 可恢复打断暂停后自动续播；不可恢复打断停在当前块，等用户继续 |
| 队列来源 | `ReadingQueueSourceRegistry` | 各列表页注册当前可见内容（最多 32 个来源），从当前条向后截取 |
| 问题顺序 | `articleReadingQueue()`（#708） | 首页进入的回答改按该问题回答顺序续读；其他来源队列不足时用问题回答补量 |
| 已读跳过 | `openedAnswerIdsProvider` | 仅过滤回答；当前条永不被过滤 |
| 内容解析 | `ReadingContentResolver` | 按队列条目拉取全文；模板启用评论时按热度／时间拉前 N 条 |
| 过渡语 | `renderReadingTransition()` | 默认“本条内容朗读完毕，接下来朗读第 {index} 条，共 {total} 条：{contentType}。”，无作者时去掉作者片段 |
| 平台层 | `ContentReadingService` | 前台服务 + 媒体通知 + MediaSession + 音频焦点 + WakeLock |
| UI | `ZhihuMainReadingPlayerUi.kt` | 常驻播放条（进度 x/y、上一条／播放暂停／下一条／停止、速度）＋ 队列面板 |
| 入口 | `ArticleActionsMenu`、`PinScreenChrome` | 回答／文章更多菜单“开始连续朗读”、想法页朗读按钮；会话存在时变为“停止朗读” |

## 3. 鸿蒙现状与差距

| 能力 | 现状 | 位置 |
| --- | --- | --- |
| 单篇朗读 | 有：更多菜单“朗读／停止朗读” | `ContentDetailPages.ets` `toggleSpeechPlayback()` |
| 朗读服务 | 只有 `speak`／`stop`／`shutdown`；整段一次提交并截断到 10000 字；完成后回 IDLE，无“下一条”钩子 | `platform/SpeechPlaybackService.ets` |
| 正文转文本 | 有：标题＋作者＋`parseZhihuHtml` 块文本 | `ContentDetailPages.ets` `contentSpeechText()` |
| 语音设置 | 语速、音调、音色（安卓没有音调／音色） | `ReadingSettingsPage.ets`、`data` 的 `SpeechPreferences` |
| 连续阅读页朗读 | 逐答朗读，**明确不连播** | `ContinuousAnswerPage.ets` 第 1513 行注释 |
| 队列／暂停／上下一条／分块 | 无 | — |
| 后台播放 | 无：`module.json5` 无 `backgroundModes`，未申请长时任务 | `BackgroundWorkPolicy` 仅预留 `AUDIO_PLAYBACK` 决策 |
| 系统媒体控制、音频打断 | 无 AVSession，无打断处理 | — |
| 想法详情朗读 | 无入口 | `PinDetailPage.ets`、`PeoplePinDetailPages.ets` |
| 平台接口占位 | `SpeechService` 声明了 `pause`／`resume`，实现类未实现 | `platform/PlatformServices.ets` |

可复用的现有模块：

- `QuestionAnswersController`（`QuestionAnswersState.ets`）：问题回答分页、排序、去重、代际取消，可提供“问题回答顺序”。注意不要复用 `QuestionAnswerNavigator` 的实例（它属于详情页切答，会被 `takeQuestionAnswerNavigator` 一次性消费）。
- `OpenedContentStore`（`data`）：已读身份键为 `answer:<id>` 等 `<kind>:<id>` 格式，目前只有单键 `query()`，需新增批量查询。`ContentFilterRuntimeStore` 已有一次性读取 openedKeys 的先例。
- `ContentRepository.getAnswer/getArticle/getQuestion`、`PinRepository.getPin`、`CommentRepository.getRootCommentsPage`：内容与评论解析。
- `reader` 的 `parseZhihuHtml` / `ReaderBlockKind`：文本抽取。

## 4. 与既有决定的冲突（实施前需同步修订）

1. `docs/continuous-answer-reading-plan.md` 第 152 行：“朗读启动时选定的回答……不自动连播所有回答”。本功能推翻此条，P5 需改写该行并更新 `ContinuousAnswerPage.ets` 第 1513 行注释。
2. `docs/p4/p4-8-tts-feasibility.md`：结论基于 API 24 SDK 中“未找到公开 TTS API”，与现状（API 26 编译、已接入 Core Speech Kit）不符，需加“已过时”说明并指向本文。其 §3 生命周期第 3 条“不申请后台长时任务，不自动恢复”被本功能推翻；§2 的 AST 过滤规则（跳过公式、图片 URL）和 §4 隐私约束（不记录正文）继续有效，本计划沿用。
3. 隐私：p4-8 §4 要求“无法证明引擎完全离线时，需独立说明与默认关闭开关”。现有 `SpeechPlaybackService.ensureEngine` 以 `online: 1` 创建引擎，`ReadingSettingsPage` 文案写“离线朗读”。这是现有实现的待确认点，不由本计划引入，但 P0 需一并核实 `online` 参数含义与是否产生网络请求，结论写回文档。

## 5. P0：平台能力核实与原型（门禁）

本机未安装 HarmonyOS SDK 的 API 声明文件，以下各项均**未核实**，必须先在 SDK `d.ts` 与模拟器／真机上确认，再进入 P1。结论记录到本文 §12。

| 编号 | 待核实问题 | 决定什么 |
| --- | --- | --- |
| G1 | `textToSpeech.TextToSpeechEngine` 是否有 `pause`／`resume`；单次 `speak` 文本上限（现有代码按 10000 字截断） | 有原生暂停则“继续”可从句中恢复；否则从当前块重读（与安卓 `stop()` 方案一致，块 ≤120 字时重复可接受） |
| G2 | `playType: 1`（引擎直接播放）时，应用进入后台是否继续发声；该音频流是否计入本应用的音频会话与打断事件 | 选播放方案 A 或 B（见下） |
| G3 | 长时任务 `backgroundTaskManager.startBackgroundRunning(..., AUDIO_PLAYBACK, wantAgent)` 所需权限 `ohos.permission.KEEP_BACKGROUND_RUNNING`、`module.json5` 的 `backgroundModes: ["audioPlayback"]`；AUDIO_PLAYBACK 是否必须同时接入并激活 AVSession | 后台方案是否成立 |
| G4 | 自签名、未上架安装（本项目分发方式）下长时任务与 AVSession 是否可用 | 若不可用，后台播放降级为“仅前台”，首版仍可交付其余能力 |
| G5 | 音频打断事件来源：方案 A 下是否能收到；方案 B 下 `AudioRenderer.on('audioInterrupt')` 的 `forceType`／`hintType` 映射 | 打断恢复策略 |
| G6 | 连续 `speak` 的回调顺序与 `requestId` 对应关系；`stop()` 后已排队请求是否仍回调 `onComplete`／`onStop` | 过期回调过滤规则 |

播放方案：

- **方案 A（优先尝试）**：保持 `playType: 1`，由引擎直接播放；应用侧只做 AVSession 和长时任务。改动最小，但 G2／G5 不确定。
- **方案 B（A 不成立时）**：`playType: 0` 只合成，经 `onData` 取 PCM，自建 `AudioRenderer` 播放。可获得真正的暂停／继续和可控的打断事件，代价是自管缓冲、采样率与回调时序。

P0 产物：`TechnicalLabPage` 下的原型入口（不对普通用户可见），验证“三段文本连读 → 切后台 → 锁屏控制 → 来电／其他应用抢焦点 → 恢复”全链路，并记录结论。**P0 不通过时**，后台与系统媒体控制（P3）推迟，P1／P2／P4 照常交付，并在设置页说明“朗读仅在前台进行”。

## 6. 总体结构

```text
reader/          纯函数：分块、文本抽取（无平台依赖，便于单测）
data/            偏好与存储：朗读队列偏好、模板偏好、已读批量查询
entry/platform/  平台适配：语音引擎、AVSession、长时任务
entry/pages/     播放控制器（状态机）、队列来源注册、内容解析、播放条、队列面板、设置
```

| 新文件（拟） | 模块 | 职责 | 对应安卓 |
| --- | --- | --- | --- |
| `reader/.../reader/SpeechChunker.ets` | reader | `splitSpeechChunks(text, maxLength)` | `splitReadingSpeechIntoChunks` |
| `reader/.../reader/SpeechText.ets` | reader | 由 `ReaderBlock[]` 抽取可读文本（沿用 p4-8 §2 过滤规则）；从 `contentSpeechText()` 下沉 | `htmlToReadingText` |
| `data/.../preferences/ReadingQueuePreferences.ets` | data | 队列长度、过渡语、（P5）模板字段；`normalize` 与默认值 | `ReadingPreferences` |
| `entry/.../platform/ReadingSpeechEngine.ets` | entry | 单块语音适配接口及 Core Speech Kit 实现 | `ReadingSpeechEngine` + `AndroidReadingSpeechEngine` |
| `entry/.../platform/ReadingMediaSession.ets` | entry | AVSession 元数据／控制命令、长时任务申请与释放、打断事件转发 | `ContentReadingService` |
| `entry/.../pages/ReadingPlayerController.ets` | entry | 状态机（单例），对外广播状态 | `ContinuousReadingPlayer` |
| `entry/.../pages/ReadingQueueSources.ets` | entry | 来源注册表、`queueStartingAt`、问题顺序补量、已读过滤 | `ReadingQueue.kt`、`ArticleReadingQueue.kt` |
| `entry/.../pages/ReadingContentResolver.ets` | entry | 按队列条目拉取全文（与评论），转为文本 | `ReadingContentResolver` |
| `entry/.../pages/components/ReadingPlayerBar.ets` | entry | 全局播放条与队列面板 | `ZhihuMainReadingPlayerUi.kt` |

现有 `SpeechPlaybackService` 在 P1 由 `ReadingSpeechEngine` 吸收：单篇朗读改为“长度为 1 的队列”，避免两套引擎实例争用；`speechPlaybackSnapshot`／`speechPlaybackTick` 两个 AppStorage 键在迁移完成后删除。`PlatformServices.ets` 的占位 `SpeechService` 一并清理或改为新接口。

## 7. 关键设计

### 7.1 状态机（`ReadingPlayerController`）

按安卓 `ContinuousReadingPlayer` 逐项移植，ArkTS 约束下的改写点：

- 显式类型：状态、意图、失败种类用 `enum`；队列条目、播放状态、启动请求用 `interface`，不用对象字面量推断。
- 状态广播走 AppStorage（`readingPlayerState` 快照 ＋ `readingPlayerTick`），页面用 `@StorageProp` + `@Watch` 订阅，遵守 AGENTS.md“跨页面信号一律走 AppStorage 广播”的约束。
- 异步与失效：沿用 `generation`（每次换条／停止／暂停自增）与 `activeUtterance` 双重校验；`requestId` 编码 `generation_index_chunk_sequence`，回调不匹配即丢弃（对应 G6）。
- 加载用 `Promise`，不可取消时以 `generation` 判断丢弃结果（ArkTS 无协程取消）。
- 暂停：G1 有原生暂停则保留句中位置（`retainedUtterance`），否则 `stop` 并在继续时重读当前块。
- 账号切换：订阅全局会话广播 `sessionStateTick`（AppShell 已用 `@StorageProp` + `@Watch` 监听），会话身份变化即 `stop()` 并清空队列，防止用旧账号身份继续拉取正文；页面级的 `accountGeneration`（如 `ContinuousAnswerPage` 的 `accountGuard`）只管页面自身，不能作为播放器的信号。
- 单例生命周期：随 `EntryAbility` 创建；`onDestroy` 时 `close()` 释放引擎、AVSession 与长时任务。

### 7.2 语音引擎适配（`ReadingSpeechEngine`）

接口只负责“读一块”，队列、重试、切篇全部在控制器：

```ts
// 示意，最终按 ArkTS 显式类型规则落地
interface ReadingSpeechEngine {
  setListener(listener: ReadingSpeechListener | undefined): void;
  initialize(preferences: SpeechPreferences): void;   // 异步完成后回调 onReady / onInitializationFailed
  speak(text: string, utteranceId: string): void;
  pause(): boolean;                                   // false = 不支持，控制器改为重读当前块
  resume(): boolean;
  setSpeed(speed: number): void;                      // 不支持热更新时由控制器停止并重读当前块
  stop(): void;
  close(): void;
}
```

- 音色、音调、语言沿用 `SpeechPreferences`（这是鸿蒙版独有优势，保留）。
- 现有语速设置 `readingSpeechSpeed` 直接作为播放速度来源；播放条调速写回同一键，设置页与播放条始终一致。
- 错误映射：参数／文本错误 → `Request`（跳过本条）；合成失败 → `Synthesis`（重建一次）；引擎不可用 → `Engine`（重建一次后进入 Error）。具体错误码在 P0 记录后填写，不预先编造。

### 7.3 队列构建（`ReadingQueueSources`）

- **来源注册**：列表页在数据变化时调用 `registerReadingQueueSource(sourceId, items)`，只存 `ReadingQueueItem` 元数据（类型、id、标题、作者、questionId），不存正文；最多保留 32 个来源，超出按最旧淘汰。被屏蔽／过滤的条目不注册。
- **来源 id 传递**：现有 `AppDestination` 的 `ANSWER`／`ARTICLE`／`PIN` 只带 `id`。新增可选字段 `readingSourceId`，由列表页导航时填入；深链与历史路由解码对该字段做格式校验（`^[a-z]+:[A-Za-z0-9_:-]{1,64}$`），非法即丢弃，不影响打开内容。
- **首版注册来源**：首页（`HomeFeedPage`）、关注（`FollowingFeedPage`）、问题回答列表（`ContentDetailPages` 问题分支）、搜索（`SearchPage`）、收藏夹内容（`CollectionContentPage`）、阅读历史（`ReadHistoryPage`／`LocalHistoryPage`）。个人主页、频道等按工作量放入 P5。
- **问题顺序（#708）**：回答从首页进入（`readingSourceId` 以 `home:` 开头）时，忽略首页来源，改用新的 `QuestionAnswersController` 实例按问题默认排序取当前回答之后的回答；其他来源不足 `queueLimit` 时也用它补量。补量失败只记录日志并返回已有队列。
- **已读过滤**：`OpenedContentStore` 新增 `queryOpenedKeys(keys: Array<string>): Promise<Array<string>>`（单次 `in` 查询），过滤候选中的已读回答；当前条永不过滤；文章、想法不过滤（与安卓一致）。
- **长度**：默认 5，范围 1–100；候选先多取，过滤后再截断，保证跳过已读后仍能填满。

### 7.4 内容解析与文本

- 回答／文章／问题走 `ContentRepository`，想法走 `PinRepository`；解析器持独立仓库实例，不与详情页共用请求（避免单飞冲突，参照连续阅读计划 §4 的做法）。
- 文本由 `reader` 的纯函数从 `ReaderBlock[]` 抽取：标题、列表项、段落取文本；图片、公式、分隔线跳过；视频链接卡片跳过（对齐上游 #659）。
- 首版固定拼接“标题 → 作者 → 正文”，与现有单篇朗读一致；P5 才引入可配置模板与评论。
- 正文只在内存中保留到该条读完；不写日志、RDB、缓存（p4-8 §4）。

### 7.5 后台与系统媒体控制（P3，取决于 P0）

- `module.json5`：`EntryAbility` 增加 `backgroundModes: ["audioPlayback"]`；`requestPermissions` 增加 `ohos.permission.KEEP_BACKGROUND_RUNNING`。
- 开始播放时创建并激活 AVSession，设置元数据（标题、作者、`第 x/y 条`），注册 `play`／`pause`／`playNext`／`playPrevious`／`stop` 命令；状态变化同步 `playbackState`。
- 进入 Playing 时申请长时任务，Paused 超过一段时间或 Idle 时释放（具体时长在 P0 结合系统规则确定）。
- `BackgroundWorkPolicy` 的 `AUDIO_PLAYBACK` 分支保持 `CONTINUOUS_USER_VISIBLE`，`reason` 改为实际用途。
- 打断：可恢复打断（`hintType` 为暂停类）→ `pause(resumeAutomatically = true)`；恢复提示 → `play()`；不可恢复（如设备断开）→ 普通暂停。

### 7.6 界面

- **入口**：
  - 回答／文章更多菜单：“朗读”改为“连续朗读”，会话存在时为“停止朗读”；能注册到来源时队列为多条，否则为 1 条（等同旧行为）。
  - 想法详情页：新增同样的菜单项。
  - 连续阅读页逐答菜单：P5 改为以当前回答为起点、按连续流顺序建队列。
- **播放条**：AppShell 级悬浮胶囊，位于底栏上方，有会话时显示；内容为当前标题、`x/y`、上一条／播放暂停／下一条、展开按钮。沉浸阅读模式下隐藏（复用 `detailImmersiveActive`）。按钮与进度条使用 `resolvedThemeColor`；材质按 AGENTS.md 运行时门禁（`supportsSystemMaterial()`）选择 `systemMaterial` 或模糊兜底。
- **队列面板**：半模态列表，当前项高亮；点选即 `playAt(index)`；每项可“打开”跳转到对应详情页；底部有语速滑条与“停止并清空”（中性灰，不用主题色）。
- **设置**：`ReadingSettingsPage`（“朗读与播放”）新增“连续朗读条数”“过渡语”；同步 `SettingsSearchIndex` 与其单测。

## 8. 分期

| 阶段 | 内容 | 完成标准 |
| --- | --- | --- |
| P0 | §5 平台核实与原型 | G1–G6 结论写入 §12；确定方案 A／B 与后台是否可行 |
| P1 | `reader` 分块与文本抽取；`ReadingSpeechEngine`；`ReadingPlayerController`；单篇朗读迁移为 1 条队列 | 单篇长文（>10000 字）完整读完；暂停／继续／调速可用；旧入口行为无回归 |
| P2 | 来源注册与 `readingSourceId` 路由字段；问题顺序补量；已读批量查询；回答／文章／想法入口 | 从首页、问题页、搜索、收藏、历史进入均能按预期顺序连读；已读回答被跳过；失败条目跳过并提示 |
| P3 | AVSession、长时任务、打断处理（P0 通过时） | 锁屏与耳机控制可用；切后台持续朗读；来电后按提示恢复 |
| P4 | 全局播放条、队列面板、设置项与设置搜索 | 跨页面、切 Tab 不中断；队列点选、打开、停止可用；深浅色与主题色正确 |
| P5 | 朗读模板与评论朗读；连续阅读页连播；更多来源 | 模板预览与实际朗读一致；评论按条数和排序朗读 |

每阶段独立可交付、独立提交；P3 不通过不阻塞 P4。

## 9. 测试

**Hypium 单测**（注册到 `entry/src/test/List.test.ets`）：

- 分块：中英文句末、引号括号收尾、无标点超长、逗号回退、emoji 代理对、空白与空串。
- 文本抽取：公式／图片／视频卡片跳过；内联公式段落只保留文本 run。
- 过渡语渲染：`{index}`／`{total}`／`{contentType}`／`{title}`／`{author}` 替换；无作者时去掉作者片段。
- 队列构建：来源截取与去重；当前条不在来源中；首页回答走问题顺序；补量顺序校验（来源后续与补量前缀不一致时不拼接）；已读过滤不影响当前条；长度截断。
- 状态机（fake 引擎）：正常连读、过期回调丢弃、暂停时到达的完成回调不播下一块、合成失败重建一次后跳过、引擎连续失败进入 Error、末条结束回 Idle、播放中调速、账号切换停止。
- 偏好：`normalize` 越界值、非法 JSON 回退默认。
- 路由：`readingSourceId` 合法／非法值解码。

**设备验证**（默认模拟器 `ZhihuPlus_API23`，后台与 AVSession 另需真机）：

- API 23 与 API 26 各一次：首页连读 5 条、问题页连读、搜索结果连读。
- 长文 >10000 字完整读完；暂停 30 秒后继续。
- 切后台、锁屏、锁屏控制上一条／下一条；耳机拔出；其他应用播放音乐抢焦点。
- 切换账号、退出登录时立即停止。
- 深色模式、多种主题色下播放条与面板配色。

## 10. 风险

| 风险 | 影响 | 应对 |
| --- | --- | --- |
| 自签名安装下后台长时任务不可用（G4） | 无法后台朗读 | 降级为前台朗读并在设置页说明；其余功能照常 |
| 引擎无原生暂停（G1） | 继续时重读当前块 | 块上限 120 字，重复至多一句 |
| 引擎直接播放无法接打断事件（G2／G5） | 来电后不暂停或不恢复 | 改用方案 B 自建 `AudioRenderer` |
| 首页来源随刷新变化 | 队列与用户看到的列表不一致 | 开始朗读时对来源做快照，播放期间不随列表刷新变化 |
| 大量拉取全文触发风控 | 请求被拒 | 只在轮到该条时加载（不预取整队）；沿用现有 HTTP client 与风控处理 |
| `ContentDetailPages.ets`（4400+ 行）继续膨胀 | 维护困难 | 入口只调用控制器 API；队列与解析逻辑全部放在新文件 |

## 11. 待确认问题

1. 首版是否包含朗读模板与评论朗读（当前计划放在 P5）？
2. 首版注册哪些列表来源（当前计划：首页、关注、问题、搜索、收藏、历史）？
3. 单篇“朗读”入口是否完全替换为“连续朗读”，还是两个入口并存？
4. 若 P0 证实后台不可用，是否仍发布前台版连续朗读？

## 12. P0 结论记录

### 12.1 SDK 声明核实（2026-12-15，DevEco SDK HarmonyOS 26.0.1）

| 编号 | 结论 | 依据 |
| --- | --- | --- |
| G1 | `TextToSpeechEngine.pause()`／`resume()` 存在，但 `@since 26.0.1`；单次 `speak` 文本不超过 10000 字，超长或为空抛 `1002300001` | `hms/ets/api/@hms.ai.textToSpeech.d.ts` |
| G2 | `createEngine` 的 `extraParams` 支持 `isBackStage: true`（声明“支持后台播报”）；是否仍需长时任务保活待设备验证 | 同上 `CreateEngineParams.extraParams` |
| G3 | `backgroundTaskManager.startBackgroundRunning(context, BackgroundMode.AUDIO_PLAYBACK, wantAgent)` 需 `ohos.permission.KEEP_BACKGROUND_RUNNING`；AVSession 提供 `play/pause/stop/playNext/playPrevious` 命令与 `setAVMetadata/setAVPlaybackState` | `openharmony/ets/api/@ohos.resourceschedule.backgroundTaskManager.d.ts`、`@ohos.multimedia.avsession.d.ts` |
| G4 | 待设备验证（自签名安装下长时任务、AVSession 是否可用） | — |
| G5 | 引擎直接播放，SDK 未提供音频打断回调；以引擎 `onStop`（非本应用发起）视为中断 | — |
| G6 | `requestId` 只允许字母、数字和汉字；`onComplete` 的 `type` 0 为合成完成、1 为播放完成 | `SpeakParams.requestId`、`CompleteResponse.type` |

补充：`createEngine` 的 `online` 取值 **1 为离线模式**（0 在线模式“暂不支持”），现有实现即离线，§4 第 3 条的隐私疑点不成立。

### 12.2 实现选择

- 采用方案 A（引擎直接播放）。API 26 设备用原生暂停／继续，API 23–25 从当前块重读。
- 分块按“窗口内最后一个句末”断开（上游为首个句末即断），减少逐块合成的停顿；块上限 120 字。
- 来源注册改为“点击时快照”：列表页点开内容时记录列表快照与内容所属来源，不需要改动路由参数（§7.3 的 `readingSourceId` 路由字段未采用）。
- 首版来源：首页、关注／热榜频道、问题回答列表、搜索、收藏夹内容、在线／本地历史。
- 连续阅读页（`ContinuousAnswerPage`）仍按单条朗读，留待 P5。

### 12.3 待设备验收

- API 23 与 API 26：首页、问题页、搜索、收藏、历史进入的连读顺序；跳过已读回答；失败条目跳过提示。
- 长文（>10000 字）完整读完；暂停后继续（API 26 句中继续，API 23 重读当前块）；播放中调速。
- 切后台、锁屏后继续播报；锁屏与控制中心的播放／暂停／上一条／下一条；来电、其他应用播放时的行为。
- 播放条在顶层页签与详情页的位置、深浅色与主题色、队列面板跳转与“打开”。
- 退出登录、切换身份时立即停止。

### 12.4 真机验收记录（2026-12-16，API 26 手机，系统 7.0.0.130）

通过：

- 首页打开回答 → “连续朗读”：队列按该回答所属问题顺序组成（1/5…5/5），队列面板、语速切换（1.5× 生效于当前块重读）、下一条正常；五条读完后会话结束并释放长时任务。
- 回到桌面后继续播报，并跨条目加载下一条；应用进入后台约 30 秒后被系统冻结，但语音服务的回调会解冻进程，播报不中断。
- 熄屏锁屏后继续播报至队列结束。

发现并已修复：

- 原生 `pause()` 成功后引擎还会回调 `onStop`，`type` 为 2（"pause success"，SDK 文档只列 0/1）。此前被当成中断，继续时从当前块开头重读；现在忽略该回调，实测 `resume()` 从句中继续，读完后正常接下一块。
- 播放条与队列面板的“上一条／下一条”可用状态以 @Builder 基本类型参数按值传入，不随播放状态刷新（“上一条”始终置灰）；改为在 @Builder 内按按钮角色求值。

未解决：

- **锁屏与控制中心不显示媒体卡片**。AVSession 已创建并激活，但不是系统的 top session：音频由语音服务进程（`hiai.tts`）渲染，系统不把这路播放算到本应用名下。系统还对本应用的 AUDIO_PLAYBACK 长时任务建了“疑似空挂”检查，长时间播放有被系统收回的风险。根治办法是改为只合成（speak extraParams `playType` 0，d.ts 未列该字段，以官方指南为准，需实测）+ `onData` 取 PCM（需按序号排序），由本应用的 AudioRenderer 播放；改动较大，待决定。
- API 23 设备、来电与其他应用抢占音频、长文（>10000 字）未测。

## 13. 改用系统朗读控件 TextReader（2026-12-16）

自建方案（Core Speech Kit 逐块 `speak` + 自建状态机、播放条与 AVSession）真机上锁屏与控制中心不出卡片（音频由语音服务进程渲染，本应用的 AVSession 成不了 top session），且分句、暂停、长时任务都要自己处理。Speech Kit 自带朗读控件 `TextReader`（`@kit.SpeechKit`，自 5.0.0(12)，覆盖 API 23 最低线）直接接收文章列表，已整体替换。

### 13.1 分工

- 系统控件：分句合成与播放、播放面板（封面/内容页、列表、音色、语速、上一条/下一条、按句快进快退、进度）、悬浮小窗、通知与播控中心、后台长时任务（`keepBackgroundRunning`）。
- 本应用（`entry/.../pages/ReadingPlayerRuntime.ets`）：
  - 组队列：沿用 `ReadingQueue`（点开时的来源快照、首页回答改按问题顺序、跳过已读、条数上限）。
  - 正文：首条开播前拉取并随列表交给 `TextReader.start`；其余条目后台预取进缓存，控件切到该条时回调 `on(setArticle, id)`，再以 `setArticle(readInfo)` 交付（缓存未命中则先拉取）。
  - 过渡语接在上一条正文末尾；回答标题前缀作者（同一问题的多条回答标题相同，列表里难以区分）。
  - `on(stateChange)` 维护当前条目与状态，经 `readingPlayerTick` 驱动详情页“连续朗读/停止朗读”；`clickArticle` 打开对应内容；`requestMore` 回 `loadMore([], true)`；登录态变化时停止，应用销毁时 `release`。
  - `EntryAbility.onWindowStageCreate` 中 `WindowManager.setWindowStage`（控件面板依赖）。
- 移除：自建控制器、Core Speech 引擎适配、AVSession/长时任务封装、自建播放条、分块函数；设置页“语音”分组（语速、音调、音色）移除，改在朗读面板中调整（`SpeechPreferences` 数据层保留未用）。

### 13.2 真机记录（API 26 手机）

- 首页回答 → “连续朗读”：面板列表为同一问题的 5 条回答；悬浮小窗与面板正常；“下一条”触发 `setArticle` 回调并交付缓存正文，自动读完一条后接下一条。
- 本应用 AVSession 成为 top session，控制中心显示标题、作者与上一条/暂停/下一条；音频由本应用进程播放。
- 踩坑：主动调用 `TextReader.setArticle` 会立即切到该条播放，预取结果因此只进缓存，不主动推给控件。
- 日志中 `startBackgroundRunning` 报 9800005（“已申请过长时任务”），为控件切条时重复申请，不影响播放。
- 未测：锁屏卡片（控制中心已出卡片）、熄屏长时间播放、来电与其他应用抢占、API 23、长文、面板标题点按打开内容；控件是否朗读标题未确认（正文只含正文与过渡语）。

### 13.3 朗读模板与队列顺序（2026-12-16，按上游 #550 补齐）

- **队列顺序**：按开始朗读的页面续读——推荐页接着读推荐列表，问题页接着读问题下的回答，其他列表同理。去掉了“首页回答改按问题顺序”（上游 #705/#708 的改法），问题回答只用于来源不足时补量、或没有来源（链接直达）时续读。真机：从推荐页第 1 条开始，面板列表与推荐页顺序一致。
- **朗读模板**（设置 → 朗读与播放 → 朗读内容）：内容类型、标题、作者、正文、发布时间、点赞数、评论区可逐项开关并上移/下移调整顺序；发布时间可选绝对时间或“最后编辑于 N 天 N 小时前”（精确到秒/时/天）；评论区可选前 1–50 条、按热度/按时间、是否读评论作者，只在启用评论区时请求评论；页面底部有占位预览。默认与上游一致：内容类型、标题、作者、正文。
- 实现：偏好合并为 `data` 的 `ReadingPreferences`（逐项存储，字段列表以逗号分隔）；文本由 `entry/.../pages/ReadingSpeechTemplate.ets` 纯函数生成（有单测）；想法没有标题，标题字段自动跳过。
- 真机：开启点赞数与评论区后，面板“内容”页依次为正文、“点赞数：2555。”、“第1条评论。评论作者：…。…”，最后是过渡语。

### 13.4 推荐页读到底自动续载（2026-12-16）

- 列表页登记来源时可附带续载函数（`ReadingSourceLoader`：让该页再加载一页并返回当前全部条目）；推荐页接入，用的是页面自己的 `HomeFeedController.loadMore`（同一份列表，屏蔽与过滤规则一致；页面正在加载时先等它结束）。
- 开播后若队列不足“连续朗读条数”，后台按来源顺序续载、跳过已读回答，直到达到上限或来源两次不增长（视为到底），新条目同时预取正文；控件读到原队尾发出 `requestMore` 时，再以 `loadMore` 连同正文交付，未满上限时 `isEnd` 为 false，下次到队尾继续续载。
- 朗读文本改为交付时生成，原队尾那条也能读出接下一条的过渡语。
- 真机踩坑：① 主动调用 `loadMore`（不在 `requestMore` 回应中）时，`queryReadState` 显示已入列表，但面板列表不刷新；② ReadInfo 设了 `category` 时，续载条目落到另一个分类，切到它时控件报“article not found”、进度 00:00 卡住。现在只在 `requestMore` 时交付，且不设 `category`（面板列表不再显示“回答”分组标题）。
- 真机：从推荐页第 1 条开始（条数上限 20，点开时列表有 9 条），后台续载 +11；跳到第 9 条时控件请求更多并收到 11 条，继续读到第 15 条以后，面板列表显示到第 19、20 条。

### 13.5 自绘播放胶囊与更多续载来源（2026-12-16）

- **播放胶囊**：关闭系统悬浮小窗（`isMinibarNeeded: false`，系统小窗样式不可定制），改为应用自绘 `ReadingPlayerCapsule`：与详情页底部操作胶囊同款 `GlassCapsule` 玻璃材质，只有四个图标——主题色播放/暂停、详情（三横线图标 `line_3_horizontal`，展开系统朗读面板）、下一条、停止。系统面板的展开由 `TextReader.showPanel()` 完成，接口没有动画参数，应用无法给它加过渡。关闭小窗后 `start` 会直接拉起全屏面板，开播后立即 `hidePanel`，留在当前页。
  - 回答/文章/问题详情页：胶囊画在页面自己的底部悬浮层里，叠在收藏/评论/更多胶囊这一侧的上方，外缘与该胶囊对齐（在右侧右缘对齐、在左侧左缘对齐，缩进取自操作胶囊上报的玻璃外缘）；智感握姿换边时复用底部胶囊的换位过渡（`gripSwapTransition`，位移 + 淡入淡出、同一弹簧曲线）。想法详情页叠在右侧操作胶囊上方并右缘对齐。
  - 其他页面：根壳兜底绘制，顶层页签浮在底部页签栏上方、其他页面贴底右侧；栈顶为上述详情页或沉浸阅读时不绘制。
- **续载来源**：关注页（推荐、动态）、问题页回答列表、用户主页的回答/文章/动态列表都登记了续载函数（公共等待逻辑 `loadNextPageForReading`）；热榜、日报、搜索、收藏、历史仍只用点开时已加载的条目。
- 修复：用户主页列表此前没有登记来源，从主页回答开始朗读时退回“同问题下的回答”，现在按主页列表顺序续读。
- 验证：构建与 Hypium 1199/1199 通过；真机左右两种握持判定下胶囊外缘分别与收藏/评论胶囊左缘、右缘对齐（修正前右侧时两侧都加缩进导致成了左对齐），开播后不再弹出全屏面板。换边动画过程、想法页对齐、关注/问题/用户主页续载未在真机上看过。

### 13.6 合并 main 后的朗读行为

- 系统不支持 TextReader 时跳过窗口登记，用户点击朗读会收到提示，不请求正文或评论。系统接受了启动请求但 10 秒内未回传首条播放状态时停止本次朗读，并提示检查语音服务。
- 列表来源的回答只沿原列表续读。当前回答位于末尾或后面全是已读回答时，保留当前回答作为下一页的定位依据。只有没有来源的回答（例如链接直达）才按问题默认顺序续读。
- 连续阅读页的逐答菜单保留“朗读本回答”，新增“从本回答开始连续朗读”。后者使用当前页的回答顺序和分页控制器，跳过后续已读回答，遵循朗读条数上限。
