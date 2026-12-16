import { ChannelFeedItem, ChannelFeedItemKind, FeedItem } from 'data';

/**
 * 连续朗读队列：条目模型、列表来源注册表与队列构建（对齐上游 ReadingQueue.kt、ArticleReadingQueue.kt）。
 * 只保存元数据（类型、id、标题、作者、问题 id），不保存正文；纯逻辑，可在单测中直接驱动。
 */

export enum ReadingContentKind {
  ANSWER = 'answer',
  ARTICLE = 'article',
  QUESTION = 'question',
  PIN = 'pin'
}

export interface ReadingQueueItem {
  kind: ReadingContentKind;
  id: string;
  title: string;
  author: string;
  /** 回答所属问题；非回答或未知时为空串。 */
  questionId: string;
}

/** 来源注册上限：超出按最早注册淘汰（对齐上游 MAX_REGISTERED_READING_SOURCES）。 */
export const MAX_READING_QUEUE_SOURCES: number = 32;
/** 每个来源保留的候选上限，也是队列长度上限。 */
export const MAX_READING_QUEUE_CANDIDATES: number = 100;
const MAX_OPENED_LINKS: number = 512;

export function readingItemKey(item: ReadingQueueItem): string {
  return `${item.kind}:${item.id}`;
}

export function readingKindLabel(kind: ReadingContentKind): string {
  switch (kind) {
    case ReadingContentKind.ANSWER:
      return '回答';
    case ReadingContentKind.ARTICLE:
      return '文章';
    case ReadingContentKind.QUESTION:
      return '问题';
    case ReadingContentKind.PIN:
      return '想法';
    default:
      return '内容';
  }
}

/** 列表条目类型字符串（'answer' / 'article' / 'question' / 'pin'）转朗读类型；视频等不支持的类型返回 undefined。 */
export function readingKindFromString(value: string): ReadingContentKind | undefined {
  switch (value) {
    case 'answer':
      return ReadingContentKind.ANSWER;
    case 'article':
      return ReadingContentKind.ARTICLE;
    case 'question':
      return ReadingContentKind.QUESTION;
    case 'pin':
      return ReadingContentKind.PIN;
    default:
      return undefined;
  }
}

/** 由列表条目字段构造队列条目；类型不支持或 id 为空时返回 undefined。 */
export function readingQueueItem(kind: string, id: string, title: string, author?: string,
  questionId?: string): ReadingQueueItem | undefined {
  const readingKind = readingKindFromString(kind);
  const normalizedId = id.trim();
  if (readingKind === undefined || normalizedId.length === 0) {
    return undefined;
  }
  return {
    kind: readingKind,
    id: normalizedId,
    title: stripReadingMarkup(title),
    author: (author ?? '').trim(),
    questionId: readingKind === ReadingContentKind.ANSWER ? (questionId ?? '').trim() : ''
  };
}

/** 信息流条目转队列条目（视频等不可朗读类型返回 undefined）。 */
export function feedReadingItem(item: FeedItem, questionIdFallback?: string): ReadingQueueItem | undefined {
  const target = item.target;
  return readingQueueItem(target.kind, target.id, target.title, target.author?.name,
    target.questionId ?? questionIdFallback);
}

/** 频道（关注、热榜等）条目转队列条目；日报条目不参与朗读。 */
export function channelReadingItem(item: ChannelFeedItem, questionIdFallback?: string): ReadingQueueItem | undefined {
  return item.kind === ChannelFeedItemKind.CONTENT ? feedReadingItem(item.feedItem, questionIdFallback) : undefined;
}

/** 去掉搜索高亮等内联标签与多余空白，避免朗读出 <em> 之类的标记。 */
export function stripReadingMarkup(value: string): string {
  return value.replace(/<[^>]*>/g, '').replace(/\s+/g, ' ').trim();
}

export function copyReadingQueueItem(item: ReadingQueueItem): ReadingQueueItem {
  return {
    kind: item.kind,
    id: item.id,
    title: item.title,
    author: item.author,
    questionId: item.questionId
  };
}

