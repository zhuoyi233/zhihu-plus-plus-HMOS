import {
  HtmlElement,
  HtmlTextNode,
  parseHtmlDocument,
  serializeHtmlDocument
} from './ArticleExportHtmlTree';
import {
  extractExportImageUrl,
  safeArticleExportUrl
} from './ArticleExportSanitizer';

export const ARTICLE_EXPORT_IMAGE_FETCH_CONCURRENCY: number = 6;
export const ARTICLE_EXPORT_IMAGE_MAX_BYTES: number = 32 * 1024 * 1024;
export const ARTICLE_EXPORT_IMAGE_TIMEOUT_MS: number = 15000;
export const ARTICLE_EXPORT_IMAGE_MAX_REDIRECTS: number = 5;

const ALLOWED_IMAGE_MIME_TYPES: Set<string> = new Set<string>([
  'image/jpeg',
  'image/png',
  'image/gif',
  'image/webp',
  'image/bmp',
  'image/svg+xml',
  'image/avif',
  'image/heic',
  'image/heif'
]);

/** 留少量重叠吸收缩放取整误差，末屏停在实际可滚动的底部。 */
export function articleExportCaptureOffsets(height: number, viewport: number): Array<number> {
  const last = Math.max(0, height - viewport);
  const step = Math.max(1, viewport - 4);
  const offsets: Array<number> = [0];
  for (let top = step; top < last; top += step) {
    offsets.push(top);
  }
  if (last > 0) {
    offsets.push(last);
  }
  return offsets;
}

/** 只保留稀疏的像素样本，用于判断滚动后是否仍截到了上一帧。 */
export function sampleArticleExportFrame(pixels: ArrayBuffer): Uint32Array {
  const colors = new Uint32Array(pixels);
  // 使用奇数步长，避免连续采到相同的列（例如行首白边）。
  const stride = 263;
  const sample = new Uint32Array(Math.ceil(colors.length / stride));
  for (let i = 0; i < sample.length; i += 1) {
    sample[i] = colors[i * stride];
  }
  return sample;
}

/** HTML 内联与平台渲染共同遵守的失败契约：预算不足必须中止，不可降级为坏图占位。 */
export class ArticleExportBudgetExceededError extends Error {
  constructor() {
    super('内容超出导出大小限制，未截断或保存不完整内容');
    this.name = 'ArticleExportBudgetExceededError';
  }
}

export function isSupportedArticleExportImageMimeType(mimeType: string): boolean {
  return ALLOWED_IMAGE_MIME_TYPES.has(mimeType.toLowerCase());
}

function guessArticleExportImageMimeTypeFromName(imageUrl: string): string | undefined {
  let clean = imageUrl;
  const queryIdx = clean.indexOf('?');
  if (queryIdx >= 0) {
    clean = clean.slice(0, queryIdx);
  }
  const hashIdx = clean.indexOf('#');
  if (hashIdx >= 0) {
    clean = clean.slice(0, hashIdx);
  }
  const dotIdx = clean.lastIndexOf('.');
  if (dotIdx < 0 || dotIdx === clean.length - 1) {
    return undefined;
  }
  const ext = clean.slice(dotIdx + 1).toLowerCase();
  if (ext === 'jpg' || ext === 'jpeg') {
    return 'image/jpeg';
  }
  if (ext === 'png') {
    return 'image/png';
  }
  if (ext === 'gif') {
    return 'image/gif';
  }
  if (ext === 'webp') {
    return 'image/webp';
  }
  if (ext === 'bmp') {
    return 'image/bmp';
  }
  if (ext === 'svg' || ext === 'svgz') {
    return 'image/svg+xml';
  }
  if (ext === 'avif') {
    return 'image/avif';
  }
  if (ext === 'heic') {
    return 'image/heic';
  }
  if (ext === 'heif') {
    return 'image/heif';
  }
  return undefined;
}

function matchesPrefixBytes(bytes: Uint8Array, prefix: Array<number>): boolean {
  if (bytes.length < prefix.length) {
    return false;
  }
  for (let index = 0; index < prefix.length; index += 1) {
    if (bytes[index] !== prefix[index]) {
      return false;
    }
  }
  return true;
}

