import { feedItemIdentity, FeedItem, FeedPage, FeedRepository, HttpFailure, HttpFailureKind } from 'data';
import { hilog } from '@kit.PerformanceAnalysisKit';

export enum HomeFeedPhase {
  IDLE = 'idle',
  INITIAL_LOADING = 'initial_loading',
  READY = 'ready',
  EMPTY = 'empty',
  ERROR = 'error'
}

export interface HomeFeedViewState {
  readonly phase: HomeFeedPhase;
  readonly items: Array<FeedItem>;
  readonly refreshing: boolean;
  readonly loadingMore: boolean;
  readonly canLoadMore: boolean;
  readonly errorMessage?: string;
  readonly requiresLogin: boolean;
}

export type HomeFeedStateObserver = (state: HomeFeedViewState) => void;

function homeFeedErrorMessage(error: Error): string {
  if (!(error instanceof HttpFailure)) {
    return '首页加载失败，请检查网络后重试';
  }
  if (error.kind === HttpFailureKind.AUTHENTICATION) {
    return error.status === 403
      ? '首页请求被知乎拒绝，可能需要完成风控验证'
      : '登录状态不可用，请重新登录后刷新';
  }
  if (error.kind === HttpFailureKind.RATE_LIMITED) {
    return '首页请求过于频繁，请稍后重试';
  }
  if (error.kind === HttpFailureKind.SERVER) {
    return '知乎首页暂时不可用，请稍后重试';
  }
  if (error.kind === HttpFailureKind.TIMEOUT) {
    return '首页请求超时，请稍后重试';
  }
  return '首页加载失败，请检查网络后重试';
}

function homeFeedRequiresLogin(error: Error): boolean {
  return error instanceof HttpFailure && error.kind === HttpFailureKind.AUTHENTICATION && error.status !== 403;
}

// 只记录错误类别与异常名，不输出 URL、Cookie 或响应内容（对齐 ZhihuHttpClient 的隐私口径）。
export function describeFeedError(error: Error): string {
  if (error instanceof HttpFailure) {
    return `HttpFailure(kind=${error.kind}, status=${error.status ?? '-'})`;
  }
  return `${error.name}: ${error.message}`;
}

export class HomeFeedController {
  private readonly repository: FeedRepository;
  private readonly observer: HomeFeedStateObserver;
  private active: boolean = false;
  private generation: number = 0;
  private phase: HomeFeedPhase = HomeFeedPhase.IDLE;
  private items: Array<FeedItem> = [];
  private refreshing: boolean = false;
  private loadingMore: boolean = false;
  private nextCursor: string | undefined = undefined;
  private reachedEnd: boolean = false;
  private errorMessage: string | undefined = undefined;
  private requiresLogin: boolean = false;
  private retryLoadMore: boolean = false;
  private paginationRetryRequired: boolean = false;
  private refreshPending: boolean = false;
  private unsubscribeRemoteReads?: () => void;
  private readonly browsed: Set<string> = new Set<string>();
  private visibleRangeKnown: boolean = false;
  private remoteFilterPending: boolean = false;
  private remoteFilterRunning: boolean = false;
  private initialItemTarget: number = 1;
  /** 冷启动预热快照已预填首屏：loadInitial() 仍需消费启动状态并决定是否静默刷新。 */
  private startupSeeded: boolean = false;

  /** 首次加载和刷新在发布 READY 前补足首屏，窗口测量可在首个请求期间更新目标。 */
  setInitialItemTarget(count: number): void {
    this.initialItemTarget = Math.min(60, Math.max(1, Math.ceil(count)));
  }

  constructor(repository: FeedRepository, observer: HomeFeedStateObserver = (_state: HomeFeedViewState): void => {
  }) {
    this.repository = repository;
    this.observer = observer;
  }

  activate(): void {
    if (this.active) {
      return;
    }
    this.active = true;
    this.unsubscribeRemoteReads = this.repository.subscribeRemoteReads?.((): void => {
      this.remoteFilterPending = true;
      void this.filterUnbrowsedTail();
    });
    this.repository.startRemoteReadSync?.();
    this.remoteFilterPending = true;
    void this.filterUnbrowsedTail();
    this.refreshing = false;
    this.loadingMore = false;
    this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.IDLE;
    this.emit();
  }

  deactivate(): void {
    if (!this.active) {
      return;
    }
    this.active = false;
    this.unsubscribeRemoteReads?.();
    this.unsubscribeRemoteReads = undefined;
    this.generation += 1;
    this.refreshing = false;
    this.loadingMore = false;
    this.refreshPending = false;
    this.repository.cancel();
  }

  snapshot(): HomeFeedViewState {
    return {
      phase: this.phase,
      items: this.items.slice(),
      refreshing: this.refreshing,
      loadingMore: this.loadingMore,
      canLoadMore: this.canLoadMore(),
      errorMessage: this.errorMessage,
      requiresLogin: this.requiresLogin
    };
  }

