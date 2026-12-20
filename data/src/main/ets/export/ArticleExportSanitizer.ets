import {
  escapeArticleExportHtml,
  HtmlElement,
  HtmlNode,
  HtmlTextNode,
  parseHtmlFragment
} from './ArticleExportHtmlTree';

export const ARTICLE_EXPORT_CONTENT_BASE_URL: string = 'https://www.zhihu.com/';

const REMOVED_WITH_CONTENT_TAGS: Set<string> = new Set<string>([
  'script', 'style', 'noscript', 'template', 'form', 'input',
  'button', 'textarea', 'select', 'link', 'meta', 'base', 'svg'
]);

const EMBEDDED_MEDIA_TAGS: Set<string> = new Set<string>([
  'iframe', 'video', 'audio', 'embed', 'object'
]);

/** 对齐上游 Ksoup Safelist.relaxed() + articleExportSafelist() 扩展标签白名单。 */
const ALLOWED_TAGS: Set<string> = new Set<string>([
  'a', 'b', 'blockquote', 'br', 'caption', 'cite', 'code', 'col', 'colgroup',
  'dd', 'del', 'div', 'dl', 'dt', 'em', 'figcaption', 'figure',
  'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'hr', 'i', 'img', 'kbd', 'li',
  'ol', 'p', 'pre', 'q', 's', 'small', 'span', 'strike', 'strong', 'sub', 'sup',
  'table', 'tbody', 'td', 'tfoot', 'th', 'thead', 'tr', 'u', 'ul'
]);

const GLOBAL_ALLOWED_ATTRS: Set<string> = new Set<string>([
  'id', 'class', 'title', 'lang', 'dir', 'style', 'data-pid'
]);

const TAG_ALLOWED_ATTRS: Map<string, Set<string>> = new Map<string, Set<string>>([
  ['a', new Set<string>(['href', 'title'])],
  ['blockquote', new Set<string>(['cite'])],
  ['col', new Set<string>(['span', 'width'])],
  ['colgroup', new Set<string>(['span', 'width'])],
  ['img', new Set<string>(['align', 'alt', 'height', 'src', 'title', 'width', 'eeimg', 'data-rawwidth', 'data-rawheight', 'loading'])],
  ['ol', new Set<string>(['start', 'type'])],
  ['q', new Set<string>(['cite'])],
  ['table', new Set<string>(['summary', 'width'])],
  ['td', new Set<string>(['abbr', 'axis', 'colspan', 'rowspan', 'width', 'align'])],
  ['th', new Set<string>(['abbr', 'axis', 'colspan', 'rowspan', 'scope', 'width', 'align'])],
  ['ul', new Set<string>(['type'])],
  ['sup', new Set<string>(['data-draft-type', 'data-numero', 'data-text', 'data-url'])],
  ['pre', new Set<string>(['lang', 'data-language'])],
  ['code', new Set<string>(['data-language'])],
  ['li', new Set<string>(['value'])]
]);

