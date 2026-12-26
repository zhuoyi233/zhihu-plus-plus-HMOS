import { boxedFormulaText, ReaderBlock, ReaderBlockKind, ReaderInlineKind, ReaderInlineRun } from 'reader';

export const READER_CACHED_ROWS = 6;
const FORMULA_CACHED_ROWS = 32;
const FORMULA_PREFETCH_ROWS = 96;
const FORMULA_PREFETCH_LIMIT = 144;
const FORMULA_PREFETCH_CONCURRENCY = 4;
type BlockLookup = (index: number) => ReaderBlock | undefined;

/** 在视口附近有公式时，让 ArkUI 在空闲帧提前挂载公式组件，复用其下载、解码与释放流程。 */
export function readerCachedRows(enabled: boolean, first: number, last: number, count: number,
  blockAt: BlockLookup): number {
  if (!enabled || first >= count) { return READER_CACHED_ROWS; }
  const start = Math.max(0, first - FORMULA_CACHED_ROWS);
  const end = Math.min(count - 1, last + FORMULA_CACHED_ROWS);
  for (let index = start; index <= end; index++) {
    const block = blockAt(index);
    if (block !== undefined && (block.kind === ReaderBlockKind.FORMULA ||
      block.inlineRuns.some((run: ReaderInlineRun): boolean => run.kind === ReaderInlineKind.FORMULA))) {
      return FORMULA_CACHED_ROWS;
    }
  }
  return READER_CACHED_ROWS;
}

/** 由近到远交替取下方和上方的公式，不为远处段落挂载整行组件。 */
export function readerFormulaUrls(first: number, last: number, count: number, blockAt: BlockLookup): string[] {
  const urls = new Set<string>();
  const add = (url: string, text: string): void => {
    if (url.length > 0 && boxedFormulaText(text) === undefined) { urls.add(url); }
  };
  const visit = (index: number): void => {
    if (index < 0 || index >= count || urls.size >= FORMULA_PREFETCH_LIMIT) { return; }
    const block = blockAt(index);
    if (block === undefined) { return; }
    if (block.kind === ReaderBlockKind.FORMULA) { add(block.sourceUrl, block.text); }
    for (const run of block.inlineRuns) {
      if (urls.size >= FORMULA_PREFETCH_LIMIT) { break; }
      if (run.kind === ReaderInlineKind.FORMULA) { add(run.sourceUrl, run.text); }
    }
  };
  // 可见行由组件直接请求，走同一份在途请求和字节缓存。
  for (let offset = 1; offset <= FORMULA_PREFETCH_ROWS && urls.size < FORMULA_PREFETCH_LIMIT; offset++) {
    visit(last + offset);
    visit(first - offset);
  }
  return Array.from(urls);
}

/** 连续甩动时丢弃旧窗口的排队任务，已发出的请求仍可被可见公式复用。 */
export class ReaderFormulaWindow {
  private timer: number = -1;
  private latest?: () => string[];
  private queue: string[] = [];
  private attempted: Set<string> = new Set();
  private running: number = 0;
  private readonly preload: (url: string) => Promise<void>;

  constructor(preload: (url: string) => Promise<void>) {
    this.preload = preload;
  }

  update(enabled: boolean, first: number, last: number, count: number, blockAt: BlockLookup): number {
    const rows = readerCachedRows(enabled, first, last, count, blockAt);
    if (rows !== FORMULA_CACHED_ROWS) {
      this.reset();
      return rows;
    }
    // 持续滑动也每 100ms 取一次最新范围，不等停下才开始预取。
    this.latest = (): string[] => readerFormulaUrls(first, last, count, blockAt);
    if (this.timer < 0) {
      this.timer = setTimeout((): void => {
        this.timer = -1;
        const urls = this.latest?.() ?? [];
        this.latest = undefined;
        this.queue = urls.filter((url: string): boolean => !this.attempted.has(url));
        // 记住当前范围已尝试过的地址，失败时避免每次滚动都重新请求。
        this.attempted = new Set(urls.filter((url: string): boolean => this.attempted.has(url)));
        this.pump();
      }, 100);
    }
    return rows;
  }

  reset(): void {
    if (this.timer >= 0) { clearTimeout(this.timer); }
    this.timer = -1;
    this.latest = undefined;
    this.queue = [];
    this.attempted.clear();
  }

  private pump(): void {
    while (this.running < FORMULA_PREFETCH_CONCURRENCY && this.queue.length > 0) {
      const url = this.queue.shift();
      if (url === undefined) { return; }
      this.attempted.add(url);
      this.running++;
      this.preload(url).catch((): void => {
        // 预取失败不写失败状态，实际进入视口时仍可重试。
      }).finally((): void => {
        this.running--;
        this.pump();
      });
    }
  }
}

/** 仅补足统一块间距之外的段前留白；不重复叠加 List.space，0% 段间距仍为零。 */
export function readerBlockLeadingSpace(item: ReaderBlock, previous: ReaderBlock | undefined,
  blockSpacing: number): number {
  if (previous === undefined) {
    return 0;
  }
  let multiplier = 1;
  if (item.kind === ReaderBlockKind.HEADING && previous.kind !== ReaderBlockKind.HEADING) {
    multiplier = item.text.trim() === '推荐阅读' ? 3.5 : 2;
  } else if (previous.kind === ReaderBlockKind.IMAGE ||
    ((item.quoteDepth ?? 0) > 0 && (previous.quoteDepth ?? 0) === 0)) {
    multiplier = 1.5;
  }
  return Math.max(0, blockSpacing) * (multiplier - 1);
}
