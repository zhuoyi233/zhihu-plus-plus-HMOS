import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { FORMULA_MAX_SVG_BYTES, anonymousFormulaHeaders, isFormulaSvgResponse, isMathJaxErrorSvg } from 'reader';
import {
  ARTICLE_EXPORT_IMAGE_MAX_BYTES,
  ARTICLE_EXPORT_IMAGE_MAX_REDIRECTS,
  ARTICLE_EXPORT_IMAGE_TIMEOUT_MS,
  ArticleExportBudgetExceededError,
  ArticleExportImageDataUrlResolver,
  isSupportedArticleExportImageMimeType,
  resolveArticleExportImageMimeType,
  safeArticleExportUrl
} from 'data';

export interface ArticleExportImageDownload {
  readonly bytes: Uint8Array;
  readonly mimeType: string;
}

const DEFAULT_MAX_TOTAL_IMAGE_BYTES: number = 96 * 1024 * 1024;
const REDIRECT_STATUS_CODES: Set<number> = new Set<number>([301, 302, 303, 307, 308]);

function findHeaderCaseInsensitive(header: Object | undefined, targetLower: string): string | undefined {
  if (header === undefined) {
    return undefined;
  }
  const record = header as Record<string, Object>;
  const keys = Object.keys(record);
  for (let index = 0; index < keys.length; index += 1) {
    if (keys[index].toLowerCase() === targetLower) {
      const value = record[keys[index]];
      if (typeof value === 'string') {
        return value;
      }
      if (Array.isArray(value) && value.length > 0 && typeof value[0] === 'string') {
        return value[0] as string;
      }
    }
  }
  return undefined;
}

function stripFragment(url: string): string {
  const hashIdx = url.indexOf('#');
  return hashIdx >= 0 ? url.slice(0, hashIdx) : url;
}

/**
 * 无凭据图片下载器：不附带账号 Cookie/认证/签名头，禁用自动重定向，逐跳校验重定向地址，
 * 且整条重定向链共享 15 秒期限（对齐上游 downloadArticleExportImage）。
 */
export async function downloadArticleExportImage(
  imageUrl: string,
  maxBytes: number = ARTICLE_EXPORT_IMAGE_MAX_BYTES
): Promise<ArticleExportImageDownload> {
  const safeMaxBytes = Math.min(ARTICLE_EXPORT_IMAGE_MAX_BYTES, Math.max(1, maxBytes));
  let currentUrl = safeArticleExportUrl(imageUrl, true);
  if (currentUrl === undefined) {
    throw new Error('不支持此图片地址');
  }
  if (/^data:/i.test(currentUrl)) {
    throw new Error('内嵌图片无需下载');
  }

  const deadline = Date.now() + ARTICLE_EXPORT_IMAGE_TIMEOUT_MS;
  const visitedUrls: Set<string> = new Set<string>();

  while (true) {
    const remainingMs = deadline - Date.now();
    if (remainingMs <= 0) {
      throw new Error('超时');
    }
    const normalized = stripFragment(currentUrl);
    if (visitedUrls.has(normalized)) {
      throw new Error('图片下载遇到循环重定向');
    }
    visitedUrls.add(normalized);

    const request = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: Math.min(remainingMs, 10000),
        readTimeout: remainingMs,
        usingCache: false,
        maxLimit: safeMaxBytes + 1,
        maxRedirects: 0
      };
      const formulaHeaders = anonymousFormulaHeaders(currentUrl);
      if (formulaHeaders !== undefined) {
        options.header = formulaHeaders;
        options.maxLimit = Math.min(safeMaxBytes + 1, FORMULA_MAX_SVG_BYTES);
      }
      const response = await request.request(currentUrl, options);
      const statusCode = Number(response.responseCode);

      // 公式端点应直接返回 SVG，跳转到验证页面时不能把 HTML 当作图片内联。
      if (formulaHeaders !== undefined && statusCode !== 200) {
        throw new Error(`公式请求失败：HTTP ${statusCode}`);
      }
      if (REDIRECT_STATUS_CODES.has(statusCode)) {
        if (visitedUrls.size > ARTICLE_EXPORT_IMAGE_MAX_REDIRECTS) {
          throw new Error('图片下载重定向次数超出限制');
        }
        const location = findHeaderCaseInsensitive(response.header, 'location') ?? '';
        const nextUrl = safeArticleExportUrl(location, true, currentUrl);
        if (nextUrl === undefined || /^data:/i.test(nextUrl)) {
          throw new Error('图片下载重定向到了不支持的地址');
        }
        currentUrl = nextUrl;
        continue;
      }

      if (statusCode < 200 || statusCode >= 300) {
        throw new Error(`下载图片失败: ${statusCode}`);
      }
      if (!(response.result instanceof ArrayBuffer)) {
        throw new Error('图片内容为空');
      }
      const buffer = response.result as ArrayBuffer;
      if (buffer.byteLength > safeMaxBytes) {
        throw new Error('图片超出单张下载大小限制');
      }
      if (buffer.byteLength === 0) {
        throw new Error('图片内容为空');
      }
      const bytes = new Uint8Array(buffer);
      const contentType = findHeaderCaseInsensitive(response.header, 'content-type');
      if (formulaHeaders !== undefined) {
        const svg = util.TextDecoder.create('utf-8').decodeToString(bytes);
        if (!isFormulaSvgResponse(contentType ?? '', svg) || isMathJaxErrorSvg(svg)) {
          throw new Error('公式响应不是有效的公式图');
        }
        return { bytes: bytes, mimeType: 'image/svg+xml' };
      }
      const mimeType = resolveArticleExportImageMimeType(contentType, currentUrl, bytes);
      if (!isSupportedArticleExportImageMimeType(mimeType)) {
        throw new Error(`不支持的图片类型：${mimeType}`);
      }
      return { bytes: bytes, mimeType: mimeType };
    } catch (error) {
      if (error instanceof Error) {
        throw error;
      }
      throw new Error('下载图片失败');
    } finally {
      request.destroy();
    }
  }
}

export function createArticleExportImageDataUrlResolver(
  maxTotalImageBytes: number = DEFAULT_MAX_TOTAL_IMAGE_BYTES
): ArticleExportImageDataUrlResolver {
  let totalImageBytes = 0;
  return async (imageUrl: string): Promise<string> => {
    const downloaded = await downloadArticleExportImage(imageUrl);
    totalImageBytes += downloaded.bytes.byteLength;
    if (totalImageBytes > maxTotalImageBytes) {
      throw new ArticleExportBudgetExceededError();
    }
    const base64 = await new util.Base64Helper().encodeToString(downloaded.bytes);
    return `data:${downloaded.mimeType};base64,${base64}`;
  };
}
