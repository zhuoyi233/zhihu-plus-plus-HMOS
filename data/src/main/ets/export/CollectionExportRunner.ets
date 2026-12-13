import {
  CollectionContentItem,
  CollectionContentKind,
  CollectionContentPage
} from '../domain/CollectionModels';
import { CollectionRepository } from '../repository/CollectionRepository';
import { ContentRepository } from '../repository/ContentRepository';
import {
  ArticleExportImageWidth,
  ArticleExportSource,
  CollectionExportBatchResult,
  CollectionExportHtmlEntry,
  CollectionExportProgress,
  exportSourceFromAnswer,
  exportSourceFromArticle
} from './ArticleExportModels';
import { buildArticleExportFileName } from './ArticleExportFileNames';
import {
  ArticleExportImageDataUrlResolver,
  inlineArticleExportImagesInHtml
} from './ArticleExportImages';
import { buildArticleExportHtml } from './ArticleExportTemplate';

export class CollectionExportCancelledError extends Error {
  constructor() {
    super('收藏夹导出已取消');
    this.name = 'CollectionExportCancelledError';
  }
}

export interface CollectionExportRunnerDependencies {
  readonly collectionRepository: CollectionRepository;
  readonly contentRepository: ContentRepository;
  readonly resolveImageDataUrl?: ArticleExportImageDataUrlResolver;
}

export interface CollectionExportRunOptions {
  readonly collectionId: string;
  readonly includeImages: boolean;
  readonly includeAppAttribution?: boolean;
  readonly isCancelled?: () => boolean;
  readonly onProgress?: (progress: CollectionExportProgress) => void;
  readonly nowMillis?: () => number;
}

const MAX_COLLECTION_EXPORT_PAGES: number = 500;

function checkNotCancelled(isCancelled?: () => boolean): void {
  if (isCancelled !== undefined && isCancelled()) {
    throw new CollectionExportCancelledError();
  }
}

/** 独立分页拉取整个收藏夹全部条目，避免与页面可见分页串台；分页遇到循环或异常时立即终止。 */
export async function loadAllCollectionItemsForExport(
  collectionRepository: CollectionRepository,
  collectionId: string,
  isCancelled?: () => boolean
): Promise<Array<CollectionContentItem>> {
  const allItems: Array<CollectionContentItem> = [];
  const visitedCursors: Set<string> = new Set<string>();
  let cursor: string | undefined = undefined;

  for (let pageIndex = 0; pageIndex < MAX_COLLECTION_EXPORT_PAGES; pageIndex += 1) {
    checkNotCancelled(isCancelled);
    const page: CollectionContentPage = await collectionRepository.getCollectionItemsPage(collectionId, cursor);
    checkNotCancelled(isCancelled);

    for (let index = 0; index < page.items.length; index += 1) {
      allItems.push(page.items[index]);
    }

    const rawNext: string = page.cursor.next ?? '';
    const nextCursor: string = rawNext.trim();
    if (page.cursor.isEnd || nextCursor.length === 0) {
      break;
    }
    if (visitedCursors.has(nextCursor)) {
      break;
    }
    visitedCursors.add(nextCursor);
    cursor = nextCursor;
  }

  return allItems;
}

async function resolveCollectionItemSource(
  contentRepository: ContentRepository,
  item: CollectionContentItem
): Promise<ArticleExportSource | undefined> {
  if (item.kind === CollectionContentKind.ANSWER) {
    const answer = await contentRepository.getAnswer(item.id);
    return exportSourceFromAnswer(answer, item.title);
  }
  if (item.kind === CollectionContentKind.ARTICLE) {
    const article = await contentRepository.getArticle(item.id);
    return exportSourceFromArticle(article);
  }
  // 问题、想法等非回答/文章类型与上游一致，计入跳过。
  return undefined;
}

/**
 * 批量将收藏夹条目渲染为 HTML 条目数组（供平台侧写入缓存并打包 ZIP）。
 * 单条失败隔离为 failedCount，不中断其余条目；若用户取消则立刻抛出 CollectionExportCancelledError。
 */
export async function exportCollectionHtmlEntries(
  items: Array<CollectionContentItem>,
  dependencies: CollectionExportRunnerDependencies,
  options: CollectionExportRunOptions
): Promise<CollectionExportBatchResult> {
  const includeAppAttribution = options.includeAppAttribution !== false;
  const nowMillis = options.nowMillis ?? ((): number => Date.now());
  const entries: Array<CollectionExportHtmlEntry> = [];
  const totalCount = items.length;
  let processedCount = 0;
  let successCount = 0;
  let skippedCount = 0;
  let failedCount = 0;
  let currentTitle = '';

  const emitProgress = (): void => {
    if (options.onProgress !== undefined) {
      options.onProgress({
        totalCount: totalCount,
        processedCount: processedCount,
        successCount: successCount,
        skippedCount: skippedCount,
        failedCount: failedCount,
        currentTitle: currentTitle
      });
    }
  };

  emitProgress();

  for (let index = 0; index < items.length; index += 1) {
    checkNotCancelled(options.isCancelled);
    const item = items[index];
    currentTitle = item.title.trim().length > 0 ? item.title.trim() : `${item.kind}:${item.id}`;
    emitProgress();
    try {
      const source = await resolveCollectionItemSource(dependencies.contentRepository, item);
      checkNotCancelled(options.isCancelled);
      if (source === undefined) {
        skippedCount += 1;
      } else {
        const timestamp = nowMillis();
        let html = buildArticleExportHtml(
          source,
          includeAppAttribution,
          '',
          ArticleExportImageWidth.STANDARD,
          timestamp
        );
        if (options.includeImages && dependencies.resolveImageDataUrl !== undefined) {
          html = await inlineArticleExportImagesInHtml(
            html,
            dependencies.resolveImageDataUrl,
            {
              includeImages: true,
              useOriginalOnImageFetchFailure: true
            }
          );
        }
        checkNotCancelled(options.isCancelled);
        const baseName = buildArticleExportFileName(source, 'html', timestamp);
        entries.push({
          fileName: `${index + 1}_${baseName}`,
          htmlContent: html,
          title: source.title
        });
        successCount += 1;
      }
    } catch (error) {
      if (error instanceof CollectionExportCancelledError) {
        throw error;
      }
      failedCount += 1;
    } finally {
      processedCount += 1;
      emitProgress();
    }
  }

  return {
    totalCount: totalCount,
    successCount: successCount,
    skippedCount: skippedCount,
    failedCount: failedCount,
    entries: entries
  };
}
