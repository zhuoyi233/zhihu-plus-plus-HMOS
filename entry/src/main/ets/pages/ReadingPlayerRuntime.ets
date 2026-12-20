import { hilog } from '@kit.PerformanceAnalysisKit';
import { TextReader, ReadStateCode } from '@kit.SpeechKit';
import {
  AppPreferencesStore,
  ChannelContentItem,
  CommentContentKind,
  CommentItem,
  CommentPage,
  CommentRepository,
  ContentRepository,
  defaultReadingPreferences,
  OpenedContentStore,
  PinRepository,
  QuestionAnswerFeedPage,
  QuestionAnswerFeedRepository,
  QuestionAnswerSortOrder,
  ReadingPreferences,
  readingShouldLoadComments
} from 'data';
import { parseZhihuHtml, renderSpeechTransition, speechTextFromBlocks } from 'reader';
import { getAbilityContext } from '../entryability/AbilityContextHolder';
import { HarmonyOSCapabilities } from '../common/platform/HarmonyOSCapabilities';
import { ReadingStartWatch } from './ReadingStartWatch';
import {
  buildReadingQueue,
  ReadingContentKind,
  readingItemKey,
  readingKindLabel,
  readingQueueItem,
  ReadingQueueItem,
  ReadingQueueSourceMatch,
  readingContinuation,
  readingQueueSources,
  ReadingSourceLoader
} from './ReadingQueue';
import { buildReadingSpeechText, ReadingComment, ReadingSpeechSource } from './ReadingSpeechTemplate';

/**
 * 连续朗读运行时：基于系统朗读控件 TextReader（Speech Kit）。
 *
 * 系统控件负责分句合成、播放面板、通知栏与播控中心、后台播放、语速与音色；悬浮播放条由应用自绘
 * （ReadingPlayerCapsule，跟随详情页底部操作胶囊与智感握姿）；
 * 本模块只负责
 * - 按来源列表与已读记录组成朗读列表（ReadingQueue）；来源可续载时（如推荐页），队列不足上限会
 *   在开播后和控件读到队尾（requestMore）时让列表页再加载一页，接着往后读；
 * - 按朗读模板（内容类型、标题、作者、正文、发布时间、点赞数、评论）生成每条的朗读文本（ReadingSpeechTemplate）；
 * - 以会话仓库拉取每条内容的正文：首条随列表交给控件；其余在后台预取进缓存，控件切到该条时
 *   回调 setArticle(id)，再以 setArticle(readInfo) 交付正文（主动调用 setArticle 会让控件立即切到该条播放，
 *   所以预取结果只进缓存，不主动推给控件）；
 * - 经 AppStorage 广播播放状态（readingPlayerTick）、提示（readingPlayerMessageTick）
 *   与“打开内容”请求（readingOpenRequestTick），页面以 @StorageProp 订阅。
 */

export const READING_PLAYER_TICK_KEY: string = 'readingPlayerTick';
export const READING_PLAYER_MESSAGE_KEY: string = 'readingPlayerMessage';
export const READING_PLAYER_MESSAGE_TICK_KEY: string = 'readingPlayerMessageTick';
export const READING_OPEN_REQUEST_TICK_KEY: string = 'readingOpenRequestTick';
const QUESTION_ORDER_MAX_PAGES: number = 3;
/** 朗读评论最多翻的页数（每页约 20 条，上限 50 条评论）。 */
const COMMENT_MAX_PAGES: number = 3;
/** 一次续载最多让来源加载的页数（来源页可能全被已读或屏蔽过滤掉）。 */
const MAX_EXTEND_ATTEMPTS: number = 3;
const READER_PANEL_NAME: string = '知乎Plus';
const LOG_DOMAIN: number = 0x0000;
const LOG_TAG: string = 'ZhReading';

export interface ReadingRuntimeDependencies {
  contentRepositoryFactory: () => ContentRepository;
  pinRepositoryFactory: () => PinRepository;
  questionAnswerFeedFactory: () => QuestionAnswerFeedRepository;
  commentRepositoryFactory: () => CommentRepository;
  openedContentStore: OpenedContentStore;
  preferencesStore: AppPreferencesStore;
}

