import { ArticleExportKind, ArticleExportSource } from './ArticleExportModels';

const MAX_EXPORT_TITLE_PART_LENGTH: number = 60;
const MAX_EXPORT_AUTHOR_PART_LENGTH: number = 24;

function padNumber(value: number, width: number): string {
  const raw = `${Math.floor(Math.max(0, value))}`;
  if (raw.length >= width) {
    return raw;
  }
  return `${'0'.repeat(width - raw.length)}${raw}`;
}

export function formatArticleExportDate(epochMillis: number): string {
  const date = new Date(epochMillis);
  return `${padNumber(date.getFullYear(), 4)}-${padNumber(date.getMonth() + 1, 2)}-${padNumber(date.getDate(), 2)} ` +
    `${padNumber(date.getHours(), 2)}:${padNumber(date.getMinutes(), 2)}`;
}

export function formatArticleExportFileTimestamp(timestampMillis: number = Date.now()): string {
  const date = new Date(timestampMillis);
  return `${padNumber(date.getFullYear(), 4)}${padNumber(date.getMonth() + 1, 2)}${padNumber(date.getDate(), 2)}_` +
    `${padNumber(date.getHours(), 2)}${padNumber(date.getMinutes(), 2)}${padNumber(date.getSeconds(), 2)}`;
}

export function sanitizeArticleExportFileNamePart(text: string): string {
  return text
    .trim()
    .replace(/\s+/g, '_')
    .replace(/[\\/:*?"<>|]/g, '_')
    .replace(/_+/g, '_')
    .replace(/^_+|_+$/g, '');
}

function clampFileNamePart(part: string, maxLength: number): string {
  if (part.length <= maxLength) {
    return part;
  }
  let end = maxLength;
  const code = part.charCodeAt(end - 1);
  if (code >= 0xd800 && code <= 0xdbff && end > 1) {
    end -= 1;
  }
  return part.slice(0, end).replace(/_+$/g, '');
}

export function buildArticleExportFileName(
  source: ArticleExportSource,
  extension: string,
  timestampMillis: number = Date.now()
): string {
  const timestamp = formatArticleExportFileTimestamp(timestampMillis);
  const typeLabel = source.kind === ArticleExportKind.ANSWER ? '回答' : '文章';
  const typeKey = source.kind === ArticleExportKind.ANSWER ? 'answer' : 'article';
  const sanitizedTitle = clampFileNamePart(sanitizeArticleExportFileNamePart(source.title), MAX_EXPORT_TITLE_PART_LENGTH);
  const safeTitle = sanitizedTitle.length > 0 ? sanitizedTitle : '无标题';
  const sanitizedAuthor = clampFileNamePart(
    sanitizeArticleExportFileNamePart(source.authorName),
    MAX_EXPORT_AUTHOR_PART_LENGTH
  );
  const safeAuthorName = sanitizedAuthor.length > 0 ? sanitizedAuthor : '匿名作者';
  const normalizedExtension = extension.replace(/^\.+/, '');
  const authorAndType = `${safeAuthorName}的${typeLabel}`;
  return `zhihu++_${safeTitle}_${authorAndType}_${typeKey}_${source.id}_${timestamp}.${normalizedExtension}`;
}

export function buildCollectionExportZipFileName(
  collectionTitle: string,
  timestampMillis: number = Date.now()
): string {
  const sanitizedTitle = clampFileNamePart(
    sanitizeArticleExportFileNamePart(collectionTitle),
    MAX_EXPORT_TITLE_PART_LENGTH
  );
  const safeTitle = sanitizedTitle.length > 0 ? sanitizedTitle : '收藏夹';
  return `zhihu++_${safeTitle}_${formatArticleExportFileTimestamp(timestampMillis)}.zip`;
}
