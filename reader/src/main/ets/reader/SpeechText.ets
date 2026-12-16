import { ReaderBlock, ReaderBlockKind, ReaderInlineKind, ReaderInlineRun } from './ReaderDocument';

/**
 * 朗读文本纯函数：由 Reader AST 抽取可读文本、渲染切篇过渡语（分句与合成交给系统朗读控件）。
 * 对齐上游 shared-reading 的 ReadingSpeechText.kt；不依赖平台能力，便于单测。
 */

const SENTENCE_CLOSINGS: Set<string> = new Set<string>([
  '”', '’', '"', '\'', '）', ')', '】', ']', '》', '〉', '」', '』'
]);
const TERMINAL_PUNCTUATION: Set<string> = new Set<string>([
  '。', '！', '？', '!', '?', '…', '.', '；', ';', '：', ':', '，', ','
]);

function collapseWhitespace(value: string): string {
  return value.replace(/[ \t\r\f\v 　]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim();
}

/** 行末补句号：标题、列表项常无标点，补齐后引擎在行间停顿。 */
function withTerminalPunctuation(line: string): string {
  if (line.length === 0) {
    return line;
  }
  let index = line.length - 1;
  while (index > 0 && SENTENCE_CLOSINGS.has(line.charAt(index))) {
    index--;
  }
  return TERMINAL_PUNCTUATION.has(line.charAt(index)) ? line : `${line}。`;
}

/**
 * 单个正文块的朗读文本：只读标题、段落、列表项；图片、公式、视频、链接卡片、分隔线、
 * 文末参考条目一律跳过（不朗读 URL 或 TeX）。含内联公式的段落只拼接其中的文字 run。
 */
export function speechBlockText(block: ReaderBlock): string {
  if (block.kind !== ReaderBlockKind.HEADING && block.kind !== ReaderBlockKind.PARAGRAPH &&
    block.kind !== ReaderBlockKind.LIST_ITEM) {
    return '';
  }
  const hasFormula = block.inlineRuns.some((run: ReaderInlineRun): boolean => run.kind === ReaderInlineKind.FORMULA);
  if (!hasFormula) {
    return collapseWhitespace(block.text);
  }
  const parts: Array<string> = [];
  block.inlineRuns.forEach((run: ReaderInlineRun): void => {
    if (run.kind === ReaderInlineKind.TEXT) {
      parts.push(run.text);
    }
  });
  return collapseWhitespace(parts.join(''));
}

/** 正文块序列转朗读文本：一块一行，行末补齐标点。 */
export function speechTextFromBlocks(blocks: Array<ReaderBlock>): string {
  const lines: Array<string> = [];
  blocks.forEach((block: ReaderBlock): void => {
    const text = speechBlockText(block);
    if (text.length > 0) {
      lines.push(withTerminalPunctuation(text));
    }
  });
  return lines.join('\n');
}

/** 过渡语中可替换的条目信息。 */
export interface SpeechTransitionItem {
  /** 下一条在队列中的下标（0 起）。 */
  index: number;
  total: number;
  contentTypeLabel: string;
  title: string;
  author: string;
}

/**
 * 渲染切篇过渡语：替换 {index}（1 起）、{total}、{contentType}、{title}、{author}；
 * 作者为空时连同前缀“作者”一并去掉，避免读出“作者：”空字段。
 */
export function renderSpeechTransition(template: string, item: SpeechTransitionItem): string {
  const author = item.author.trim();
  let normalized = template;
  if (author.length === 0) {
    normalized = normalized.replace(/(?:[，,]\s*)?(?:作者|author)\s*[：:]?\s*\{author\}/gi, '');
  }
  return normalized
    .split('{index}').join(`${item.index + 1}`)
    .split('{total}').join(`${item.total}`)
    .split('{contentType}').join(item.contentTypeLabel)
    .split('{title}').join(item.title.trim())
    .split('{author}').join(author)
    .split('，。').join('。')
    .split(',。').join('。')
    .trim();
}