interface ResolvedReadingContent {
  item: ReadingQueueItem;
  source: ReadingSpeechSource;
}

let dependencies: ReadingRuntimeDependencies | undefined = undefined;
let initialization: Promise<void> | undefined = undefined;
/** 每次开始朗读递增；旧列表的后台预取结果作废。 */
let generation: number = 0;
const startWatch: ReadingStartWatch = new ReadingStartWatch();
let queue: Array<ReadingQueueItem> = [];
let readingPreferences: ReadingPreferences = defaultReadingPreferences();
/** 已拉取的内容（朗读文本在交付时按当时的队列生成，续载后过渡语也能接上）。 */
const resolvedContent: Map<string, ResolvedReadingContent> = new Map<string, ResolvedReadingContent>();
/** 拉取失败条目的替代文本。 */
const failedText: Map<string, string> = new Map<string, string>();
let sourceLoader: ReadingSourceLoader | undefined = undefined;
let sourceExhausted: boolean = false;
let extending: Promise<Array<ReadingQueueItem>> | undefined = undefined;
/** 已交给控件的条目数；后台续载的条目先只进队列，控件请求更多（requestMore）时再交付。 */
let deliveredCount: number = 0;
const pending: Map<string, Promise<void>> = new Map<string, Promise<void>>();
let currentKey: string = '';
let currentState: ReadStateCode = ReadStateCode.WAITING;
let openRequest: ReadingQueueItem | undefined = undefined;

function bump(key: string): void {
  AppStorage.setOrCreate(key, (AppStorage.get<number>(key) ?? 0) + 1);
}

function showMessage(message: string): void {
  AppStorage.setOrCreate(READING_PLAYER_MESSAGE_KEY, message);
  bump(READING_PLAYER_MESSAGE_TICK_KEY);
}

function errorText(error: Object, fallback: string): string {
  if (error instanceof Error && error.message.trim().length > 0) {
    return error.message;
  }
  return fallback;
}

function bodyOrExcerpt(html: string, excerpt: string): string {
  const body = speechTextFromBlocks(parseZhihuHtml(html));
  return body.length > 0 ? body : excerpt.trim();
}

function commentKindOf(kind: ReadingContentKind): string {
  switch (kind) {
    case ReadingContentKind.ARTICLE:
      return CommentContentKind.ARTICLE;
    case ReadingContentKind.QUESTION:
      return CommentContentKind.QUESTION;
    case ReadingContentKind.PIN:
      return CommentContentKind.PIN;
    default:
      return CommentContentKind.ANSWER;
  }
}

/** 按设置的排序取前 N 条可读评论（跳过已删除、审核中与折叠的评论）；只在启用评论朗读时调用。 */
async function loadComments(deps: ReadingRuntimeDependencies, item: ReadingQueueItem,
  preferences: ReadingPreferences): Promise<Array<ReadingComment>> {
  const comments: Array<ReadingComment> = [];
  const repository = deps.commentRepositoryFactory();
  let cursor: string | undefined = undefined;
  try {
    for (let page = 0; page < COMMENT_MAX_PAGES && comments.length < preferences.commentCount; page++) {
      const result: CommentPage = await repository.getRootCommentsPage(commentKindOf(item.kind), item.id,
        preferences.commentOrder, cursor);
      result.items.forEach((comment: CommentItem): void => {
        if (comments.length >= preferences.commentCount || comment.isDelete || comment.reviewing ||
          comment.collapsed) {
          return;
        }
        const body = bodyOrExcerpt(comment.contentHtml, '');
        if (body.length > 0) {
          comments.push({ author: comment.author.name, body: body });
        }
      });
      if (result.cursor.isEnd || result.cursor.next === undefined) {
        break;
      }
      cursor = result.cursor.next;
    }
  } catch (error) {
    // 评论失败不影响正文朗读。
    hilog.warn(LOG_DOMAIN, LOG_TAG, 'comments failed %{public}s', readingItemKey(item));
  }
  return comments;
}

