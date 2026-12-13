/**
 * 轻量级纯 ArkTS HTML 节点树与解析器，供导出清洗、图片内联、评论清理与 HTML->Markdown 转换共用。
 * 相比正则替换，基于节点树的处理可安全面对嵌套标签、残缺闭合标签与恶意属性。
 */

const VOID_ELEMENTS: Set<string> = new Set<string>([
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input',
  'link', 'meta', 'param', 'source', 'track', 'wbr'
]);

const RAW_TEXT_ELEMENTS: Set<string> = new Set<string>([
  'script', 'style', 'noscript', 'textarea', 'title'
]);

const AUTO_CLOSE_P_TRIGGERS: Set<string> = new Set<string>([
  'address', 'article', 'aside', 'blockquote', 'div', 'dl', 'fieldset',
  'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6',
  'header', 'hr', 'main', 'nav', 'ol', 'p', 'pre', 'section', 'table', 'ul'
]);

const NAMED_HTML_ENTITIES: Map<string, string> = new Map<string, string>([
  ['amp', '&'],
  ['lt', '<'],
  ['gt', '>'],
  ['quot', '"'],
  ['apos', '\''],
  ['nbsp', '\u00a0'],
  ['ensp', '\u2002'],
  ['emsp', '\u2003'],
  ['thinsp', '\u2009'],
  ['mdash', '\u2014'],
  ['ndash', '\u2013'],
  ['hellip', '\u2026'],
  ['copy', '\u00a9'],
  ['reg', '\u00ae'],
  ['trade', '\u2122'],
  ['times', '\u00d7'],
  ['divide', '\u00f7'],
  ['plusmn', '\u00b1'],
  ['laquo', '\u00ab'],
  ['raquo', '\u00bb'],
  ['ldquo', '\u201c'],
  ['rdquo', '\u201d'],
  ['lsquo', '\u2018'],
  ['rsquo', '\u2019'],
  ['middot', '\u00b7'],
  ['bull', '\u2022'],
  ['larr', '\u2190'],
  ['rarr', '\u2192'],
  ['uarr', '\u2191'],
  ['darr', '\u2193'],
  ['le', '\u2264'],
  ['ge', '\u2265'],
  ['ne', '\u2260'],
  ['approx', '\u2248'],
  ['infin', '\u221e'],
  ['deg', '\u00b0'],
  ['yen', '\u00a5'],
  ['euro', '\u20ac'],
  ['pound', '\u00a3'],
  ['cent', '\u00a2']
]);

export function escapeArticleExportHtml(text: string): string {
  let out = '';
  for (let index = 0; index < text.length; index += 1) {
    const ch = text.charAt(index);
    if (ch === '&') {
      out += '&amp;';
    } else if (ch === '<') {
      out += '&lt;';
    } else if (ch === '>') {
      out += '&gt;';
    } else if (ch === '"') {
      out += '&quot;';
    } else if (ch === '\'') {
      out += '&#x27;';
    } else {
      out += ch;
    }
  }
  return out;
}

function escapeHtmlTextNode(text: string): string {
  let out = '';
  for (let index = 0; index < text.length; index += 1) {
    const ch = text.charAt(index);
    if (ch === '&') {
      out += '&amp;';
    } else if (ch === '<') {
      out += '&lt;';
    } else if (ch === '>') {
      out += '&gt;';
    } else {
      out += ch;
    }
  }
  return out;
}

function escapeHtmlAttrValue(text: string): string {
  let out = '';
  for (let index = 0; index < text.length; index += 1) {
    const ch = text.charAt(index);
    if (ch === '&') {
      out += '&amp;';
    } else if (ch === '"') {
      out += '&quot;';
    } else if (ch === '<') {
      out += '&lt;';
    } else if (ch === '>') {
      out += '&gt;';
    } else {
      out += ch;
    }
  }
  return out;
}

function decodeNumericCodePoint(codePoint: number): string {
  if (!Number.isFinite(codePoint) || codePoint <= 0 || codePoint > 0x10ffff) {
    return '\ufffd';
  }
  if (codePoint >= 0xd800 && codePoint <= 0xdfff) {
    return '\ufffd';
  }
  return String.fromCodePoint(codePoint);
}