const DATA_IMAGE_BASE64_REGEX: RegExp = /^data:image\/(?:png|jpeg|gif|webp|avif|bmp);base64,[A-Za-z0-9+/]+={0,2}$/i;
const COLOR_VALUE_REGEX: RegExp = /^(?:#[0-9a-f]{3}|#[0-9a-f]{4}|#[0-9a-f]{6}|#[0-9a-f]{8}|[a-z]+|rgba?\([0-9.,% ]+\))$/;
const FONT_WEIGHT_NUM_REGEX: RegExp = /^[1-9]00$/;
const VERTICAL_ALIGN_NUM_REGEX: RegExp = /^-?[0-9]+(?:\.[0-9]+)?(?:px|em|ex|rem|%)?$/;
const SIZE_VALUE_REGEX: RegExp = /^[0-9]+(?:\.[0-9]+)?(?:px|em|ex|rem|%)?$/;

const ALLOWED_TEXT_ALIGN: Set<string> = new Set<string>(['left', 'right', 'center', 'justify', 'start', 'end']);
const ALLOWED_FONT_WEIGHT: Set<string> = new Set<string>(['normal', 'bold', 'bolder', 'lighter']);
const ALLOWED_FONT_STYLE: Set<string> = new Set<string>(['normal', 'italic', 'oblique']);
const ALLOWED_TEXT_DECORATION: Set<string> = new Set<string>(['none', 'underline', 'overline', 'line-through']);
const ALLOWED_WHITE_SPACE: Set<string> = new Set<string>(['normal', 'pre', 'pre-wrap', 'pre-line', 'break-spaces']);
const ALLOWED_VERTICAL_ALIGN: Set<string> = new Set<string>([
  'baseline', 'sub', 'super', 'middle', 'top', 'bottom', 'text-top', 'text-bottom'
]);
const ALLOWED_SIZE_KEYWORDS: Set<string> = new Set<string>(['auto', 'normal']);

function hasIsoControlOrBackslash(value: string): boolean {
  for (let index = 0; index < value.length; index += 1) {
    const code = value.charCodeAt(index);
    if (code <= 0x1f || (code >= 0x7f && code <= 0x9f) || code === 0x5c) {
      return true;
    }
  }
  return false;
}

interface ParsedUrlParts {
  readonly scheme: string;
  readonly host: string;
  readonly port: string;
  readonly path: string;
  readonly query: string;
  readonly fragment: string;
}

function parseHttpLikeAbsoluteUrl(raw: string): ParsedUrlParts | undefined {
  const match = /^([A-Za-z][A-Za-z0-9+.-]*):\/\/([^/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$/.exec(raw);
  if (match === null) {
    return undefined;
  }
  const scheme = match[1].toLowerCase();
  const authority = match[2];
  if (authority.length === 0 || authority.indexOf('@') >= 0) {
    return undefined;
  }
  let host = authority;
  let port = '';
  if (authority.startsWith('[')) {
    const closeBracket = authority.indexOf(']');
    if (closeBracket < 0) {
      return undefined;
    }
    host = authority.slice(0, closeBracket + 1).toLowerCase();
    const rest = authority.slice(closeBracket + 1);
    if (rest.length > 0) {
      if (!rest.startsWith(':') || !/^\d+$/.test(rest.slice(1))) {
        return undefined;
      }
      port = rest.slice(1);
    }
  } else {
    const colon = authority.lastIndexOf(':');
    if (colon >= 0) {
      host = authority.slice(0, colon).toLowerCase();
      port = authority.slice(colon + 1);
      if (port.length === 0 || !/^\d+$/.test(port)) {
        return undefined;
      }
    } else {
      host = authority.toLowerCase();
    }
  }
  if (host.trim().length === 0 || /\s/.test(host)) {
    return undefined;
  }
  const path = match[3] ?? '';
  const query = match[4] ?? '';
  const fragment = match[5] ?? '';
  return {
    scheme: scheme,
    host: host,
    port: port,
    path: path.length > 0 ? path : '/',
    query: query,
    fragment: fragment
  };
}

function removeDotSegments(rawPath: string): string {
  const inputSegments = rawPath.split('/');
  const output: Array<string> = [];
  const trailingSlash = rawPath.endsWith('/') || rawPath.endsWith('/.') || rawPath.endsWith('/..');
  for (let index = 0; index < inputSegments.length; index += 1) {
    const seg = inputSegments[index];
    if (seg === '' || seg === '.') {
      continue;
    }
    if (seg === '..') {
      if (output.length > 0) {
        output.pop();
      }
    } else {
      output.push(seg);
    }
  }
  let result = `/${output.join('/')}`;
  if (trailingSlash && result !== '/') {
    result += '/';
  }
  return result;
}

function resolveAgainstBaseUrl(value: string, baseUrl: string): string | undefined {
  if (/^[A-Za-z][A-Za-z0-9+.-]*:/.test(value)) {
    return value;
  }
  const base = parseHttpLikeAbsoluteUrl(baseUrl);
  if (base === undefined) {
    return undefined;
  }
  const baseAuthority = base.port.length > 0 ? `${base.host}:${base.port}` : base.host;
  if (value.startsWith('//')) {
    return `${base.scheme}:${value}`;
  }
  if (value.startsWith('/')) {
    const match = /^([^?#]*)(\?[^#]*)?(#.*)?$/.exec(value);
    const path = removeDotSegments(match !== null ? (match[1] ?? '/') : '/');
    const query = match !== null ? (match[2] ?? '') : '';
    const fragment = match !== null ? (match[3] ?? '') : '';
    return `${base.scheme}://${baseAuthority}${path}${query}${fragment}`;
  }
  if (value.startsWith('?')) {
    const hashIdx = value.indexOf('#');
    const query = hashIdx >= 0 ? value.slice(0, hashIdx) : value;
    const fragment = hashIdx >= 0 ? value.slice(hashIdx) : '';
    return `${base.scheme}://${baseAuthority}${base.path}${query}${fragment}`;
  }
  if (value.startsWith('#')) {
    return `${base.scheme}://${baseAuthority}${base.path}${base.query}${value}`;
  }
  const match = /^([^?#]*)(\?[^#]*)?(#.*)?$/.exec(value);
  const relPath = match !== null ? (match[1] ?? '') : value;
  const query = match !== null ? (match[2] ?? '') : '';
  const fragment = match !== null ? (match[3] ?? '') : '';
  const lastSlash = base.path.lastIndexOf('/');
  const baseDir = lastSlash >= 0 ? base.path.slice(0, lastSlash + 1) : '/';
  const mergedPath = removeDotSegments(`${baseDir}${relPath}`);
  return `${base.scheme}://${baseAuthority}${mergedPath}${query}${fragment}`;
}

function formatNormalizedUrl(parts: ParsedUrlParts): string {
  const isDefaultPort = (parts.scheme === 'https' && parts.port === '443') ||
    (parts.scheme === 'http' && parts.port === '80');
  const authority = parts.port.length > 0 && !isDefaultPort ? `${parts.host}:${parts.port}` : parts.host;
  return `${parts.scheme}://${authority}${parts.path}${parts.query}${parts.fragment}`;
}

/** 相对地址沿用原来的知乎根基准；离线文档和 WebView 都不再借用知乎 origin。 */
export function safeArticleExportUrl(
  raw: string,
  image: boolean = false,
  baseUrl: string = ARTICLE_EXPORT_CONTENT_BASE_URL
): string | undefined {
  const value = raw.trim();
  if (value.length === 0 || hasIsoControlOrBackslash(value)) {
    return undefined;
  }
  if (value.startsWith('#')) {
    return image ? undefined : value;
  }
  if (image && DATA_IMAGE_BASE64_REGEX.test(value)) {
    return value;
  }
  const resolved = resolveAgainstBaseUrl(value, baseUrl);
  if (resolved === undefined || resolved.length === 0) {
    return undefined;
  }
  const parsed = parseHttpLikeAbsoluteUrl(resolved);
  if (parsed === undefined) {
    return undefined;
  }
  if (parsed.scheme !== 'https' && (image || parsed.scheme !== 'http')) {
    return undefined;
  }
  return formatNormalizedUrl(parsed);
}

/** 对齐上游 ZhihuUtils.extractImageUrl 优先级。 */
export function extractExportImageUrl(getAttribute: (name: string) => string): string | undefined {
  const originalToken = getAttribute('data-original-token').trim();
  if (originalToken.startsWith('v2-')) {
    return `https://pic1.zhimg.com/${originalToken}`;
  }
  const candidates: Array<string> = [
    getAttribute('data-original').trim(),
    getAttribute('data-default-watermark-src').trim(),
    getAttribute('data-actualsrc').trim(),
    getAttribute('data-thumbnail').trim(),
    getAttribute('src').trim()
  ];
  for (let index = 0; index < candidates.length; index += 1) {
    if (candidates[index].length > 0) {
      return candidates[index];
    }
  }
  return undefined;
}

/** 仅保留无 URL、无函数求值的排版和颜色，不能用 CSS 绕过资源校验。 */
export function safeArticleExportStyle(style: string): string {
  const declarations = style.split(';');
  const kept: Array<string> = [];
  for (let index = 0; index < declarations.length; index += 1) {
    const declaration = declarations[index];
    const colonIndex = declaration.indexOf(':');
    if (colonIndex < 0) {
      continue;
    }
    const property = declaration.slice(0, colonIndex).trim().toLowerCase();
    const value = declaration.slice(colonIndex + 1).trim().toLowerCase();
    let allowed = false;
    if (property === 'color' || property === 'background-color') {
      allowed = COLOR_VALUE_REGEX.test(value);
    } else if (property === 'text-align') {
      allowed = ALLOWED_TEXT_ALIGN.has(value);
    } else if (property === 'font-weight') {
      allowed = ALLOWED_FONT_WEIGHT.has(value) || FONT_WEIGHT_NUM_REGEX.test(value);
    } else if (property === 'font-style') {
      allowed = ALLOWED_FONT_STYLE.has(value);
    } else if (property === 'text-decoration') {
      allowed = ALLOWED_TEXT_DECORATION.has(value);
    } else if (property === 'white-space') {
      allowed = ALLOWED_WHITE_SPACE.has(value);
    } else if (property === 'vertical-align') {
      allowed = ALLOWED_VERTICAL_ALIGN.has(value) || VERTICAL_ALIGN_NUM_REGEX.test(value);
    } else if (property === 'font-size' || property === 'line-height' ||
      property === 'width' || property === 'height' || property === 'max-width') {
      allowed = ALLOWED_SIZE_KEYWORDS.has(value) || SIZE_VALUE_REGEX.test(value);
    }
    if (allowed) {
      kept.push(`${property}:${value}`);
    }
  }
  return kept.join(';');
}

function isAttrAllowedOnTag(tagName: string, attrName: string): boolean {
  if (GLOBAL_ALLOWED_ATTRS.has(attrName)) {
    return true;
  }
  const perTag = TAG_ALLOWED_ATTRS.get(tagName);
  return perTag !== undefined && perTag.has(attrName);
}

function sanitizeNodeIntoParent(node: HtmlNode, targetParent: HtmlElement): void {
  if (node instanceof HtmlTextNode) {
    targetParent.appendChild(new HtmlTextNode(node.text));
    return;
  }
  if (!(node instanceof HtmlElement)) {
    return;
  }
  const tag = node.tagName;
  if (REMOVED_WITH_CONTENT_TAGS.has(tag)) {
    return;
  }

  // 交互嵌入不能进入离线文档，保留可读的原链接与静态封面。
  if (EMBEDDED_MEDIA_TAGS.has(tag)) {
    let source = node.getAttr('src').trim();
    if (source.length === 0) {
      source = node.getAttr('data').trim();
    }
    if (source.length === 0) {
      const sourceChild = node.findFirst((el: HtmlElement): boolean =>
        el.tagName === 'source' && el.getAttr('src').trim().length > 0);
      if (sourceChild !== undefined) {
        source = sourceChild.getAttr('src').trim();
      }
    }
    const link = safeArticleExportUrl(source, false);
    const poster = safeArticleExportUrl(node.getAttr('poster'), true);
    if (poster !== undefined) {
      const img = new HtmlElement('img');
      img.setAttr('src', poster);
      img.setAttr('loading', 'eager');
      targetParent.appendChild(img);
    }
    if (link !== undefined) {
      const label = node.getAttr('title').trim().length > 0 ? node.getAttr('title').trim() : link;
      const p = new HtmlElement('p');
      const a = new HtmlElement('a');
      a.setAttr('href', link);
      a.appendChild(new HtmlTextNode(label));
      p.appendChild(a);
      targetParent.appendChild(p);
    } else {
      const fallbackText = node.textContent().trim();
      if (fallbackText.length > 0) {
        const p = new HtmlElement('p');
        p.appendChild(new HtmlTextNode(fallbackText));
        targetParent.appendChild(p);
      }
    }
    return;
  }

  // 非白名单标签：剥离标签壳，保留其安全子节点（与 Ksoup Cleaner 一致）。
  if (!ALLOWED_TAGS.has(tag)) {
    for (let index = 0; index < node.children.length; index += 1) {
      sanitizeNodeIntoParent(node.children[index], targetParent);
    }
    return;
  }

  // 图片节点规范化 src
  if (tag === 'img') {
    const extracted = extractExportImageUrl((attr: string): string => node.getAttr(attr));
    const safeSrc = extracted !== undefined ? safeArticleExportUrl(extracted, true) : undefined;
    if (safeSrc === undefined) {
      return;
    }
    const cleanImg = new HtmlElement('img');
    for (let index = 0; index < node.attrOrder.length; index += 1) {
      const key = node.attrOrder[index];
      if (!isAttrAllowedOnTag('img', key) || key === 'src' || key === 'loading') {
        continue;
      }
      const rawVal = node.getAttr(key);
      if (key === 'style') {
        const safeStyle = safeArticleExportStyle(rawVal);
        if (safeStyle.length > 0) {
          cleanImg.setAttr('style', safeStyle);
        }
      } else if (key === 'class') {
        const classes = rawVal.trim().split(/\s+/)
          .filter((item: string): boolean => item.length > 0 && item !== 'lazy');
        if (classes.length > 0) {
          cleanImg.setAttr('class', classes.join(' '));
        }
      } else {
        cleanImg.setAttr(key, rawVal);
      }
    }
    cleanImg.setAttr('src', safeSrc);
    cleanImg.setAttr('loading', 'eager');
    targetParent.appendChild(cleanImg);
    return;
  }

  const cleanElement = new HtmlElement(tag);
  for (let index = 0; index < node.attrOrder.length; index += 1) {
    const key = node.attrOrder[index];
    if (!isAttrAllowedOnTag(tag, key)) {
      continue;
    }
    const rawVal = node.getAttr(key);
    if (key === 'href' || key === 'cite' || key === 'data-url') {
      const safeUrl = safeArticleExportUrl(rawVal, false);
      if (safeUrl !== undefined) {
        cleanElement.setAttr(key, safeUrl);
      }
    } else if (key === 'style') {
      const safeStyle = safeArticleExportStyle(rawVal);
      if (safeStyle.length > 0) {
        cleanElement.setAttr('style', safeStyle);
      }
    } else {
      cleanElement.setAttr(key, rawVal);
    }
  }

  for (let index = 0; index < node.children.length; index += 1) {
    sanitizeNodeIntoParent(node.children[index], cleanElement);
  }
  targetParent.appendChild(cleanElement);
}

/** 只用于不可信正文；模板及本地脚注脚本不经过清洗。 */
export function prepareArticleExportContentHtml(content: string): string {
  if (content.trim().length === 0) {
    return '';
  }
  const sourceRoot = parseHtmlFragment(content);
  const cleanRoot = new HtmlElement('#clean');
  for (let index = 0; index < sourceRoot.children.length; index += 1) {
    sanitizeNodeIntoParent(sourceRoot.children[index], cleanRoot);
  }
  return cleanRoot.innerHtml();
}

export { escapeArticleExportHtml };
