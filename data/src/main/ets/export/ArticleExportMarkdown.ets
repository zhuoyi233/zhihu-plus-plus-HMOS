import { ArticleExportSource } from './ArticleExportModels';
import {
  HtmlElement,
  HtmlNode,
  HtmlTextNode,
  parseHtmlFragment
} from './ArticleExportHtmlTree';
import { extractExportImageUrl } from './ArticleExportSanitizer';

const ZHIHU_EQUATION_URL_PREFIX: string = 'https://www.zhihu.com/equation?tex=';
const OVERLONG_FORMULA_SOURCE_LIMIT: number = 4096;

export interface ZhihuEquationSemantics {
  readonly isDisplay: boolean;
  readonly hasEquationTag: boolean;
}

function isLetterChar(ch: string): boolean {
  const code = ch.charCodeAt(0);
  return (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
}

function isWhitespaceChar(ch: string): boolean {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === '\f';
}

interface ParsedEnvName {
  readonly name: string;
  readonly afterIndex: number;
}

/** 知乎 MathJax 将顶层行分隔、tag 命令和 align 环境视为块级公式；矩阵内部换行仍为行内，原 TeX 不改写。 */
export function analyzeZhihuEquationSemantics(tex: string): ZhihuEquationSemantics {
  let index = 0;
  let groupDepth = 0;
  let isDisplay = false;
  let hasEquationTag = false;
  const environments: Array<string> = [];

  const skipIgnorable = (start: number): number => {
    let cursor = start;
    while (cursor < tex.length) {
      const ch = tex.charAt(cursor);
      if (isWhitespaceChar(ch)) {
        cursor += 1;
      } else if (ch === '%') {
        cursor += 1;
        while (cursor < tex.length && tex.charAt(cursor) !== '\n' && tex.charAt(cursor) !== '\r') {
          cursor += 1;
        }
      } else {
        return cursor;
      }
    }
    return cursor;
  };

  const readEnvironmentName = (start: number): ParsedEnvName | undefined => {
    let cursor = skipIgnorable(start);
    if (cursor >= tex.length || tex.charAt(cursor) !== '{') {
      return undefined;
    }
    cursor += 1;
    const nameStart = cursor;
    while (cursor < tex.length && tex.charAt(cursor) !== '}') {
      if (tex.charAt(cursor) === '{') {
        return undefined;
      }
      cursor += 1;
    }
    if (cursor >= tex.length || cursor === nameStart) {
      return undefined;
    }
    return { name: tex.slice(nameStart, cursor), afterIndex: cursor + 1 };
  };

  while (index < tex.length) {
    const ch = tex.charAt(index);
    if (ch === '%') {
      index = skipIgnorable(index);
    } else if (ch === '{') {
      groupDepth += 1;
      index += 1;
    } else if (ch === '}') {
      if (groupDepth > 0) {
        groupDepth -= 1;
      }
      index += 1;
    } else if (ch === '\\') {
      if (index + 1 < tex.length && tex.charAt(index + 1) === '\\') {
        if (groupDepth === 0 && environments.length === 0) {
          isDisplay = true;
        }
        index += 2;
        continue;
      }
      let commandEnd = index + 1;
      if (commandEnd < tex.length && isLetterChar(tex.charAt(commandEnd))) {
        while (commandEnd < tex.length && isLetterChar(tex.charAt(commandEnd))) {
          commandEnd += 1;
        }
      } else if (commandEnd < tex.length) {
        commandEnd += 1;
      }
      const command = tex.slice(index + 1, commandEnd);
      if (command === 'tag') {
        isDisplay = true;
        hasEquationTag = true;
      }
      if (command === 'begin' || command === 'end') {
        const env = readEnvironmentName(commandEnd);
        if (env !== undefined) {
          if (command === 'begin' && groupDepth === 0 && environments.length === 0 &&
            (env.name === 'align' || env.name === 'align*')) {
            isDisplay = true;
          }
          if (command === 'begin') {
            environments.push(env.name);
          } else if (environments.length > 0 && environments[environments.length - 1] === env.name) {
            environments.pop();
          }
          index = env.afterIndex;
          continue;
        }
      }
      index = commandEnd;
    } else {
      index += 1;
    }
  }
  return { isDisplay: isDisplay, hasEquationTag: hasEquationTag };
}

function extractQueryParam(rawUrl: string, paramName: string): string | undefined {
  const queryStart = rawUrl.indexOf('?');
  if (queryStart < 0) {
    return undefined;
  }
  const hashIndex = rawUrl.indexOf('#', queryStart + 1);
  const query = hashIndex >= 0 ? rawUrl.slice(queryStart + 1, hashIndex) : rawUrl.slice(queryStart + 1);
  const pairs = query.split('&');
  for (let index = 0; index < pairs.length; index += 1) {
    const pair = pairs[index];
    const eqIndex = pair.indexOf('=');
    const rawKey = eqIndex >= 0 ? pair.slice(0, eqIndex) : pair;
    const rawVal = eqIndex >= 0 ? pair.slice(eqIndex + 1) : '';
    try {
      const key = decodeURIComponent(rawKey.replace(/\+/g, ' '));
      if (key === paramName) {
        const value = decodeURIComponent(rawVal.replace(/\+/g, ' '));
        return value.trim().length > 0 ? value : undefined;
      }
    } catch (_error) {
      return undefined;
    }
  }
  return undefined;
}

function extractEquationTexFromImage(img: HtmlElement): string | undefined {
  const url = extractExportImageUrl((attr: string): string => {
    const raw = img.getAttr(attr).trim();
    return raw.startsWith(ZHIHU_EQUATION_URL_PREFIX) ? raw : '';
  });
  if (url === undefined) {
    return undefined;
  }
  return extractQueryParam(url, 'tex');
}

interface ExtractedEquation {
  readonly tex: string;
  readonly isBlock: boolean;
}

function extractEquation(img: HtmlElement): ExtractedEquation | undefined {
  const tex = extractEquationTexFromImage(img);
  if (tex === undefined) {
    return undefined;
  }
  const isBlock = tex.length > OVERLONG_FORMULA_SOURCE_LIMIT ||
    img.getAttr('eeimg') === '2' ||
    analyzeZhihuEquationSemantics(tex).isDisplay;
  return { tex: tex, isBlock: isBlock };
}

function normalizeLinkDestination(href: string): string {
  if (href.indexOf('link.zhihu.com') >= 0) {
    const target = extractQueryParam(href, 'target');
    if (target !== undefined && target.trim().length > 0) {
      return target;
    }
  }
  return href;
}

interface FootnoteEntry {
  readonly index: string;
  readonly text: string;
  readonly url: string;
}

class MarkdownConversionState {
  readonly footnotes: Map<string, FootnoteEntry> = new Map<string, FootnoteEntry>();
  readonly footnoteOrder: Array<string> = [];
  nextAutoFootnoteIndex: number = 1;

  recordFootnote(rawNumero: string, text: string, url: string): string {
    const trimmed = rawNumero.trim();
    const indexKey = trimmed.length > 0 ? trimmed : `${this.nextAutoFootnoteIndex}`;
    this.nextAutoFootnoteIndex += 1;
    if (!this.footnotes.has(indexKey)) {
      this.footnoteOrder.push(indexKey);
    }
    this.footnotes.set(indexKey, { index: indexKey, text: text, url: url });
    return indexKey;
  }
}

interface InlinePiece {
  readonly isMathBlock: boolean;
  readonly text: string;
}

function hasInlineContent(node: HtmlNode): boolean {
  if (node instanceof HtmlTextNode) {
    return node.text.trim().length > 0;
  }
  if (!(node instanceof HtmlElement)) {
    return false;
  }
  if (node.tagName === 'br') {
    return false;
  }
  if (node.tagName === 'img') {
    return extractEquationTexFromImage(node) !== undefined ||
      extractExportImageUrl((attr: string): string => node.getAttr(attr)) !== undefined;
  }
  for (let index = 0; index < node.children.length; index += 1) {
    if (hasInlineContent(node.children[index])) {
      return true;
    }
  }
  return node.textContent().trim().length > 0;
}

function trimInlineBoundary(text: string, hasPrevious: boolean, hasNext: boolean): string {
  if (text.trim().length === 0) {
    return hasPrevious && hasNext ? ' ' : '';
  }
  if (hasPrevious && hasNext) {
    return text;
  }
  if (hasPrevious) {
    return text.replace(/\s+$/, '');
  }
  if (hasNext) {
    return text.replace(/^\s+/, '');
  }
  return text.trim();
}

function isBlockBoundaryElement(element: HtmlElement): boolean {
  const tag = element.tagName;
  if (tag === 'br' || tag === 'h1' || tag === 'h2' || tag === 'h3' ||
    tag === 'h4' || tag === 'h5' || tag === 'h6' || tag === 'p' ||
    tag === 'blockquote' || tag === 'pre' || tag === 'ul' || tag === 'ol' ||
    tag === 'hr' || tag === 'figure' || tag === 'table' || tag === 'div') {
    return true;
  }
  if (tag === 'img') {
    const eq = extractEquation(element);
    return eq !== undefined && eq.isBlock;
  }
  if (tag === 'a') {
    return element.hasClass('video-box');
  }
  return false;
}

function renderInlinePieces(pieces: Array<InlinePiece>): string {
  let out = '';
  for (let index = 0; index < pieces.length; index += 1) {
    out += pieces[index].text;
  }
  return out;
}

function extractInlineChildren(element: HtmlElement, state: MarkdownConversionState): Array<InlinePiece> {
  const result: Array<InlinePiece> = [];
  const children = element.children;
  for (let index = 0; index < children.length; index += 1) {
    const child = children[index];
    if (child instanceof HtmlTextNode && child.text.trim().length === 0) {
      let hasPrev = false;
      for (let prev = 0; prev < index; prev += 1) {
        if (hasInlineContent(children[prev])) {
          hasPrev = true;
          break;
        }
      }
      let hasNext = false;
      for (let next = index + 1; next < children.length; next += 1) {
        if (hasInlineContent(children[next])) {
          hasNext = true;
          break;
        }
      }
      if (hasPrev && hasNext) {
        result.push({ isMathBlock: false, text: ' ' });
      }
      continue;
    }
    const sub = extractInlineNode(child, state);
    for (let s = 0; s < sub.length; s += 1) {
      result.push(sub[s]);
    }
  }
  return result;
}

function extractInlineNode(node: HtmlNode, state: MarkdownConversionState): Array<InlinePiece> {
  if (node instanceof HtmlTextNode) {
    if (node.text.trim().length === 0) {
      return [];
    }
    return [{ isMathBlock: false, text: node.text }];
  }
  if (!(node instanceof HtmlElement)) {
    return [];
  }

  const tag = node.tagName;
  if (tag === 'strong' || tag === 'b') {
    const inner = renderInlinePieces(extractInlineChildren(node, state));
    return inner.length > 0 ? [{ isMathBlock: false, text: `**${inner}**` }] : [];
  }
  if (tag === 'em' || tag === 'i') {
    const inner = renderInlinePieces(extractInlineChildren(node, state));
    return inner.length > 0 ? [{ isMathBlock: false, text: `*${inner}*` }] : [];
  }
  if (tag === 'del' || tag === 's' || tag === 'strike') {
    const inner = renderInlinePieces(extractInlineChildren(node, state));
    return inner.length > 0 ? [{ isMathBlock: false, text: `~~${inner}~~` }] : [];
  }
  if (tag === 'mark' || tag === 'span') {
    return extractInlineChildren(node, state);
  }
  if (tag === 'sub') {
    const inner = renderInlinePieces(extractInlineChildren(node, state));
    return [{ isMathBlock: false, text: `<sub>${inner}</sub>` }];
  }
  if (tag === 'sup') {
    if (node.getAttr('data-draft-type') === 'reference') {
      const idx = state.recordFootnote(
        node.getAttr('data-numero'),
        node.getAttr('data-text'),
        node.getAttr('data-url').trim()
      );
      return [{ isMathBlock: false, text: `[^${idx}]` }];
    }
    const inner = renderInlinePieces(extractInlineChildren(node, state));
    return [{ isMathBlock: false, text: `<sup>${inner}</sup>` }];
  }
  if (tag === 'kbd') {
    return [{ isMathBlock: false, text: `<kbd>${node.textContent()}</kbd>` }];
  }
  if (tag === 'code') {
    return [{ isMathBlock: false, text: `\`${node.textContent()}\`` }];
  }
  if (tag === 'a') {
    const href = normalizeLinkDestination(node.getAttr('href').trim());
    const innerPieces = extractInlineChildren(node, state);
    const label = innerPieces.length > 0
      ? renderInlinePieces(innerPieces)
      : node.textContent();
    const finalLabel = label.trim().length > 0 ? label : href;
    return [{ isMathBlock: false, text: `[${finalLabel}](${href})` }];
  }
  if (tag === 'br') {
    return [{ isMathBlock: false, text: '\n' }];
  }
  if (tag === 'img') {
    const eq = extractEquation(node);
    if (eq !== undefined) {
      if (eq.isBlock) {
        return [{ isMathBlock: true, text: `$$${eq.tex.trim()}$$` }];
      }
      return [{ isMathBlock: false, text: `$${eq.tex.trim()}$` }];
    }
    const url = extractExportImageUrl((attr: string): string => node.getAttr(attr));
    if (url === undefined) {
      return [];
    }
    const alt = node.getAttr('alt').trim();
    return [{ isMathBlock: false, text: `![${alt}](${url})` }];
  }

  const children = extractInlineChildren(node, state);
  if (children.length > 0) {
    return children;
  }
  const fallback = node.textContent();
  return fallback.trim().length > 0 ? [{ isMathBlock: false, text: fallback }] : [];
}

function parseLanguageFromClassNames(classNames: Array<string>): string {
  const prefix = 'language-';
  for (let index = 0; index < classNames.length; index += 1) {
    if (classNames[index].startsWith(prefix)) {
      return classNames[index].slice(prefix.length);
    }
  }
  return '';
}

function renderCodeBlock(element: HtmlElement): string {
  const codeEl = element.findFirst((el: HtmlElement): boolean => el.tagName === 'code');
  let language = codeEl !== undefined ? parseLanguageFromClassNames(codeEl.getClassNames()) : '';
  if (language.length === 0) {
    language = element.getAttr('lang').trim();
  }
  const rawCode = (codeEl !== undefined ? codeEl.textContent() : element.textContent()).replace(/\s+$/, '');
  return `\`\`\`${language}\n${rawCode}\n\`\`\`\n\n`;
}

function renderListBlock(element: HtmlElement, ordered: boolean, state: MarkdownConversionState): string {
  const startRaw = parseInt(element.getAttr('start'), 10);
  const startNumber = Number.isFinite(startRaw) && startRaw > 0 ? startRaw : 1;
  const listItems: Array<Array<string>> = [];

  const childElements = element.childElements();
  for (let index = 0; index < childElements.length; index += 1) {
    const child = childElements[index];
    if (child.tagName === 'li') {
      const blocks = convertNodesToMarkdownBlocks(child.children, state);
      if (blocks.length === 0) {
        const inlineText = renderInlinePieces(extractInlineChildren(child, state));
        listItems.push(inlineText.length > 0 ? [`${inlineText}\n\n`] : []);
      } else {
        listItems.push(blocks);
      }
    } else if (child.tagName === 'ul' || child.tagName === 'ol') {
      const nestedMd = renderListBlock(child, child.tagName === 'ol', state);
      if (listItems.length > 0) {
        listItems[listItems.length - 1].push(nestedMd);
      } else {
        listItems.push([nestedMd]);
      }
    }
  }

  let out = '';
  for (let index = 0; index < listItems.length; index += 1) {
    const prefix = ordered ? `${startNumber + index}. ` : '- ';
    const itemContent = listItems[index].join('').replace(/\s+$/, '');
    const lines = itemContent.split('\n');
    const allBlank = lines.every((line: string): boolean => line.trim().length === 0);
    if (lines.length === 0 || allBlank) {
      out += `${prefix.trimEnd()}\n`;
      continue;
    }
    out += `${prefix}${lines[0]}\n`;
    for (let l = 1; l < lines.length; l += 1) {
      if (lines[l].trim().length === 0) {
        out += '\n';
      } else {
        out += `  ${lines[l]}\n`;
      }
    }
  }
  out += '\n';
  return out;
}

function renderTableBlock(element: HtmlElement, state: MarkdownConversionState): string {
  const allRows: Array<HtmlElement> = [];
  const directChildren = element.childElements();
  let hasSection = false;
  for (let index = 0; index < directChildren.length; index += 1) {
    const child = directChildren[index];
    if (child.tagName === 'thead' || child.tagName === 'tbody' || child.tagName === 'tfoot') {
      hasSection = true;
      const sectionRows = child.childElements();
      for (let r = 0; r < sectionRows.length; r += 1) {
        if (sectionRows[r].tagName === 'tr') {
          allRows.push(sectionRows[r]);
        }
      }
    }
  }
  if (!hasSection) {
    for (let index = 0; index < directChildren.length; index += 1) {
      if (directChildren[index].tagName === 'tr') {
        allRows.push(directChildren[index]);
      }
    }
  }
  if (allRows.length === 0) {
    return '';
  }

  const getCells = (row: HtmlElement): Array<HtmlElement> =>
    row.childElements().filter((el: HtmlElement): boolean => el.tagName === 'th' || el.tagName === 'td');

  const cellText = (cell: HtmlElement): string =>
    renderInlinePieces(extractInlineChildren(cell, state))
      .replace(/[\r\n]+/g, ' ')
      .trim();

  const headerCells = getCells(allRows[0]);
  if (headerCells.length === 0) {
    return '';
  }

  let out = '| ';
  for (let c = 0; c < headerCells.length; c += 1) {
    out += `${cellText(headerCells[c])} | `;
  }
  out += '\n| ';
  for (let c = 0; c < headerCells.length; c += 1) {
    out += '--- | ';
  }
  out += '\n';

  for (let r = 1; r < allRows.length; r += 1) {
    const cells = getCells(allRows[r]);
    if (cells.length === 0) {
      continue;
    }
    out += '| ';
    for (let c = 0; c < cells.length; c += 1) {
      out += `${cellText(cells[c])} | `;
    }
    out += '\n';
  }
  out += '\n';
  return out;
}

function renderVideoBoxLinkBlock(element: HtmlElement): string {
  let href = element.getAttr('href').trim();
  if (href.length === 0) {
    const lensId = element.getAttr('data-lens-id').trim();
    if (/^\d+$/.test(lensId)) {
      href = `https://www.zhihu.com/video/${lensId}`;
    }
  }
  if (href.length === 0) {
    return '';
  }
  return `[视频](${normalizeLinkDestination(href)})\n\n`;
}

function convertElementToMarkdownBlocks(element: HtmlElement, state: MarkdownConversionState): Array<string> {
  const tag = element.tagName;
  if (tag === 'h1' || tag === 'h2' || tag === 'h3' || tag === 'h4' || tag === 'h5' || tag === 'h6') {
    const level = parseInt(tag.charAt(1), 10);
    const text = renderInlinePieces(extractInlineChildren(element, state));
    return [`${'#'.repeat(level)} ${text}\n\n`];
  }

  if (tag === 'p') {
    if (element.children.length === 0) {
      return [];
    }
    const childElements = element.childElements();
    const onlyWhitespaceText = element.children.every((child: HtmlNode): boolean =>
      !(child instanceof HtmlTextNode) || child.text.trim().length === 0);
    if (childElements.length === 1 && onlyWhitespaceText && childElements[0].tagName === 'br') {
      return [];
    }
    const pieces = extractInlineChildren(element, state);
    const blocks: Array<string> = [];
    let currentParagraph = '';
    for (let index = 0; index < pieces.length; index += 1) {
      const piece = pieces[index];
      if (piece.isMathBlock) {
        if (currentParagraph.length > 0) {
          blocks.push(`${currentParagraph}\n\n`);
          currentParagraph = '';
        }
        blocks.push(`${piece.text}\n\n`);
      } else {
        currentParagraph += piece.text;
      }
    }
    if (currentParagraph.length > 0) {
      blocks.push(`${currentParagraph}\n\n`);
    }
    return blocks;
  }

  if (tag === 'blockquote') {
    const inner = convertNodesToMarkdownBlocks(element.children, state).join('').replace(/\s+$/, '');
    const lines = inner.split('\n');
    let out = '';
    for (let index = 0; index < lines.length; index += 1) {
      if (lines[index].trim().length === 0) {
        out += '>\n';
      } else {
        out += `> ${lines[index]}\n`;
      }
    }
    out += '\n';
    return [out];
  }

  if (tag === 'pre') {
    return [renderCodeBlock(element)];
  }
  if (tag === 'ul') {
    return [renderListBlock(element, false, state)];
  }
  if (tag === 'ol') {
    return [renderListBlock(element, true, state)];
  }
  if (tag === 'hr') {
    return ['---\n\n'];
  }

  if (tag === 'img') {
    const eq = extractEquation(element);
    if (eq !== undefined) {
      return eq.isBlock ? [`$$${eq.tex.trim()}$$\n\n`] : [`$${eq.tex.trim()}$\n\n`];
    }
    const url = extractExportImageUrl((attr: string): string => element.getAttr(attr));
    if (url === undefined) {
      return [];
    }
    const caption = element.getAttr('data-caption').trim().length > 0
      ? element.getAttr('data-caption').trim()
      : element.getAttr('alt').trim();
    return [`![${caption}](${url})\n\n`];
  }

  if (tag === 'figure') {
    const img = element.findFirst((el: HtmlElement): boolean => el.tagName === 'img');
    if (img !== undefined) {
      const src = extractExportImageUrl((attr: string): string => img.getAttr(attr));
      if (src !== undefined) {
        const figcaption = element.findFirst((el: HtmlElement): boolean => el.tagName === 'figcaption');
        const caption = figcaption !== undefined ? figcaption.textContent().trim() : '';
        return [`![${caption}](${src})\n\n`];
      }
    }
    if (element.getClassNames().some((cls: string): boolean => cls.indexOf('highlight') >= 0)) {
      return [renderCodeBlock(element)];
    }
    const inlines = renderInlinePieces(extractInlineChildren(element, state));
    return inlines.trim().length > 0 ? [`${inlines}\n\n`] : [];
  }

  if (tag === 'table') {
    const tableMd = renderTableBlock(element, state);
    return tableMd.length > 0 ? [tableMd] : [];
  }

  if (tag === 'div') {
    return convertNodesToMarkdownBlocks(element.children, state);
  }

  if (tag === 'a' && element.hasClass('video-box')) {
    const linkMd = renderVideoBoxLinkBlock(element);
    return linkMd.length > 0 ? [linkMd] : [];
  }

  return [];
}

function convertNodesToMarkdownBlocks(nodes: Array<HtmlNode>, state: MarkdownConversionState): Array<string> {
  const blocks: Array<string> = [];
  const hasNextInline: Array<boolean> = [];
  for (let i = 0; i <= nodes.length; i += 1) {
    hasNextInline.push(false);
  }
  for (let index = nodes.length - 1; index >= 0; index -= 1) {
    const node = nodes[index];
    if (node instanceof HtmlElement && isBlockBoundaryElement(node)) {
      hasNextInline[index] = false;
    } else if (hasInlineContent(node)) {
      hasNextInline[index] = true;
    } else {
      hasNextInline[index] = hasNextInline[index + 1];
    }
  }

  let currentParagraph = '';
  const flushParagraph = (): void => {
    if (currentParagraph.length > 0) {
      blocks.push(`${currentParagraph}\n\n`);
      currentParagraph = '';
    }
  };

  for (let index = 0; index < nodes.length; index += 1) {
    const node = nodes[index];
    if (node instanceof HtmlTextNode) {
      const text = trimInlineBoundary(node.text, currentParagraph.length > 0, hasNextInline[index + 1]);
      if (text.length > 0) {
        currentParagraph += text;
      }
      continue;
    }
    if (!(node instanceof HtmlElement)) {
      continue;
    }
    if (node.tagName === 'img') {
      const eq = extractEquation(node);
      if (eq !== undefined) {
        if (eq.isBlock) {
          flushParagraph();
          blocks.push(`$$${eq.tex.trim()}$$\n\n`);
        } else {
          currentParagraph += `$${eq.tex.trim()}$`;
        }
        continue;
      }
    }
    const blockResults = convertElementToMarkdownBlocks(node, state);
    if (blockResults.length > 0) {
      flushParagraph();
      for (let b = 0; b < blockResults.length; b += 1) {
        blocks.push(blockResults[b]);
      }
      continue;
    }
    if (node.tagName === 'br') {
      flushParagraph();
      continue;
    }
    const inlinePieces = extractInlineNode(node, state);
    for (let p = 0; p < inlinePieces.length; p += 1) {
      const piece = inlinePieces[p];
      if (piece.isMathBlock) {
        flushParagraph();
        blocks.push(`${piece.text}\n\n`);
      } else {
        currentParagraph += piece.text;
      }
    }
  }

  flushParagraph();
  return blocks;
}

export function zhihuHtmlToMarkdown(html: string): string {
  if (html.trim().length === 0) {
    return '';
  }
  const root = parseHtmlFragment(html);
  const state = new MarkdownConversionState();
  const blocks = convertNodesToMarkdownBlocks(root.children, state);
  for (let index = 0; index < state.footnoteOrder.length; index += 1) {
    const key = state.footnoteOrder[index];
    const entry = state.footnotes.get(key);
    if (entry !== undefined) {
      let body = entry.text;
      if (entry.url.length > 0) {
        body += `[${entry.url}](${entry.url})`;
      }
      blocks.push(`[^${entry.index}]: ${body.trim()}\n\n`);
    }
  }
  return blocks.join('').trim();
}

export function buildArticleExportMarkdown(source: ArticleExportSource): string {
  const parts: Array<string> = [];
  parts.push(`# ${source.title}\n\n`);
  const authorName = source.authorName.trim().length > 0 ? source.authorName : '匿名作者';
  parts.push(`**作者**: ${authorName}\n\n`);
  if (source.authorBio.trim().length > 0) {
    parts.push(`**简介**: ${source.authorBio}\n\n`);
  }
  parts.push('---\n\n');
  parts.push(zhihuHtmlToMarkdown(source.contentHtml));
  return parts.join('');
}