async function resolveContent(deps: ReadingRuntimeDependencies, item: ReadingQueueItem,
  preferences: ReadingPreferences): Promise<ResolvedReadingContent> {
  const comments: Promise<Array<ReadingComment>> = readingShouldLoadComments(preferences) ?
    loadComments(deps, item, preferences) : Promise.resolve([]);
  switch (item.kind) {
    case ReadingContentKind.ANSWER: {
      const answer = await deps.contentRepositoryFactory().getAnswer(item.id);
      const title = (answer.questionTitle ?? '').trim().length > 0 ? (answer.questionTitle ?? '') : item.title;
      const author = answer.author?.name ?? item.author;
      return {
        item: { kind: item.kind, id: item.id, title: title, author: author, questionId: answer.questionId },
        source: { kind: item.kind, title: title, author: author,
          body: bodyOrExcerpt(answer.contentHtml, answer.excerpt), publishedAt: answer.createdAt,
          updatedAt: answer.updatedAt, voteUpCount: answer.voteupCount, comments: await comments }
      };
    }
    case ReadingContentKind.ARTICLE: {
      const article = await deps.contentRepositoryFactory().getArticle(item.id);
      const author = article.author?.name ?? item.author;
      return {
        item: { kind: item.kind, id: item.id, title: article.title, author: author, questionId: '' },
        source: { kind: item.kind, title: article.title, author: author,
          body: bodyOrExcerpt(article.contentHtml, article.excerpt), publishedAt: article.createdAt,
          updatedAt: article.updatedAt, voteUpCount: article.voteupCount, comments: await comments }
      };
    }
    case ReadingContentKind.QUESTION: {
      const question = await deps.contentRepositoryFactory().getQuestion(item.id);
      const author = question.author?.name ?? '';
      return {
        item: { kind: item.kind, id: item.id, title: question.title, author: author, questionId: '' },
        source: { kind: item.kind, title: question.title, author: author,
          body: bodyOrExcerpt(question.detailHtml, ''), publishedAt: question.createdAt,
          updatedAt: question.updatedAt, voteUpCount: -1, comments: await comments }
      };
    }
    case ReadingContentKind.PIN: {
      const pin = await deps.pinRepositoryFactory().getPin(item.id);
      const author = pin.author.name;
      // 想法没有标题：列表显示“某某的想法”，朗读模板的标题字段留空跳过。
      return {
        item: { kind: item.kind, id: item.id, title: author.length > 0 ? `${author}的想法` : '想法',
          author: author, questionId: '' },
        source: { kind: item.kind, title: '', author: author, body: bodyOrExcerpt(pin.contentHtml, ''),
          publishedAt: pin.createdAt, updatedAt: pin.updatedAt, voteUpCount: pin.likeCount, comments: await comments }
      };
    }
    default:
      throw new Error('不支持朗读该类型的内容');
  }
}

function textInfo(text: string, clickable: boolean): TextReader.TextInfo {
  return { text: text, isClickable: clickable };
}

/** 过渡语接在上一条正文末尾：控件如何朗读标题不影响“读完 → 过渡 → 下一条”的顺序。 */
function transitionAfter(index: number): string {
  const next = queue[index + 1];
  if (next === undefined || readingPreferences.transitionText.trim().length === 0) {
    return '';
  }
  return renderSpeechTransition(readingPreferences.transitionText, {
    index: index + 1,
    total: queue.length,
    contentTypeLabel: readingKindLabel(next.kind),
    title: next.title,
    author: next.author
  });
}

/** 面板列表只显示标题：同一问题的多条回答标题相同，前缀作者以便区分。 */
function displayTitle(item: ReadingQueueItem): string {
  const title = item.title.length > 0 ? item.title : readingKindLabel(item.kind);
  if (item.kind === ReadingContentKind.ANSWER && item.author.trim().length > 0) {
    return `${item.author.trim()}：${title}`;
  }
  return title;
}

