import { common } from '@kit.AbilityKit';
import {
  buildCollectionExportZipFileName,
  CollectionExportCancelledError,
  CollectionExportHtmlEntry,
  CollectionExportProgress,
  CollectionRepository,
  ContentRepository,
  exportCollectionHtmlEntries,
  loadAllCollectionItemsForExport
} from 'data';
import {
  compressFilesToZip,
  ensureDirectory,
  ExportDeliveryOutcome,
  removeDirectoryBestEffort,
  removeFileBestEffort,
  saveDocumentWithPicker,
  writeHtmlToSandboxFile
} from './ExportFileDelivery';
import { createArticleExportImageDataUrlResolver } from './ExportImageDownloader';

export interface CollectionExportDeliveryResult {
  readonly isEmpty: boolean;
  readonly totalCount: number;
  readonly successCount: number;
  readonly skippedCount: number;
  readonly failedCount: number;
  readonly deliveryOutcome?: ExportDeliveryOutcome;
  readonly zipFileName?: string;
}

export interface CollectionExportRequest {
  readonly context: common.Context;
  readonly collectionId: string;
  readonly initialCollectionTitle: string;
  readonly includeImages: boolean;
  readonly collectionRepository: CollectionRepository;
  readonly contentRepository: ContentRepository;
  readonly onProgress: (progress: CollectionExportProgress) => void;
  readonly isCancelled: () => boolean;
}

export async function runCollectionHtmlZipExport(
  request: CollectionExportRequest
): Promise<CollectionExportDeliveryResult> {
  let collectionTitle = request.initialCollectionTitle.trim();
  if (collectionTitle.length === 0) {
    try {
      const summary = await request.collectionRepository.getCollection(request.collectionId);
      collectionTitle = summary.title.trim();
    } catch (_error) {
      collectionTitle = '收藏夹';
    }
  }
  if (request.isCancelled()) {
    throw new CollectionExportCancelledError();
  }

  const items = await loadAllCollectionItemsForExport(
    request.collectionRepository,
    request.collectionId,
    request.isCancelled
  );
  if (items.length === 0) {
    return {
      isEmpty: true,
      totalCount: 0,
      successCount: 0,
      skippedCount: 0,
      failedCount: 0
    };
  }

  const timestamp = Date.now();
  const exportRoot = `${request.context.cacheDir}/export`;
  const stagingDir = `${exportRoot}/collection_${timestamp}`;
  const zipFileName = buildCollectionExportZipFileName(collectionTitle, timestamp);
  const zipPath = `${stagingDir}/${zipFileName}`;
  const writtenFiles: Array<string> = [];

  try {
    ensureDirectory(exportRoot);
    ensureDirectory(stagingDir);
    const batch = await exportCollectionHtmlEntries(items, {
      contentRepository: request.contentRepository,
      resolveImageDataUrl: request.includeImages ? createArticleExportImageDataUrlResolver() : undefined,
      writeEntry: async (entry: CollectionExportHtmlEntry): Promise<void> => {
        const path = `${stagingDir}/${entry.fileName}`;
        await writeHtmlToSandboxFile(path, entry.htmlContent);
        writtenFiles.push(path);
      }
    }, {
      includeImages: request.includeImages,
      isCancelled: request.isCancelled,
      onProgress: request.onProgress
    });
    if (request.isCancelled()) {
      throw new CollectionExportCancelledError();
    }
    if (writtenFiles.length === 0) {
      return {
        isEmpty: false,
        totalCount: batch.totalCount,
        successCount: batch.successCount,
        skippedCount: batch.skippedCount,
        failedCount: batch.failedCount
      };
    }
    await compressFilesToZip(writtenFiles, zipPath);

    if (request.isCancelled()) {
      throw new CollectionExportCancelledError();
    }
    const outcome = await saveDocumentWithPicker(
      request.context,
      zipFileName,
      ['ZIP 压缩包|.zip'],
      { path: zipPath }
    );
    return {
      isEmpty: false,
      totalCount: batch.totalCount,
      successCount: batch.successCount,
      skippedCount: batch.skippedCount,
      failedCount: batch.failedCount,
      deliveryOutcome: outcome,
      zipFileName: zipFileName
    };
  } finally {
    for (let index = 0; index < writtenFiles.length; index += 1) {
      removeFileBestEffort(writtenFiles[index]);
    }
    removeFileBestEffort(zipPath);
    removeDirectoryBestEffort(stagingDir);
  }
}