export function distinctReadingItems(items: Array<ReadingQueueItem>): Array<ReadingQueueItem> {
  const seen = new Set<string>();
  const result: Array<ReadingQueueItem> = [];
  items.forEach((item: ReadingQueueItem): void => {
    const key = readingItemKey(item);
    if (!seen.has(key)) {
      seen.add(key);
      result.push(item);
    }
  });
  return result;
}

/** 某来源快照及当前条目在其中的位置。 */
/**
 * 来源续载：让列表页再加载一页（与页面上看到的是同一份列表），返回该来源当前的完整条目。
 * 没有更多时返回的列表不再增长。
 */
export type ReadingSourceLoader = () => Promise<Array<ReadingQueueItem>>;

export interface ReadingQueueSourceMatch {
  sourceId: string;
  items: Array<ReadingQueueItem>;
  /** 来源可继续加载时提供（如推荐页读到底时加载下一页）。 */
  loader?: ReadingSourceLoader;
}

/**
 * 列表来源注册表：列表页在用户点开某条内容时，记录“当时可见的列表快照”和“这条内容来自哪个列表”。
 * 详情页开始朗读时按自身内容键查回来源，队列从该条向后续读。
 * 与上游按 SideEffect 持续注册不同，这里只在点击时快照，播放期间队列不随列表刷新变化。
 */
export class ReadingQueueSourceRegistry {
  private readonly sources: Map<string, Array<ReadingQueueItem>> = new Map<string, Array<ReadingQueueItem>>();
  private readonly openedFrom: Map<string, string> = new Map<string, string>();
  private readonly loaders: Map<string, ReadingSourceLoader> = new Map<string, ReadingSourceLoader>();

  recordOpen(sourceId: string, items: Array<ReadingQueueItem>, opened: ReadingQueueItem,
    loader?: ReadingSourceLoader): void {
    const normalizedSourceId = sourceId.trim();
    if (normalizedSourceId.length === 0) {
      return;
    }
    const openedKey = readingItemKey(opened);
    const snapshot = distinctReadingItems(items.map((item: ReadingQueueItem): ReadingQueueItem =>
      copyReadingQueueItem(item)));
    const openedIndex = snapshot.findIndex((item: ReadingQueueItem): boolean => readingItemKey(item) === openedKey);
    if (openedIndex < 0) {
      return;
    }
    // 只保留从被点开条目往后的一段候选，长列表也不会无限占用内存。
    const kept = snapshot.slice(openedIndex, openedIndex + MAX_READING_QUEUE_CANDIDATES);
    this.sources.delete(normalizedSourceId);
    this.sources.set(normalizedSourceId, kept);
    if (loader !== undefined) {
      this.loaders.set(normalizedSourceId, loader);
    } else {
      this.loaders.delete(normalizedSourceId);
    }
    while (this.sources.size > MAX_READING_QUEUE_SOURCES) {
      const oldest = this.sources.keys().next();
      if (oldest.done) {
        break;
      }
      this.sources.delete(oldest.value);
      this.loaders.delete(oldest.value);
    }
    this.openedFrom.delete(openedKey);
    this.openedFrom.set(openedKey, normalizedSourceId);
    while (this.openedFrom.size > MAX_OPENED_LINKS) {
      const oldest = this.openedFrom.keys().next();
      if (oldest.done) {
        break;
      }
      this.openedFrom.delete(oldest.value);
    }
  }

  /** 查找内容最近一次被点开时所在的来源；来源已被淘汰或不再包含该内容时返回 undefined。 */
  sourceFor(item: ReadingQueueItem): ReadingQueueSourceMatch | undefined {
    const key = readingItemKey(item);
    const sourceId = this.openedFrom.get(key);
    if (sourceId === undefined) {
      return undefined;
    }
    const items = this.sources.get(sourceId);
    if (items === undefined ||
      !items.some((candidate: ReadingQueueItem): boolean => readingItemKey(candidate) === key)) {
      return undefined;
    }
    return { sourceId: sourceId, items: items.map((candidate: ReadingQueueItem): ReadingQueueItem =>
      copyReadingQueueItem(candidate)), loader: this.loaders.get(sourceId) };
  }