function guessArticleExportImageMimeTypeFromBytes(bytes: Uint8Array): string | undefined {
  if (matchesPrefixBytes(bytes, [0xff, 0xd8, 0xff])) {
    return 'image/jpeg';
  }
  if (matchesPrefixBytes(bytes, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return 'image/png';
  }
  if (matchesPrefixBytes(bytes, [0x47, 0x49, 0x46, 0x38])) {
    return 'image/gif';
  }
  if (matchesPrefixBytes(bytes, [0x42, 0x4d])) {
    return 'image/bmp';
  }
  if (bytes.length >= 12 &&
    matchesPrefixBytes(bytes, [0x52, 0x49, 0x46, 0x46]) &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
    return 'image/webp';
  }
  return undefined;
}

export function resolveArticleExportImageMimeType(
  contentTypeHeader: string | undefined,
  imageUrl: string,
  imageBytes: Uint8Array
): string {
  if (contentTypeHeader !== undefined) {
    const semiIdx = contentTypeHeader.indexOf(';');
    const primary = (semiIdx >= 0 ? contentTypeHeader.slice(0, semiIdx) : contentTypeHeader)
      .trim()
      .toLowerCase();
    if (primary.startsWith('image/')) {
      return primary;
    }
  }
  const fromName = guessArticleExportImageMimeTypeFromName(imageUrl);
  if (fromName !== undefined) {
    return fromName;
  }
  const fromBytes = guessArticleExportImageMimeTypeFromBytes(imageBytes);
  if (fromBytes !== undefined) {
    return fromBytes;
  }
  return 'image/jpeg';
}

export interface InlineArticleExportImagesOptions {
  readonly isCancelled?: () => boolean;
  readonly includeImages?: boolean;
  readonly useOriginalOnImageFetchFailure?: boolean;
  readonly replaceFailedImagesWithPlaceholder?: boolean;
  readonly concurrency?: number;
}

export type ArticleExportImageDataUrlResolver = (imageUrl: string) => Promise<string>;

export async function inlineArticleExportImagesInHtml(
  html: string,
  resolveDataUrl: ArticleExportImageDataUrlResolver,
  options: InlineArticleExportImagesOptions = {}
): Promise<string> {
  const includeImages = options.includeImages !== false;
  if (!includeImages) {
    return html;
  }
  const useOriginalOnFailure = options.useOriginalOnImageFetchFailure === true;
  const replaceFailedWithPlaceholder = options.replaceFailedImagesWithPlaceholder === true;
  const maxConcurrency = Math.max(1, options.concurrency ?? ARTICLE_EXPORT_IMAGE_FETCH_CONCURRENCY);

  const doc = parseHtmlDocument(html);
  const imageElements = doc.root.selectByTag('img');
  const imagesByUrl: Map<string, Array<HtmlElement>> = new Map<string, Array<HtmlElement>>();
  const uniqueUrls: Array<string> = [];

  for (let index = 0; index < imageElements.length; index += 1) {
    const img = imageElements[index];
    const source = extractExportImageUrl((attr: string): string => img.getAttr(attr));
    if (source === undefined || /^data:/i.test(source)) {
      continue;
    }
    const safeUrl = safeArticleExportUrl(source, true);
    if (safeUrl === undefined) {
      img.removeAttr('src');
      img.removeAttr('srcset');
      continue;
    }
    let list = imagesByUrl.get(safeUrl);
    if (list === undefined) {
      list = [];
      imagesByUrl.set(safeUrl, list);
      uniqueUrls.push(safeUrl);
    }
    list.push(img);
  }

  if (uniqueUrls.length === 0) {
    return serializeHtmlDocument(doc);
  }

  const resolvedMap: Map<string, string | null> = new Map<string, string | null>();
  let nextIndex = 0;
  let budgetExceeded = false;
  let fatalMessage: string | undefined = undefined;

  const runWorker = async (): Promise<void> => {
    while (!budgetExceeded && fatalMessage === undefined && !options.isCancelled?.()) {
      const current = nextIndex;
      if (current >= uniqueUrls.length) {
        return;
      }
      nextIndex += 1;
      const imageUrl = uniqueUrls[current];
      try {
        const dataUrl = await resolveDataUrl(imageUrl);
        resolvedMap.set(imageUrl, dataUrl);
      } catch (error) {
        if (error instanceof ArticleExportBudgetExceededError) {
          budgetExceeded = true;
          return;
        }
        if (replaceFailedWithPlaceholder) {
          resolvedMap.set(imageUrl, null);
        } else if (useOriginalOnFailure) {
          resolvedMap.set(imageUrl, imageUrl);
        } else {
          fatalMessage = error instanceof Error && error.message.trim().length > 0
            ? error.message
            : '下载图片失败';
          return;
        }
      }
    }
  };

  const workerCount = Math.min(maxConcurrency, uniqueUrls.length);
  const workers: Array<Promise<void>> = [];
  for (let w = 0; w < workerCount; w += 1) {
    workers.push(runWorker());
  }
  await Promise.all(workers);

  if (options.isCancelled?.()) {
    return html;
  }
  if (budgetExceeded) {
    throw new ArticleExportBudgetExceededError();
  }
  if (fatalMessage !== undefined) {
    throw new Error(fatalMessage);
  }

  for (let u = 0; u < uniqueUrls.length; u += 1) {
    const imageUrl = uniqueUrls[u];
    const dataUrl = resolvedMap.get(imageUrl);
    const nodes = imagesByUrl.get(imageUrl);
    if (nodes === undefined) {
      continue;
    }
    for (let i = 0; i < nodes.length; i += 1) {
      const img = nodes[i];
      if (dataUrl === null || dataUrl === undefined) {
        const placeholder = new HtmlElement('span');
        placeholder.addClass('export-image-placeholder');
        const alt = img.getAttr('alt').trim();
        const label = alt.length > 0 ? `[图片加载失败] ${alt}` : '[图片加载失败]';
        placeholder.appendChild(new HtmlTextNode(label));
        img.replaceWith(placeholder);
      } else {
        img.setAttr('src', dataUrl);
        img.removeClass('lazy');
        img.removeAttr('srcset');
        img.removeAttr('sizes');
        img.setAttr('loading', 'eager');
      }
    }
  }

  return serializeHtmlDocument(doc);
}
