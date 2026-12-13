import { common } from '@kit.AbilityKit';
import {
  ArticleExportComment,
  ArticleExportImageWidth,
  ArticleExportSource,
  buildArticleExportCommentsHtml,
  buildArticleExportFileName,
  buildArticleExportHtml,
  buildArticleExportMarkdown,
  CommentItem,
  CommentRepository,
  CommentSortOrder,
  formatArticleExportDate,
  inlineArticleExportImagesInHtml,
  injectArticleExportWebViewCsp,
  prepareArticleExportComment
} from 'data';
import {
  copyTextToPasteboard,
  ExportDeliveryOutcome,
  saveDocumentBytesWithPicker,
  saveImageBufferToGallery,
  shareMarkdownContent,
  stringToUtf8ArrayBuffer,
  uint8ArrayToArrayBuffer
} from './ExportFileDelivery';
import { createArticleExportImageDataUrlResolver } from './ExportImageDownloader';

export enum ArticleWebRenderMode {
  PDF = 'pdf',
  IMAGE = 'image'
}

export interface ArticleWebRenderJob {
  readonly id: number;
  readonly mode: ArticleWebRenderMode;
  readonly html: string;
  readonly width: ArticleExportImageWidth;
  readonly timeoutMs: number;
}

export class ArticleExportService {
  /** 复制完整 Markdown（标题 + 作者 + 简介 + 分隔线 + 正文 + 脚注）到系统剪贴板。 */
  async copyMarkdown(source: ArticleExportSource): Promise<void> {
    const markdown = buildArticleExportMarkdown(source);
    await copyTextToPasteboard(markdown);
  }

  /** 调用系统分享面板分享 Markdown 正文。 */
  async shareMarkdown(
    context: common.UIAbilityContext,
    source: ArticleExportSource
  ): Promise<ExportDeliveryOutcome> {
    const markdown = buildArticleExportMarkdown(source);
    const fileName = buildArticleExportFileName(source, 'md');
    return await shareMarkdownContent(context, source.title, fileName, markdown);
  }

  /** 导出离线 HTML（图片以 base64 data URI 内联，单张下载失败保留原链接）。 */
  async exportOfflineHtml(
    context: common.Context,
    source: ArticleExportSource,
    includeAppAttribution: boolean
  ): Promise<ExportDeliveryOutcome> {
    const baseHtml = buildArticleExportHtml(source, includeAppAttribution);
    const offlineHtml = await inlineArticleExportImagesInHtml(
      baseHtml,
      createArticleExportImageDataUrlResolver(),
      {
        includeImages: true,
        useOriginalOnImageFetchFailure: true
      }
    );
    const fileName = buildArticleExportFileName(source, 'html');
    const buffer = stringToUtf8ArrayBuffer(offlineHtml);
    return await saveDocumentBytesWithPicker(context, fileName, ['HTML 文档|.html'], buffer);
  }

  /** 拉取前 N 条热门评论，构造导出用评论 HTML 片段。 */
  async buildTopCommentsSectionHtml(
    source: ArticleExportSource,
    requestedCount: number,
    commentRepository?: CommentRepository
  ): Promise<string> {
    const safeCount = Math.max(0, Math.min(10, Math.round(requestedCount)));
    if (safeCount === 0 || commentRepository === undefined) {
      return '';
    }
    try {
      const page = await commentRepository.getRootCommentsPage(
        source.kind,
        source.id,
        CommentSortOrder.SCORE
      );
      const selected: Array<CommentItem> = page.items.slice(0, safeCount);
      if (selected.length === 0) {
        return '';
      }
      const prepared: Array<ArticleExportComment> = selected.map((item: CommentItem): ArticleExportComment =>
        prepareArticleExportComment(
          item.author.name,
          item.contentHtml,
          item.createdAt > 0 ? formatArticleExportDate(item.createdAt * 1000) : ''
        )
      );
      return buildArticleExportCommentsHtml(prepared, safeCount);
    } catch (_error) {
      // 热门评论拉取失败不阻塞正文导出（与上游 fetchJson 返回 null 时行为一致）
      return '';
    }
  }

  /** 为隐藏 ArkWeb 渲染准备完全自包含、带严格 CSP 的离线 HTML。 */
  async prepareOfflineHtmlForWebRender(
    source: ArticleExportSource,
    includeAppAttribution: boolean,
    width: ArticleExportImageWidth,
    extraSectionsHtml: string = ''
  ): Promise<string> {
    const baseHtml = buildArticleExportHtml(
      source,
      includeAppAttribution,
      extraSectionsHtml,
      width
    );
    const inlinedHtml = await inlineArticleExportImagesInHtml(
      baseHtml,
      createArticleExportImageDataUrlResolver(),
      {
        includeImages: true,
        replaceFailedImagesWithPlaceholder: true
      }
    );
    return injectArticleExportWebViewCsp(inlinedHtml);
  }

  async saveRenderedPdf(
    context: common.Context,
    source: ArticleExportSource,
    pdfBytes: Uint8Array
  ): Promise<ExportDeliveryOutcome> {
    const fileName = buildArticleExportFileName(source, 'pdf');
    return await saveDocumentBytesWithPicker(
      context,
      fileName,
      ['PDF 文档|.pdf'],
      uint8ArrayToArrayBuffer(pdfBytes)
    );
  }

  async saveRenderedImage(
    context: common.Context,
    source: ArticleExportSource,
    jpegBuffer: ArrayBuffer
  ): Promise<ExportDeliveryOutcome> {
    const fullName = buildArticleExportFileName(source, 'jpg');
    const titleBase = fullName.replace(/\.jpg$/i, '');
    return await saveImageBufferToGallery(context, titleBase, jpegBuffer);
  }
}