  /** 记录曾经到达过的最远可见位置，异步同步结果不能移除用户已浏览的前缀。 */
  markVisibleThrough(index: number): void {
    if (!this.active || index < 0) return;
    this.visibleRangeKnown = true;
    for (let current = 0; current <= index && current < this.items.length; current += 1) {
      this.browsed.add(feedItemIdentity(this.items[current]));
    }
    void this.filterUnbrowsedTail();
  }

  private async filterUnbrowsedTail(): Promise<void> {
    if (!this.active || !this.visibleRangeKnown || !this.remoteFilterPending || this.remoteFilterRunning ||
      this.refreshing || this.loadingMore || this.phase === HomeFeedPhase.INITIAL_LOADING ||
      this.repository.filterRemoteReads === undefined) return;
    const generation = this.generation;
    this.remoteFilterPending = false;
    this.remoteFilterRunning = true;
    const candidates = this.items.filter((item: FeedItem): boolean => !this.browsed.has(feedItemIdentity(item)));
    try {
      const kept = await this.repository.filterRemoteReads(candidates);
      if (!this.isCurrent(generation)) return;
      const removed = new Set<string>(candidates.map((item: FeedItem): string => feedItemIdentity(item)));
      kept.forEach((item: FeedItem): void => { removed.delete(feedItemIdentity(item)); });
      // await 期间仍可滚动，按最新的已浏览前缀再检查一次。
      this.items = this.items.filter((item: FeedItem): boolean =>
        this.browsed.has(feedItemIdentity(item)) || !removed.has(feedItemIdentity(item)));
      if (removed.size > 0) {
        this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.EMPTY;
        this.emit();
      }
    } catch (_error) {
      // 同步或本地查询失败不影响已展示推荐。
    } finally {
      this.remoteFilterRunning = false;
      if (this.remoteFilterPending) void this.filterUnbrowsedTail();
    }
  }

  loadInitial(): Promise<void> {
    if (!this.active) {
      return Promise.resolve();
    }
    if (this.startupSeeded) {
      this.startupSeeded = false;
      return this.refreshSeededStartup();
    }
    if (this.phase !== HomeFeedPhase.IDLE) {
      return Promise.resolve();
    }
    return this.loadFirstPage(false);
  }

  /** 预热快照已直出首屏：消费启动快照状态，按「启动时自动刷新首页」静默补一次网络刷新。 */
  private async refreshSeededStartup(): Promise<void> {
    const generation = this.generation;
    let refreshAllowed = false;
    try {
      refreshAllowed = await this.repository.consumeStartupSeed?.() ?? false;
    } catch (_error) {
      refreshAllowed = false;
    }
    if (!refreshAllowed || !this.active || generation !== this.generation) {
      return;
    }
    // 后台刷新：保留当前快照条目直至网络页返回，不显示下拉指示器。
    await this.loadFirstPage(true, true);
  }

  /** background=true：启动快照渲染后的静默刷新，不显示下拉指示器。 */
  refresh(background: boolean = false): Promise<void> {
    if (!this.active || this.refreshing || this.loadingMore || this.phase === HomeFeedPhase.INITIAL_LOADING) {
      if (this.active && (this.refreshing || this.loadingMore)) {
        this.refreshPending = true;
      }
      return Promise.resolve();
    }
    return this.loadFirstPage(this.items.length > 0, background);
  }

  /** 填充启动快照条目（首帧直出），不发请求，也不触碰分页游标。 */
  restoreItems(items: Array<FeedItem>): void {
    if (!this.active) {
      return;
    }
    this.items = items.slice();
    this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.EMPTY;
    this.startupSeeded = this.items.length > 0;
    this.refreshing = false;
    this.emit();
  }

  /**
   * 双缓冲提交：把预取页合并进当前列表并立即发布 READY（新页在前、原有条目去重后留底），
   * 不发起请求，也不重置分页游标（保留 nextCursor，后续 loadMore 沿用旧游标继续）。
   */
  applyPreparedPage(page: FeedPage): void {
    if (!this.active) {
      return;
    }
    this.items = mergeUniqueFeedItems(page.items, this.items);
    this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.EMPTY;
    this.refreshing = false;
    this.errorMessage = undefined;
    this.requiresLogin = false;
    this.emit();
    void this.filterUnbrowsedTail();
  }

  retry(): Promise<void> {
    if (this.retryLoadMore) {
      this.paginationRetryRequired = false;
      return this.loadMore();
    }
    return this.refresh();
  }

  removeItem(identity: string): void {
    if (!this.active) {
      return;
    }
    this.items = this.items.filter((item: FeedItem): boolean => feedItemIdentity(item) !== identity);
    this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.EMPTY;
    this.emit();
  }