function readInfoOf(item: ReadingQueueItem, body: string | undefined): TextReader.ReadInfo {
  const info: TextReader.ReadInfo = {
    id: readingItemKey(item),
    title: textInfo(displayTitle(item), true),
    // 不设 category：控件按分类分组，续载（loadMore）的条目会落到找不到的分类里，切下一条时报“article not found”。
    author: textInfo(item.author, false)
  };
  if (body !== undefined) {
    info.bodyInfo = body;
  }
  return info;
}

function indexOfKey(key: string): number {
  return queue.findIndex((item: ReadingQueueItem): boolean => readingItemKey(item) === key);
}

function storeResolved(index: number, resolved: ResolvedReadingContent): void {
  queue[index] = resolved.item;
  resolvedContent.set(readingItemKey(resolved.item), resolved);
}

function hasContent(key: string): boolean {
  return resolvedContent.has(key) || failedText.has(key);
}

/** 交付时生成朗读文本：模板字段 + 接下一条的过渡语（按当时的队列计算）。 */
function bodyFor(key: string): string | undefined {
  const index = indexOfKey(key);
  const resolved = resolvedContent.get(key);
  const failed = failedText.get(key);
  if (index < 0 || (resolved === undefined && failed === undefined)) {
    return undefined;
  }
  const text = resolved !== undefined ? buildReadingSpeechText(resolved.source, readingPreferences) : (failed ?? '');
  const transition = transitionAfter(index);
  return transition.length > 0 ? `${text}\n${transition}` : text;
}

/** 拉取某条正文进缓存；同一条并发请求合并。 */
function fetchContent(key: string): Promise<void> {
  const running = pending.get(key);
  if (running !== undefined) {
    return running;
  }
  const deps = dependencies;
  const index = indexOfKey(key);
  if (deps === undefined || index < 0) {
    return Promise.resolve();
  }
  const owner = generation;
  const task = resolveContent(deps, queue[index], readingPreferences).then((resolved: ResolvedReadingContent): void => {
    if (owner !== generation) {
      return;
    }
    storeResolved(index, resolved);
  }).catch((error: Object): void => {
    if (owner !== generation) {
      return;
    }
    const failed = queue[index];
    const label = failed.title.length > 0 ? failed.title : readingKindLabel(failed.kind);
    hilog.warn(LOG_DOMAIN, LOG_TAG, 'fetch failed %{public}s', key);
    showMessage(`「${label}」加载失败：${errorText(error, '网络错误')}`);
    // 给控件一段可读的说明，避免卡在加载中。
    failedText.set(key, `这条${readingKindLabel(failed.kind)}加载失败，跳过。`);
  }).finally((): void => {
    pending.delete(key);
  });
  pending.set(key, task);
  return task;
}

/** 后台依次预取其余条目，减少切换时的等待。 */
async function prefetchRest(owner: number): Promise<void> {
  for (let index = 1; index < queue.length; index++) {
    if (owner !== generation) {
      return;
    }
    const key = readingItemKey(queue[index]);
    if (!hasContent(key)) {
      await fetchContent(key);
    }
  }
}

function onStateChange(state: TextReader.ReadState): void {
  if (isActiveState(state.state) || state.state === ReadStateCode.COMPLETED) {
    startWatch.confirm(state.id);
  }
  currentKey = state.id;
  currentState = state.state;
  bump(READING_PLAYER_TICK_KEY);
}

function onStopped(): void {
  currentKey = '';
  currentState = ReadStateCode.WAITING;
  bump(READING_PLAYER_TICK_KEY);
}

