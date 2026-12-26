import { ReaderBlock, ReaderBlockKind, ReaderInlineKind, ReaderInlineRun } from 'reader';

export const READER_CACHED_ROWS = 6;
// 约三屏短段落，仍由列表按窗口回收，不在打开长文时挂载全文。
const FORMULA_CACHED_ROWS = 18;

/** 在视口附近有公式时，让 ArkUI 在空闲帧提前挂载公式组件，复用其下载、解码与释放流程。 */
export function readerCachedRows(enabled: boolean, first: number, last: number, count: number,
  blockAt: (index: number) => ReaderBlock | undefined): number {
  if (!enabled) { return READER_CACHED_ROWS; }
  const end = Math.min(count - 1, last + FORMULA_CACHED_ROWS);
  for (let index = Math.max(0, first); index <= end; index++) {
    const block = blockAt(index);
    if (block !== undefined && (block.kind === ReaderBlockKind.FORMULA ||
      block.inlineRuns.some((run: ReaderInlineRun): boolean => run.kind === ReaderInlineKind.FORMULA))) {
      return FORMULA_CACHED_ROWS;
    }
  }
  return READER_CACHED_ROWS;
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