  async loadMore(): Promise<void> {
    if (!this.active || this.refreshing || this.loadingMore || !this.canLoadMore()) {
      return;
    }
    const generation = this.generation;
    const cursor = this.nextCursor;
    if (cursor === undefined) {
      return;
    }
    this.loadingMore = true;
    this.errorMessage = undefined;
    this.requiresLogin = false;
    this.retryLoadMore = false;
    this.paginationRetryRequired = false;
    this.emit();
    try {
      const page = await this.repository.loadHomePage(cursor);
      if (!this.isCurrent(generation)) {
        return;
      }
      this.items = mergeUniqueFeedItems(this.items, page.items);
      this.applyCursor(page);
      this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.EMPTY;
      this.retryLoadMore = this.items.length === 0 && this.hasNextPage();
      this.paginationRetryRequired = false;
    } catch (error) {
      if (!this.isCurrent(generation)) {
        return;
      }
      this.errorMessage = homeFeedErrorMessage(error);
      this.requiresLogin = homeFeedRequiresLogin(error);
      this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.ERROR;
      this.retryLoadMore = true;
      this.paginationRetryRequired = true;
    } finally {
      if (this.isCurrent(generation)) {
        this.loadingMore = false;
        this.emit();
        void this.filterUnbrowsedTail();
        if (this.refreshPending) {
          this.refreshPending = false;
          void this.refresh();
        }
      }
    }
  }

  private async loadFirstPage(keepVisibleItems: boolean, background: boolean = false): Promise<void> {
    const generation = ++this.generation;
    this.refreshing = keepVisibleItems && !background;
    this.loadingMore = false;
    this.errorMessage = undefined;
    this.requiresLogin = false;
    this.retryLoadMore = false;
    this.paginationRetryRequired = false;
    if (!keepVisibleItems) {
      this.phase = HomeFeedPhase.INITIAL_LOADING;
    }
    this.emit();
    try {
      let page = await this.repository.loadHomePage();
      if (!this.isCurrent(generation)) {
        return;
      }
      let initialItems: Array<FeedItem> = mergeUniqueFeedItems([], page.items);
      const requestedCursors: Set<string> = new Set<string>();
      // 过滤后每页可能只剩少量内容；限制额外请求数，并防止重复游标造成循环。
      for (let extraPage: number = 0;
        extraPage < 3 && this.initialItemTarget > 1 && initialItems.length < this.initialItemTarget;
        extraPage += 1) {
        const cursor: string | undefined = page.cursor.next;
        if (page.cursor.isEnd || cursor === undefined || cursor.length === 0 || requestedCursors.has(cursor)) {
          break;
        }
        requestedCursors.add(cursor);
        try {
          const nextPage = await this.repository.loadHomePage(cursor);
          if (!this.isCurrent(generation)) {
            return;
          }
          initialItems = mergeUniqueFeedItems(initialItems, nextPage.items);
          page = nextPage;
        } catch (error) {
          if (!this.isCurrent(generation)) {
            return;
          }
          // 补页失败不丢弃成功的首批；保留该游标供错误横幅手动重试。
          this.errorMessage = homeFeedErrorMessage(error);
          this.requiresLogin = homeFeedRequiresLogin(error);
          this.retryLoadMore = true;
          this.paginationRetryRequired = true;
          break;
        }
      }
      // 空结果保护：本轮没拿到条目（过滤全清、瞬时空页、预取页异常）时保留已显示内容，
      // 不要退化成“没有可显示的内容”把用户已经看到的首页清空。
      const hadItems = this.items.length > 0;
      if (initialItems.length > 0 || !hadItems) {
        this.items = initialItems;
        this.browsed.clear();
        this.visibleRangeKnown = false;
      }
      this.remoteFilterPending = true;
      this.applyCursor(page);
      this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.EMPTY;
      this.retryLoadMore = this.retryLoadMore || (this.items.length === 0 && this.hasNextPage());
    } catch (error) {
      if (!this.isCurrent(generation)) {
        return;
      }
      hilog.warn(0xD001, 'HomeFeed', 'loadFirstPage failed: %{public}s',
        error instanceof Error ? describeFeedError(error) : 'unknown');
      this.errorMessage = homeFeedErrorMessage(error);
      this.requiresLogin = homeFeedRequiresLogin(error);
      this.phase = this.items.length > 0 ? HomeFeedPhase.READY : HomeFeedPhase.ERROR;
      this.retryLoadMore = false;
    } finally {
      if (this.isCurrent(generation)) {
        this.refreshing = false;
        this.emit();
        void this.filterUnbrowsedTail();
        if (this.refreshPending) {
          this.refreshPending = false;
          void this.refresh();
        }
      }
    }
  }

  private applyCursor(page: FeedPage): void {
    this.nextCursor = page.cursor.next;
    this.reachedEnd = page.cursor.isEnd;
  }

  private canLoadMore(): boolean {
    return !this.paginationRetryRequired && this.hasNextPage();
  }

  private hasNextPage(): boolean {
    return !this.reachedEnd && this.nextCursor !== undefined && this.nextCursor.length > 0;
  }

  private isCurrent(generation: number): boolean {
    return this.active && generation === this.generation;
  }

  private emit(): void {
    if (this.active) {
      this.observer(this.snapshot());
    }
  }
}

export function mergeUniqueFeedItems(current: Array<FeedItem>, incoming: Array<FeedItem>): Array<FeedItem> {
  const merged: Array<FeedItem> = [];
  const identities: Set<string> = new Set();
  current.concat(incoming).forEach((item: FeedItem): void => {
    const identity = feedItemIdentity(item);
    if (!identities.has(identity)) {
      identities.add(identity);
      merged.push(item);
    }
  });
  return merged;
}