/** 控件切到某条时回调：交付该条正文（未预取到则先拉取）。 */
function onSetArticle(id: string): void {
  const owner = generation;
  const deliver = (): void => {
    const index = indexOfKey(id);
    const body = bodyFor(id);
    hilog.info(LOG_DOMAIN, LOG_TAG, 'setArticle %{public}s index=%{public}d cached=%{public}s', id, index,
      body !== undefined ? 'yes' : 'no');
    if (owner !== generation || index < 0 || body === undefined) {
      return;
    }
    TextReader.setArticle(readInfoOf(queue[index], body));
  };
  if (hasContent(id)) {
    deliver();
    return;
  }
  void fetchContent(id).then(deliver);
}

function queueComplete(): boolean {
  return sourceLoader === undefined || sourceExhausted || queue.length >= readingPreferences.queueLimit;
}

async function unreadOnly(deps: ReadingRuntimeDependencies,
  items: Array<ReadingQueueItem>): Promise<Array<ReadingQueueItem>> {
  const answerKeys = items.filter((item: ReadingQueueItem): boolean => item.kind === ReadingContentKind.ANSWER)
    .map((item: ReadingQueueItem): string => readingItemKey(item));
  if (answerKeys.length === 0) {
    return items;
  }
  let opened = new Set<string>();
  try {
    opened = new Set<string>(await deps.openedContentStore.queryOpenedKeys(answerKeys));
  } catch (_error) {
    opened = new Set<string>();
  }
  return items.filter((item: ReadingQueueItem): boolean => !opened.has(readingItemKey(item)));
}

/**
 * 续载：让来源列表页再加载，把队尾之后的未读条目追加进队列，直到达到条数上限。
 * 来源连续两次没有增长且无可接续条目时视为到底。返回本次追加的条目。
 */
async function extendQueue(owner: number): Promise<Array<ReadingQueueItem>> {
  const deps = dependencies;
  const loader = sourceLoader;
  const appended: Array<ReadingQueueItem> = [];
  if (deps === undefined || loader === undefined) {
    return appended;
  }
  let lastSize = -1;
  for (let attempt = 0; attempt < MAX_EXTEND_ATTEMPTS && owner === generation && !queueComplete(); attempt++) {
    let items: Array<ReadingQueueItem> = [];
    try {
      items = await loader();
    } catch (_error) {
      break;
    }
    if (owner !== generation) {
      return [];
    }
    const candidates = await unreadOnly(deps, readingContinuation(queue, items));
    if (owner !== generation) {
      return [];
    }
    const added = candidates.slice(0, Math.max(0, readingPreferences.queueLimit - queue.length));
    added.forEach((item: ReadingQueueItem): void => {
      queue.push(item);
      appended.push(item);
    });
    if (added.length === 0 && items.length === lastSize) {
      sourceExhausted = true;
    }
    lastSize = items.length;
  }
  hilog.info(LOG_DOMAIN, LOG_TAG, 'extended +%{public}d total=%{public}d end=%{public}s', appended.length,
    queue.length, queueComplete() ? 'yes' : 'no');
  if (appended.length > 0) {
    bump(READING_PLAYER_TICK_KEY);
    void prefetchRest(owner);
  }
  return appended;
}

/** 同一时刻只跑一次续载；已在续载时等它结束（其追加结果由发起方交给控件）。 */
async function extendOnce(owner: number): Promise<Array<ReadingQueueItem>> {
  const running = extending;
  if (running !== undefined) {
    await running;
    return [];
  }
  const task = extendQueue(owner);
  extending = task;
  try {
    return await task;
  } finally {
    if (extending === task) {
      extending = undefined;
    }
  }
}

/**
 * 把队列中尚未交给控件的条目连同正文交付（只在回应 requestMore 时调用：主动 loadMore 时面板列表不刷新；
 * 续载条目不带正文时控件不会回调 setArticle 取正文，播放会卡住）。
 */