export function decodeArticleExportHtmlEntities(input: string): string {
  if (input.indexOf('&') < 0) {
    return input;
  }
  return input.replace(/&(?:#x([0-9a-fA-F]{1,6})|#([0-9]{1,7})|([A-Za-z][A-Za-z0-9]{1,15}));/g,
    (full: string, hex: string, dec: string, named: string): string => {
      if (hex !== undefined && hex.length > 0) {
        return decodeNumericCodePoint(parseInt(hex, 16));
      }
      if (dec !== undefined && dec.length > 0) {
        return decodeNumericCodePoint(parseInt(dec, 10));
      }
      if (named !== undefined && named.length > 0) {
        const direct = NAMED_HTML_ENTITIES.get(named);
        if (direct !== undefined) {
          return direct;
        }
        const lower = NAMED_HTML_ENTITIES.get(named.toLowerCase());
        if (lower !== undefined) {
          return lower;
        }
      }
      return full;
    });
}

export class HtmlNode {
  parent: HtmlElement | undefined = undefined;

  remove(): void {
    if (this.parent === undefined) {
      return;
    }
    const siblings = this.parent.children;
    const index = siblings.indexOf(this);
    if (index >= 0) {
      siblings.splice(index, 1);
    }
    this.parent = undefined;
  }

  insertBeforeSelf(node: HtmlNode): void {
    if (this.parent === undefined) {
      return;
    }
    if (node.parent !== undefined) {
      node.remove();
    }
    const siblings = this.parent.children;
    const index = siblings.indexOf(this);
    if (index >= 0) {
      siblings.splice(index, 0, node);
      node.parent = this.parent;
    }
  }

  replaceWith(node: HtmlNode): void {
    if (this.parent === undefined) {
      return;
    }
    if (node.parent !== undefined) {
      node.remove();
    }
    const siblings = this.parent.children;
    const index = siblings.indexOf(this);
    if (index >= 0) {
      siblings[index] = node;
      node.parent = this.parent;
    }
    this.parent = undefined;
  }
}

export class HtmlTextNode extends HtmlNode {
  text: string;

  constructor(text: string) {
    super();
    this.text = text;
  }
}

export class HtmlElement extends HtmlNode {
  readonly tagName: string;
  readonly attrs: Map<string, string> = new Map<string, string>();
  readonly attrOrder: Array<string> = [];
  readonly children: Array<HtmlNode> = [];

  constructor(tagName: string) {
    super();
    this.tagName = tagName.toLowerCase();
  }

  appendChild(child: HtmlNode): void {
    if (child.parent !== undefined) {
      child.remove();
    }
    child.parent = this;
    this.children.push(child);
  }

  getAttr(name: string): string {
    return this.attrs.get(name.toLowerCase()) ?? '';
  }

  hasAttr(name: string): boolean {
    return this.attrs.has(name.toLowerCase());
  }

  setAttr(name: string, value: string): void {
    const key = name.toLowerCase();
    if (!this.attrs.has(key)) {
      this.attrOrder.push(key);
    }
    this.attrs.set(key, value);
  }

  removeAttr(name: string): void {
    const key = name.toLowerCase();
    if (!this.attrs.has(key)) {
      return;
    }
    this.attrs.delete(key);
    const index = this.attrOrder.indexOf(key);
    if (index >= 0) {
      this.attrOrder.splice(index, 1);
    }
  }

  getClassNames(): Array<string> {
    const raw = this.getAttr('class').trim();
    if (raw.length === 0) {
      return [];
    }
    return raw.split(/\s+/).filter((item: string): boolean => item.length > 0);
  }

  hasClass(className: string): boolean {
    return this.getClassNames().includes(className);
  }

  addClass(className: string): void {
    const trimmed = className.trim();
    if (trimmed.length === 0) {
      return;
    }
    const existing = this.getClassNames();
    if (!existing.includes(trimmed)) {
      existing.push(trimmed);
      this.setAttr('class', existing.join(' '));
    }
  }

  removeClass(className: string): void {
    const existing = this.getClassNames();
    const filtered = existing.filter((item: string): boolean => item !== className);
    if (filtered.length === 0) {
      this.removeAttr('class');
    } else if (filtered.length !== existing.length) {
      this.setAttr('class', filtered.join(' '));
    }
  }

  childElements(): Array<HtmlElement> {
    const result: Array<HtmlElement> = [];
    for (let index = 0; index < this.children.length; index += 1) {
      const child = this.children[index];
      if (child instanceof HtmlElement) {
        result.push(child);
      }
    }
    return result;
  }

  textContent(): string {
    let out = '';
    for (let index = 0; index < this.children.length; index += 1) {
      const child = this.children[index];
      if (child instanceof HtmlTextNode) {
        out += child.text;
      } else if (child instanceof HtmlElement) {
        out += child.textContent();
      }
    }
    return out;
  }

  findAll(predicate: (element: HtmlElement) => boolean): Array<HtmlElement> {
    const results: Array<HtmlElement> = [];
    const visit = (node: HtmlElement): void => {
      for (let index = 0; index < node.children.length; index += 1) {
        const child = node.children[index];
        if (child instanceof HtmlElement) {
          if (predicate(child)) {
            results.push(child);
          }
          visit(child);
        }
      }
    };
    visit(this);
    return results;
  }

  findFirst(predicate: (element: HtmlElement) => boolean): HtmlElement | undefined {
    for (let index = 0; index < this.children.length; index += 1) {
      const child = this.children[index];
      if (child instanceof HtmlElement) {
        if (predicate(child)) {
          return child;
        }
        const nested = child.findFirst(predicate);
        if (nested !== undefined) {
          return nested;
        }
      }
    }
    return undefined;
  }

  selectByTag(tagName: string): Array<HtmlElement> {
    const target = tagName.toLowerCase();
    return this.findAll((el: HtmlElement): boolean => el.tagName === target);
  }

  innerHtml(): string {
    let out = '';
    const isRawText = RAW_TEXT_ELEMENTS.has(this.tagName);
    for (let index = 0; index < this.children.length; index += 1) {
      const child = this.children[index];
      if (child instanceof HtmlTextNode) {
        out += isRawText ? child.text : escapeHtmlTextNode(child.text);
      } else if (child instanceof HtmlElement) {
        out += child.outerHtml();
      }
    }
    return out;
  }

  outerHtml(): string {
    let out = `<${this.tagName}`;
    for (let index = 0; index < this.attrOrder.length; index += 1) {
      const key = this.attrOrder[index];
      const value = this.attrs.get(key);
      if (value !== undefined) {
        out += ` ${key}="${escapeHtmlAttrValue(value)}"`;
      }
    }
    if (VOID_ELEMENTS.has(this.tagName)) {
      out += '>';
      return out;
    }
    out += '>';
    out += this.innerHtml();
    out += `</${this.tagName}>`;
    return out;
  }
}

export interface ParsedHtmlDocument {
  readonly doctype: string;
  readonly root: HtmlElement;
}

function isWhitespaceChar(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === '\f';
}

function isTagNameStart(ch: string): boolean {
  const code = ch.charCodeAt(0);
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
}

function isTagNameChar(ch: string): boolean {
  const code = ch.charCodeAt(0);
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122) ||
    (code >= 48 && code <= 57) || ch === '-' || ch === '_' || ch === ':';
}