  clear(): void {
    this.sources.clear();
    this.openedFrom.clear();
    this.loaders.clear();
  }
}

let sharedRegistry: ReadingQueueSourceRegistry | undefined = undefined;

export function readingQueueSources(): ReadingQueueSourceRegistry {
  if (sharedRegistry === undefined) {
    sharedRegistry = new ReadingQueueSourceRegistry();
  }
  return sharedRegistry;
}

/** 列表页点开内容时调用：记录来源快照（非可朗读类型的条目会被跳过）。 */
export function recordReadingSourceOpen(sourceId: string, items: Array<ReadingQueueItem | undefined>,
  opened: ReadingQueueItem | undefined, loader?: ReadingSourceLoader): void {
  if (opened === undefined) {
    return;
  }
  const valid: Array<ReadingQueueItem> = [];
  items.forEach((item: ReadingQueueItem | undefined): void => {
    if (item !== undefined) {
      valid.push(item);
    }
  });
  readingQueueSources().recordOpen(sourceId, valid, opened, loader);
}

/** 等待列表进行中加载结束的轮询间隔与上限（ms）。 */
const READING_LOAD_POLL_MS: number = 200;
const READING_LOAD_WAIT_MS: number = 10000;

/**
 * 列表页实现续载函数的公共步骤：等列表正在进行的加载结束（避免被“正在加载”直接跳过而误判到底），
 * 再让它加载下一页。之后由调用方返回该列表当前的全部可朗读条目。
 */
export async function loadNextPageForReading(isLoading: () => boolean, loadMore: () => Promise<void>): Promise<void> {
  let waited = 0;
  while (isLoading() && waited < READING_LOAD_WAIT_MS) {
    await new Promise<void>((resolve: () => void): void => {
      setTimeout(resolve, READING_LOAD_POLL_MS);
    });
    waited += READING_LOAD_POLL_MS;
  }
  await loadMore();
}

/**
 * 队列续载候选：来源列表中排在队尾条目之后、尚未入队的条目（保持来源顺序）。
 * 队尾条目已不在来源中（列表被刷新替换）时无从接续，返回空数组。
 */
export function readingContinuation(queue: Array<ReadingQueueItem>,
  sourceItems: Array<ReadingQueueItem>): Array<ReadingQueueItem> {
  const last = queue[queue.length - 1];
  if (last === undefined) {
    return [];
  }
  const lastKey = readingItemKey(last);
  const index = sourceItems.findIndex((item: ReadingQueueItem): boolean => readingItemKey(item) === lastKey);
  if (index < 0) {
    return [];
  }
  const queued = new Set<string>(queue.map((item: ReadingQueueItem): string => readingItemKey(item)));
  return distinctReadingItems(sourceItems.slice(index + 1)
    .filter((item: ReadingQueueItem): boolean => !queued.has(readingItemKey(item)))
    .map((item: ReadingQueueItem): ReadingQueueItem => copyReadingQueueItem(item)));
}

/** 按问题顺序补量：返回当前回答之后的回答（可多于 count，调用方再过滤已读与截断）。 */
export type ReadingQuestionAnswersProvider =
  (questionId: string, currentAnswerId: string, count: number) => Promise<Array<ReadingQueueItem>>;
/** 已读查询：返回 keys 中已打开过的内容键。 */
export type ReadingOpenedKeysProvider = (keys: Array<string>) => Promise<Array<string>>;

export interface ReadingQueueBuildInput {
  current: ReadingQueueItem;
  /** 来源 id；没有来源时为空串。 */
  sourceId: string;
  /** 来源快照（应包含 current）；没有来源时为空数组。 */
  sourceItems: Array<ReadingQueueItem>;
  limit: number;
  questionAnswers?: ReadingQuestionAnswersProvider;
  openedKeys?: ReadingOpenedKeysProvider;
}