async function deliverPending(owner: number, isEnd: boolean): Promise<void> {
  const start = deliveredCount;
  const items = queue.slice(start);
  deliveredCount = start + items.length;
  bump(READING_PLAYER_TICK_KEY);
  for (const item of items) {
    const key = readingItemKey(item);
    if (!hasContent(key)) {
      await fetchContent(key);
    }
  }
  if (owner !== generation) {
    return;
  }
  const infos = items.map((item: ReadingQueueItem): TextReader.ReadInfo =>
    readInfoOf(item, bodyFor(readingItemKey(item))));
  hilog.info(LOG_DOMAIN, LOG_TAG, 'deliver +%{public}d end=%{public}s', infos.length, isEnd ? 'yes' : 'no');
  TextReader.loadMore(infos, isEnd);
}

/**
 * 开播后若队列不足上限且来源可续载，先在后台补齐：条目只进队列与预取，等控件读到队尾请求更多时交付；
 * 这样原队尾那条交付时就能读出接下一条的过渡语。
 */
async function extendInBackground(owner: number): Promise<void> {
  if (!queueComplete()) {
    await extendOnce(owner);
  }
}

/** 控件读到队尾请求更多：来源可续载时再加载一页，否则告知已到底（不回应则列表尾部显示“加载失败”）。 */
async function answerRequestMore(owner: number): Promise<void> {
  if (queue.length <= deliveredCount && !queueComplete()) {
    await extendOnce(owner);
    if (queue.length <= deliveredCount && !queueComplete()) {
      // 上一次调用可能只是等后台续载结束，再试一次。
      await extendOnce(owner);
    }
  }
  if (owner === generation) {
    const nothingNew = queue.length <= deliveredCount;
    await deliverPending(owner, queueComplete() || nothingNew);
  }
}

function onRequestMore(): void {
  void answerRequestMore(generation);
}

function onClickArticle(id: string): void {
  const index = indexOfKey(id);
  if (index < 0) {
    return;
  }
  openRequest = queue[index];
  TextReader.hidePanel();
  bump(READING_OPEN_REQUEST_TICK_KEY);
}

function registerListeners(): void {
  TextReader.on('stateChange', onStateChange);
  TextReader.on('stop', onStopped);
  TextReader.on('release', onStopped);
  TextReader.on('setArticle', onSetArticle);
  TextReader.on('requestMore', onRequestMore);
  TextReader.on('clickArticle', onClickArticle);
}

function unregisterListeners(): void {
  TextReader.off('stateChange');
  TextReader.off('stop');
  TextReader.off('release');
  TextReader.off('setArticle');
  TextReader.off('requestMore');
  TextReader.off('clickArticle');
}

function ensureInitialized(): Promise<void> {
  if (initialization !== undefined) {
    return initialization;
  }
  const context = getAbilityContext();
  if (context === undefined) {
    return Promise.reject(new Error('朗读服务尚未就绪，请稍后重试'));
  }
  const params: TextReader.ReaderParam = {
    isVoiceBrandVisible: false,
    businessBrandInfo: { panelName: READER_PANEL_NAME, notificationName: READER_PANEL_NAME },
    keepBackgroundRunning: true,
    online: 1,
    // 不用系统悬浮小窗（样式不可定制）：应用自绘主题色播放胶囊（ReadingPlayerCapsule），点按展开系统面板。
    isMinibarNeeded: false
  };
  const task = TextReader.init(context, params).then((): void => {
    registerListeners();
  });
  initialization = task;
  task.catch((): void => {
    initialization = undefined;
  });
  return task;
}

/** 组合根在会话仓库就绪后调用；重复调用以最新依赖为准。 */
export function configureReadingRuntime(deps: ReadingRuntimeDependencies): void {
  dependencies = deps;
}

function isActiveState(state: ReadStateCode): boolean {
  return state === ReadStateCode.PLAYING || state === ReadStateCode.PAUSED;
}

/** 是否正在朗读（含暂停）该内容。 */
export function isReadingItem(kind: ReadingContentKind, id: string): boolean {
  return isActiveState(currentState) && currentKey === `${kind}:${id}`;
}

export function hasReadingSession(): boolean {
  return isActiveState(currentState);
}