function isAttrNameChar(ch: string): boolean {
  return !isWhitespaceChar(ch) && ch !== '=' && ch !== '>' && ch !== '/' && ch !== '<';
}

interface ParsedOpenTag {
  readonly element: HtmlElement;
  readonly selfClosing: boolean;
  readonly nextIndex: number;
}

function parseOpenTag(html: string, startIndex: number): ParsedOpenTag | undefined {
  let cursor = startIndex + 1;
  if (cursor >= html.length || !isTagNameStart(html.charAt(cursor))) {
    return undefined;
  }
  const nameStart = cursor;
  while (cursor < html.length && isTagNameChar(html.charAt(cursor))) {
    cursor += 1;
  }
  const tagName = html.slice(nameStart, cursor).toLowerCase();
  const element = new HtmlElement(tagName);
  let selfClosing = false;

  while (cursor < html.length) {
    while (cursor < html.length && isWhitespaceChar(html.charAt(cursor))) {
      cursor += 1;
    }
    if (cursor >= html.length) {
      break;
    }
    const ch = html.charAt(cursor);
    if (ch === '>') {
      cursor += 1;
      return { element: element, selfClosing: selfClosing, nextIndex: cursor };
    }
    if (ch === '/') {
      if (cursor + 1 < html.length && html.charAt(cursor + 1) === '>') {
        selfClosing = true;
        cursor += 2;
        return { element: element, selfClosing: selfClosing, nextIndex: cursor };
      }
      cursor += 1;
      continue;
    }
    if (!isAttrNameChar(ch)) {
      cursor += 1;
      continue;
    }
    const attrStart = cursor;
    while (cursor < html.length && isAttrNameChar(html.charAt(cursor))) {
      cursor += 1;
    }
    const attrName = html.slice(attrStart, cursor).toLowerCase();
    while (cursor < html.length && isWhitespaceChar(html.charAt(cursor))) {
      cursor += 1;
    }
    let attrValue = '';
    if (cursor < html.length && html.charAt(cursor) === '=') {
      cursor += 1;
      while (cursor < html.length && isWhitespaceChar(html.charAt(cursor))) {
        cursor += 1;
      }
      if (cursor < html.length) {
        const quote = html.charAt(cursor);
        if (quote === '"' || quote === '\'') {
          cursor += 1;
          const valueStart = cursor;
          while (cursor < html.length && html.charAt(cursor) !== quote) {
            cursor += 1;
          }
          attrValue = decodeArticleExportHtmlEntities(html.slice(valueStart, cursor));
          if (cursor < html.length && html.charAt(cursor) === quote) {
            cursor += 1;
          }
        } else {
          const valueStart = cursor;
          while (cursor < html.length && !isWhitespaceChar(html.charAt(cursor)) && html.charAt(cursor) !== '>') {
            cursor += 1;
          }
          attrValue = decodeArticleExportHtmlEntities(html.slice(valueStart, cursor));
        }
      }
    }
    if (attrName.length > 0 && !element.hasAttr(attrName)) {
      element.setAttr(attrName, attrValue);
    }
  }

  return { element: element, selfClosing: selfClosing, nextIndex: cursor };
}

