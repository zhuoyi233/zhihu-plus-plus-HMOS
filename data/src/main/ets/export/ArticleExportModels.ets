import { Answer, Article } from '../domain/DomainModels';

export const ARTICLE_EXPORT_GITHUB_URL: string = 'https://github.com/zhuoyi233/zhihu-plus-plus-HMOS';
export const ARTICLE_EXPORT_IMAGE_WIDTH_KEY: string = 'articleExportImageWidth';
export const ARTICLE_EXPORT_BODY_HORIZONTAL_PADDING_CSS: number = 16;

export enum ArticleExportKind {
  ANSWER = 'answer',
  ARTICLE = 'article'
}

/** 导出图片的版心宽度，决定每行容纳的字数；存储值与上游 ArticleExportImageWidth.name 对齐。 */
export enum ArticleExportImageWidth {
  NARROW = 'Narrow',
  STANDARD = 'Standard',
  WIDE = 'Wide'
}

export function allArticleExportImageWidths(): Array<ArticleExportImageWidth> {
  return [
    ArticleExportImageWidth.NARROW,
    ArticleExportImageWidth.STANDARD,
    ArticleExportImageWidth.WIDE
  ];
}

export function articleExportImageWidthFromSetting(
  value: string | undefined | null
): ArticleExportImageWidth {
  if (value === ArticleExportImageWidth.NARROW) {
    return ArticleExportImageWidth.NARROW;
  }
  if (value === ArticleExportImageWidth.WIDE) {
    return ArticleExportImageWidth.WIDE;
  }
  return ArticleExportImageWidth.STANDARD;
}

export function articleExportImageWidthCss(width: ArticleExportImageWidth): number {
  if (width === ArticleExportImageWidth.NARROW) {
    return 480;
  }
  if (width === ArticleExportImageWidth.WIDE) {
    return 960;
  }
  return 720;
}

/** 渲染视口宽度，与模板 body 内边距合起来正好放下版心。 */
export function articleExportViewportWidthCss(width: ArticleExportImageWidth): number {
  return articleExportImageWidthCss(width) + 2 * ARTICLE_EXPORT_BODY_HORIZONTAL_PADDING_CSS;
}

export function articleExportImageWidthLabel(width: ArticleExportImageWidth): string {
  if (width === ArticleExportImageWidth.NARROW) {
    return '窄';
  }
  if (width === ArticleExportImageWidth.WIDE) {
    return '宽';
  }
  return '标准';
}

export interface ArticleExportSource {
  readonly kind: ArticleExportKind;
  readonly id: string;
  readonly title: string;
  readonly authorName: string;
  readonly authorBio: string;
  readonly authorAvatarSrc: string;
  readonly voteUpCount: number;
  readonly commentCount: number;
  readonly contentHtml: string;
  readonly createdAt: number;
  readonly updatedAt: number;
}

export function exportSourceFromAnswer(answer: Answer, fallbackTitle: string = ''): ArticleExportSource {
  const questionTitle = (answer.questionTitle ?? '').trim();
  const title = questionTitle.length > 0 ? questionTitle : fallbackTitle.trim();
  return {
    kind: ArticleExportKind.ANSWER,
    id: answer.id,
    title: title.length > 0 ? title : '无标题',
    authorName: answer.author?.name ?? '',
    authorBio: answer.author?.headline ?? '',
    authorAvatarSrc: answer.author?.avatarUrl ?? '',
    voteUpCount: answer.voteupCount,
    commentCount: answer.commentCount,
    contentHtml: answer.contentHtml,
    createdAt: answer.createdAt,
    updatedAt: answer.updatedAt
  };
}

export function exportSourceFromArticle(article: Article): ArticleExportSource {
  const title = article.title.trim();
  return {
    kind: ArticleExportKind.ARTICLE,
    id: article.id,
    title: title.length > 0 ? title : '无标题',
    authorName: article.author?.name ?? '',
    authorBio: article.author?.headline ?? '',
    authorAvatarSrc: article.author?.avatarUrl ?? '',
    voteUpCount: article.voteupCount,
    commentCount: article.commentCount,
    contentHtml: article.contentHtml,
    createdAt: article.createdAt,
    updatedAt: article.updatedAt
  };
}

export interface ArticleExportFooterData {
  readonly exportEpochMillis: number;
  readonly createdEpochSeconds: number;
  readonly updatedEpochSeconds: number;
  readonly includeAppAttribution: boolean;
  readonly githubUrl: string;
}

export interface ArticleExportData {
  readonly title: string;
  readonly authorName: string;
  readonly authorBio: string;
  readonly authorAvatarSrc: string;
  readonly voteUpCount: number;
  readonly commentCount: number;
  readonly content: string;
  readonly footerData: ArticleExportFooterData;
}

export interface ArticleExportComment {
  readonly authorName: string;
  readonly contentHtml: string;
  readonly createdTimeText: string;
  readonly imageSrc: string;
}

export enum CollectionExportPhase {
  LOADING = 'loading',
  EXPORTING = 'exporting',
  EMPTY = 'empty',
  COMPLETE = 'complete',
  FAILED = 'failed'
}

export interface CollectionExportProgress {
  readonly totalCount: number;
  readonly processedCount: number;
  readonly successCount: number;
  readonly skippedCount: number;
  readonly failedCount: number;
  readonly currentTitle: string;
}

export interface CollectionExportHtmlEntry {
  readonly fileName: string;
  readonly htmlContent: string;
  readonly title: string;
}

export interface CollectionExportBatchResult {
  readonly totalCount: number;
  readonly successCount: number;
  readonly skippedCount: number;
  readonly failedCount: number;
  readonly entries: Array<CollectionExportHtmlEntry>;
}