/** 播放胶囊展示信息（页面在 readingPlayerTick 变化时读取）。 */
export interface ReadingPlaybackInfo {
  active: boolean;
  playing: boolean;
  title: string;
  /** 如“3/20”；未知位置为空串。 */
  position: string;
  hasNext: boolean;
}

export function readingPlaybackInfo(): ReadingPlaybackInfo {
  const index = indexOfKey(currentKey);
  const item = index >= 0 ? queue[index] : undefined;
  return {
    active: isActiveState(currentState),
    playing: currentState === ReadStateCode.PLAYING,
    title: item !== undefined ? displayTitle(item) : '连续朗读',
    position: index >= 0 ? `${index + 1}/${queue.length}` : '',
    hasNext: index >= 0 && (index < queue.length - 1 || !queueComplete())
  };
}

export function toggleReadingPlayback(): void {
  if (currentState === ReadStateCode.PLAYING) {
    TextReader.pause();
  } else if (currentState === ReadStateCode.PAUSED) {
    TextReader.resume();
  }
}

export function playNextReading(): void {
  TextReader.playNext();
}

/** 展开系统朗读面板（列表、语速、音色、按句快进）。 */
export function showReadingPanel(): void {
  TextReader.showPanel();
}

/** 当前朗读条目与位置，供设置页展示；没有朗读时返回 undefined。 */
export function currentReadingPosition(): string | undefined {
  if (!isActiveState(currentState)) {
    return undefined;
  }
  const index = indexOfKey(currentKey);
  if (index < 0) {
    return '正在朗读';
  }
  const item = queue[index];
  const position = `第 ${index + 1}/${queue.length} 条`;
  return item.title.length > 0 ? `${position}：${item.title}` : position;
}

/** 取走控件列表中被点按标题的条目（AppShell 收到 readingOpenRequestTick 后调用）。 */
export function takeReadingOpenRequest(): ReadingQueueItem | undefined {
  const item = openRequest;
  openRequest = undefined;
  return item;
}

export function stopReading(): void {
  startWatch.cancel();
  generation++;
  if (initialization === undefined) {
    return;
  }
  void TextReader.stop().catch((): void => {});
  onStopped();
}

/** 账号切换、退出登录时立即停止，避免以新身份继续拉取旧队列的正文。 */
export function stopReadingForSessionChange(): void {
  readingQueueSources().clear();
  stopReading();
}

/** 应用销毁时释放控件。 */
export function shutdownReadingRuntime(): void {
  startWatch.cancel();
  generation++;
  if (initialization === undefined) {
    return;
  }
  initialization = undefined;
  unregisterListeners();
  void TextReader.release().catch((): void => {});
  currentKey = '';
  currentState = ReadStateCode.WAITING;
}

async function loadPreferences(deps: ReadingRuntimeDependencies): Promise<ReadingPreferences> {
  try {
    return await deps.preferencesStore.loadReadingPreferences();
  } catch (_error) {
    return defaultReadingPreferences();
  }
}

function answerItemsOf(page: QuestionAnswerFeedPage, questionId: string): Array<ReadingQueueItem> {
  const items: Array<ReadingQueueItem> = [];
  page.items.forEach((entry: ChannelContentItem): void => {
    const target = entry.feedItem.target;
    const item = readingQueueItem(target.kind, target.id, target.title, target.author?.name, questionId);
    if (item !== undefined && item.kind === ReadingContentKind.ANSWER) {
      items.push(item);
    }
  });
  return items;
}