function keysOf(items: Array<ReadingQueueItem>): Array<string> {
  return items.map((item: ReadingQueueItem): string => readingItemKey(item));
}

function sameKeys(left: Array<string>, right: Array<string>): boolean {
  if (left.length !== right.length) {
    return false;
  }
  for (let index = 0; index < left.length; index++) {
    if (left[index] !== right[index]) {
      return false;
    }
  }
  return true;
}

/**
 * 构建朗读队列（对齐上游 queueStartingAt + articleReadingQueue）：
 * - 来源队列：从当前条起截取来源快照；当前条不在来源中时只有当前条。
 * - 按开始朗读的页面续读（上游 #550）：推荐页接着读推荐列表，问题页接着读问题下的回答，其他列表同理；
 *   来源不足 limit 时用当前回答所属问题的回答补量；没有来源（如链接直达）时直接按问题回答续读。
 * - 跳过已读回答（当前条永不跳过；文章、想法、问题不跳过）。
 * - 来源后续条目与问题补量前缀不一致时不拼接，避免两种顺序交错。
 */
export async function buildReadingQueue(input: ReadingQueueBuildInput): Promise<Array<ReadingQueueItem>> {
  const limit = Math.min(MAX_READING_QUEUE_CANDIDATES, Math.max(1, Math.round(input.limit)));
  const current = input.current;
  const currentKey = readingItemKey(current);
  const sourceIndex = input.sourceItems.findIndex((item: ReadingQueueItem): boolean => readingItemKey(item) === currentKey);
  const sourceQueue: Array<ReadingQueueItem> = sourceIndex < 0 ? [current] :
    distinctReadingItems(input.sourceItems.slice(sourceIndex, sourceIndex + MAX_READING_QUEUE_CANDIDATES)
      .map((item: ReadingQueueItem): ReadingQueueItem =>
        readingItemKey(item) === currentKey ? current : copyReadingQueueItem(item)));

  let fallback: Array<ReadingQueueItem> = [];
  if (current.kind === ReadingContentKind.ANSWER && current.questionId.length > 0 && limit > 1 &&
    input.questionAnswers !== undefined && sourceQueue.length < limit) {
    try {
      fallback = (await input.questionAnswers(current.questionId, current.id, limit - 1))
        .filter((item: ReadingQueueItem): boolean => readingItemKey(item) !== currentKey);
    } catch (_error) {
      fallback = [];
    }
  }

  const candidateAnswerKeys = new Set<string>();
  sourceQueue.slice(1).concat(fallback).forEach((item: ReadingQueueItem): void => {
    if (item.kind === ReadingContentKind.ANSWER) {
      candidateAnswerKeys.add(readingItemKey(item));
    }
  });
  let opened = new Set<string>();
  if (candidateAnswerKeys.size > 0 && input.openedKeys !== undefined) {
    try {
      opened = new Set<string>(await input.openedKeys(Array.from(candidateAnswerKeys)));
    } catch (_error) {
      opened = new Set<string>();
    }
  }
  const unread = (item: ReadingQueueItem): boolean => readingItemKey(item) === currentKey ||
    item.kind !== ReadingContentKind.ANSWER || !opened.has(readingItemKey(item));

  const filteredSource = sourceQueue.filter(unread);
  if (fallback.length === 0) {
    return filteredSource.slice(0, limit);
  }
  const filteredFallback = distinctReadingItems(fallback).filter(unread);
  if (sourceIndex < 0) {
    return distinctReadingItems(filteredSource.concat(filteredFallback)).slice(0, limit);
  }
  const continuation = keysOf(filteredSource.slice(1));
  if (continuation.length > 0 && !sameKeys(keysOf(filteredFallback.slice(0, continuation.length)), continuation)) {
    return filteredSource.slice(0, limit);
  }
  return distinctReadingItems(filteredSource.concat(filteredFallback)).slice(0, limit);
}