function autoCloseBeforeOpening(stack: Array<HtmlElement>, nextTag: string): void {
  if (stack.length <= 1) {
    return;
  }
  const topTag = stack[stack.length - 1].tagName;
  if (topTag === 'p' && AUTO_CLOSE_P_TRIGGERS.has(nextTag)) {
    stack.pop();
    return;
  }
  if (nextTag === 'li' && topTag === 'li') {
    stack.pop();
    return;
  }
  if ((nextTag === 'dt' || nextTag === 'dd') && (topTag === 'dt' || topTag === 'dd')) {
    stack.pop();
    return;
  }
  if ((nextTag === 'td' || nextTag === 'th') && (topTag === 'td' || topTag === 'th')) {
    stack.pop();
    return;
  }
  if (nextTag === 'tr') {
    while (stack.length > 1) {
      const current = stack[stack.length - 1].tagName;
      if (current === 'td' || current === 'th' || current === 'tr') {
        stack.pop();
      } else {
        break;
      }
    }
    return;
  }
  if (nextTag === 'thead' || nextTag === 'tbody' || nextTag === 'tfoot') {
    while (stack.length > 1) {
      const current = stack[stack.length - 1].tagName;
      if (current === 'td' || current === 'th' || current === 'tr' ||
        current === 'thead' || current === 'tbody' || current === 'tfoot') {
        stack.pop();
      } else {
        break;
      }
    }
  }
}

function findRawTextCloseIndex(html: string, fromIndex: number, tagName: string): number {
  const lowerHtml = html.toLowerCase();
  const needle = `</${tagName}`;
  let searchPos = fromIndex;
  while (searchPos < html.length) {
    const found = lowerHtml.indexOf(needle, searchPos);
    if (found < 0) {
      return -1;
    }
    const afterName = found + needle.length;
    if (afterName >= html.length) {
      return found;
    }
    const nextChar = html.charAt(afterName);
    if (nextChar === '>' || isWhitespaceChar(nextChar) || nextChar === '/') {
      return found;
    }
    searchPos = afterName;
  }
  return -1;
}