/** 问题回答顺序（默认排序）：返回当前回答之后的回答；当前回答不在前几页时从头返回。 */
async function questionAnswersAfter(questionId: string, currentAnswerId: string,
  count: number): Promise<Array<ReadingQueueItem>> {
  const deps = dependencies;
  if (deps === undefined) {
    return [];
  }
  const repository = deps.questionAnswerFeedFactory();
  const loaded: Array<ReadingQueueItem> = [];
  let cursor: string | undefined = undefined;
  // 多取一些，跳过已读后仍能填满队列。
  const wanted = Math.max(1, count) * 2;
  for (let page = 0; page < QUESTION_ORDER_MAX_PAGES; page++) {
    const result: QuestionAnswerFeedPage =
      await repository.loadPage(questionId, QuestionAnswerSortOrder.DEFAULT, cursor, page === 0);
    answerItemsOf(result, questionId).forEach((item: ReadingQueueItem): void => {
      loaded.push(item);
    });
    const index = loaded.findIndex((item: ReadingQueueItem): boolean => item.id === currentAnswerId);
    if (index >= 0 && loaded.length - index - 1 >= wanted) {
      break;
    }
    if (result.cursor.isEnd || result.cursor.next === undefined) {
      break;
    }
    cursor = result.cursor.next;
  }
  const currentIndex = loaded.findIndex((item: ReadingQueueItem): boolean => item.id === currentAnswerId);
  return currentIndex >= 0 ? loaded.slice(currentIndex + 1) : loaded;
}

export interface ReadingStartOptions {
  /** 只读这一条（不续读来源列表或问题回答）。 */
  singleOnly?: boolean;
  /** 连续阅读页指定本页回答流，不复用同一回答上次从其他列表打开的记录。 */
  source?: ReadingQueueSourceMatch;
}

/**
 * 从某条内容开始连续朗读：按来源列表续读，只有无来源的回答按问题顺序续读。
 * 返回失败原因，成功开始时返回空串。
 */
export async function startReadingFrom(current: ReadingQueueItem, options?: ReadingStartOptions): Promise<string> {
  if (!HarmonyOSCapabilities.supportsTextReader()) {
    return '当前设备不支持系统朗读，无法开始播放';
  }
  const deps = dependencies;
  if (deps === undefined) {
    return '朗读服务尚未就绪，请稍后重试';
  }
  startWatch.cancel();
  generation++;
  const owner = generation;
  try {
    const preferences = await loadPreferences(deps);
    const single = options?.singleOnly === true;
    const source = single ? undefined : (options?.source ?? readingQueueSources().sourceFor(current));
    const built = await buildReadingQueue({
      current: current,
      sourceId: source?.sourceId ?? '',
      sourceItems: source?.items ?? [],
      limit: single ? 1 : preferences.queueLimit,
      questionAnswers: single ? undefined : questionAnswersAfter,
      openedKeys: (keys: Array<string>): Promise<Array<string>> => deps.openedContentStore.queryOpenedKeys(keys)
    });
    if (owner !== generation) {
      return '';
    }
    await ensureInitialized();
    if (owner !== generation) {
      return '';
    }
    const first = await resolveContent(deps, built[0] ?? current, preferences);
    if (owner !== generation) {
      return '';
    }
    queue = built.length > 0 ? built : [current];
    readingPreferences = preferences;
    sourceLoader = single ? undefined : source?.loader;
    sourceExhausted = false;
    extending = undefined;
    resolvedContent.clear();
    failedText.clear();
    pending.clear();
    storeResolved(0, first);
    const firstBody = bodyFor(readingItemKey(queue[0]));
    deliveredCount = queue.length;
    const infos = queue.map((item: ReadingQueueItem, index: number): TextReader.ReadInfo =>
      readInfoOf(item, index === 0 ? firstBody : undefined));
    const firstKey = readingItemKey(queue[0]);
    startWatch.begin(firstKey, (): void => {
      if (owner === generation) {
        stopReading();
        showMessage('系统朗读未响应，请检查设备的语音服务后重试');
      }
    });
    await TextReader.start(infos, firstKey);
    if (owner !== generation) {
      return '';
    }
    // 关闭系统小窗后 start 会直接拉起全屏面板；收起它，留在当前页，由播放胶囊按需展开。
    TextReader.hidePanel();
    void prefetchRest(owner);
    void extendInBackground(owner);
    return '';
  } catch (error) {
    if (owner !== generation) {
      return '';
    }
    startWatch.cancel();
    return `开始朗读失败：${errorText(error as Object, '未知错误')}`;
  }
}