function parseIntoRoot(html: string, captureDoctype: boolean): ParsedHtmlDocument {
  const root = new HtmlElement('#root');
  const stack: Array<HtmlElement> = [root];
  let doctype = '';
  let index = 0;

  while (index < html.length) {
    const ltIndex = html.indexOf('<', index);
    if (ltIndex < 0) {
      const trailing = html.slice(index);
      if (trailing.length > 0) {
        stack[stack.length - 1].appendChild(new HtmlTextNode(decodeArticleExportHtmlEntities(trailing)));
      }
      break;
    }

    if (ltIndex > index) {
      const textChunk = html.slice(index, ltIndex);
      stack[stack.length - 1].appendChild(new HtmlTextNode(decodeArticleExportHtmlEntities(textChunk)));
    }

    // HTML comment <!-- ... -->
    if (html.startsWith('<!--', ltIndex)) {
      const endComment = html.indexOf('-->', ltIndex + 4);
      index = endComment >= 0 ? endComment + 3 : html.length;
      continue;
    }

    // CDATA or declaration <! ... > / <? ... >
    if (ltIndex + 1 < html.length && (html.charAt(ltIndex + 1) === '!' || html.charAt(ltIndex + 1) === '?')) {
      const endDecl = html.indexOf('>', ltIndex + 2);
      if (endDecl < 0) {
        break;
      }
      const rawDecl = html.slice(ltIndex, endDecl + 1);
      if (captureDoctype && doctype.length === 0 && /^<!doctype\b/i.test(rawDecl)) {
        doctype = rawDecl;
      }
      index = endDecl + 1;
      continue;
    }

    // Closing tag </name>
    if (ltIndex + 1 < html.length && html.charAt(ltIndex + 1) === '/') {
      let cursor = ltIndex + 2;
      while (cursor < html.length && isWhitespaceChar(html.charAt(cursor))) {
        cursor += 1;
      }
      const nameStart = cursor;
      while (cursor < html.length && isTagNameChar(html.charAt(cursor))) {
        cursor += 1;
      }
      const closeName = html.slice(nameStart, cursor).toLowerCase();
      const gtIndex = html.indexOf('>', cursor);
      index = gtIndex >= 0 ? gtIndex + 1 : html.length;

      if (closeName.length > 0) {
        let matchIndex = -1;
        for (let pos = stack.length - 1; pos >= 1; pos -= 1) {
          if (stack[pos].tagName === closeName) {
            matchIndex = pos;
            break;
          }
        }
        if (matchIndex >= 1) {
          stack.splice(matchIndex);
        }
      }
      continue;
    }

    // Opening tag
    const parsed = parseOpenTag(html, ltIndex);
    if (parsed === undefined) {
      stack[stack.length - 1].appendChild(new HtmlTextNode('<'));
      index = ltIndex + 1;
      continue;
    }

    const element = parsed.element;
    index = parsed.nextIndex;
    autoCloseBeforeOpening(stack, element.tagName);
    stack[stack.length - 1].appendChild(element);

    if (RAW_TEXT_ELEMENTS.has(element.tagName) && !parsed.selfClosing) {
      const closeStart = findRawTextCloseIndex(html, index, element.tagName);
      if (closeStart < 0) {
        const rawRest = html.slice(index);
        if (rawRest.length > 0) {
          element.appendChild(new HtmlTextNode(rawRest));
        }
        index = html.length;
      } else {
        const rawContent = html.slice(index, closeStart);
        if (rawContent.length > 0) {
          element.appendChild(new HtmlTextNode(rawContent));
        }
        const gtIndex = html.indexOf('>', closeStart + 2);
        index = gtIndex >= 0 ? gtIndex + 1 : html.length;
      }
      continue;
    }

    if (!parsed.selfClosing && !VOID_ELEMENTS.has(element.tagName)) {
      stack.push(element);
    }
  }

  return { doctype: doctype, root: root };
}

export function parseHtmlFragment(html: string): HtmlElement {
  return parseIntoRoot(html, false).root;
}

export function parseHtmlDocument(html: string): ParsedHtmlDocument {
  return parseIntoRoot(html, true);
}

export function serializeHtmlDocument(doc: ParsedHtmlDocument): string {
  const prefix = doc.doctype.length > 0 ? `${doc.doctype}\n` : '';
  return `${prefix}${doc.root.innerHtml()}`;
}
