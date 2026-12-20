import {
  normalizeReadingPreferences,
  ReadingPreferences,
  ReadingPublishedTimeMode,
  ReadingRelativeTimePrecision,
  ReadingTemplateField
} from 'data';
import { ReadingContentKind } from './ReadingQueue';

/**
 * 朗读模板：按用户选择的字段与顺序拼出每条内容的朗读文本（对齐上游 ReadingSpeechText.kt 的
 * buildReadingSpeechText / buildReadingTemplatePreview）。纯函数，便于单测。
 */

export interface ReadingComment {
  author: string;
  body: string;
}

/** 一条内容解析后的可朗读信息；缺少的字段（如想法没有标题）留空或置 -1，朗读时跳过。 */
export interface ReadingSpeechSource {
  kind: ReadingContentKind;
  /** 朗读用标题：回答为问题标题，想法为空串。 */
  title: string;
  author: string;
  body: string;
  /** 发布时间（Unix 秒），未知为 0。 */
  publishedAt: number;
  /** 最后编辑时间（Unix 秒），未知为 0。 */
  updatedAt: number;
  /** 赞同／点赞数，未知为 -1。 */
  voteUpCount: number;
  comments: Array<ReadingComment>;
}

const TERMINAL_MARKS: string = '。！？!?…．.；;';

/** 包一句话：内容已以句末标点结尾时不再追加句号，避免“为什么？。”。 */
function sentence(prefix: string, value: string): string {
  const trimmed = value.trim();
  const last = trimmed.charAt(trimmed.length - 1);
  return TERMINAL_MARKS.includes(last) ? `${prefix}${trimmed}` : `${prefix}${trimmed}。`;
}

function introduce(kind: ReadingContentKind): string {
  switch (kind) {
    case ReadingContentKind.ANSWER:
      return '这是一条回答。';
    case ReadingContentKind.ARTICLE:
      return '这是一篇专栏文章。';
    case ReadingContentKind.PIN:
      return '这是一条想法。';
    case ReadingContentKind.QUESTION:
      return '这是一个问题。';
    default:
      return '';
  }
}

export function formatReadingDateTime(seconds: number): string {
  const date = new Date(seconds * 1000);
  return `${date.getFullYear()}年${date.getMonth() + 1}月${date.getDate()}日 ${date.getHours()}点${date.getMinutes()}分`;
}

export function formatReadingRelativeTime(updatedAt: number, nowSeconds: number,
  precision: ReadingRelativeTimePrecision): string {
  const difference = Math.max(0, Math.floor(nowSeconds - updatedAt));
  if (difference === 0) {
    return '刚刚';
  }
  let remaining = difference;
  const days = Math.floor(remaining / 86400);
  remaining %= 86400;
  const hours = Math.floor(remaining / 3600);
  remaining %= 3600;
  const minutes = Math.floor(remaining / 60);
  const seconds = remaining % 60;
  const parts: Array<string> = [];
  if (days > 0) {
    parts.push(`${days}天`);
  }
  if (precision !== ReadingRelativeTimePrecision.DAY && hours > 0) {
    parts.push(`${hours}小时`);
  }
  if (precision === ReadingRelativeTimePrecision.SECOND) {
    if (minutes > 0) {
      parts.push(`${minutes}分钟`);
    }
    if (seconds > 0) {
      parts.push(`${seconds}秒`);
    }
  }
  if (parts.length === 0) {
    return precision === ReadingRelativeTimePrecision.HOUR ? '不到1小时前' :
      (precision === ReadingRelativeTimePrecision.DAY ? '不到1天前' : '刚刚');
  }
  return `${parts.join('')}前`;
}

function commentsText(comments: Array<ReadingComment>, readAuthor: boolean): string {
  const lines: Array<string> = [];
  comments.forEach((comment: ReadingComment, index: number): void => {
    const body = comment.body.trim();
    if (body.length === 0) {
      return;
    }
    const author = comment.author.trim();
    const authorPart = readAuthor && author.length > 0 ? `评论作者：${author}。` : '';
    lines.push(`第${index + 1}条评论。${authorPart}${body}`);
  });
  return lines.join('\n');
}

function fieldText(field: ReadingTemplateField, source: ReadingSpeechSource, preferences: ReadingPreferences,
  nowSeconds: number): string {
  switch (field) {
    case ReadingTemplateField.CONTENT_TYPE:
      return introduce(source.kind);
    case ReadingTemplateField.TITLE:
      return source.title.trim().length > 0 ? sentence('标题：', source.title) : '';
    case ReadingTemplateField.AUTHOR:
      return source.author.trim().length > 0 ? sentence('作者：', source.author) : '';
    case ReadingTemplateField.BODY:
      return source.body.trim();
    case ReadingTemplateField.PUBLISHED_AT:
      if (preferences.publishedTimeMode === ReadingPublishedTimeMode.RELATIVE) {
        const edited = source.updatedAt > 0 ? source.updatedAt : source.publishedAt;
        return edited > 0 ?
          `最后编辑于${formatReadingRelativeTime(edited, nowSeconds, preferences.relativeTimePrecision)}。` : '';
      }
      return source.publishedAt > 0 ? `发布时间：${formatReadingDateTime(source.publishedAt)}。` : '';
    case ReadingTemplateField.VOTE_UP_COUNT:
      return source.voteUpCount >= 0 ? `点赞数：${source.voteUpCount}。` : '';
    case ReadingTemplateField.COMMENTS:
      return preferences.commentCount > 0 ?
        commentsText(source.comments.slice(0, preferences.commentCount), preferences.readCommentAuthor) : '';
    default:
      return '';
  }
}

/** 按模板生成一条内容的朗读文本：启用字段按顺序各占一行，缺失字段跳过。 */
export function buildReadingSpeechText(source: ReadingSpeechSource, preferences: ReadingPreferences,
  nowSeconds: number = Date.now() / 1000): string {
  const normalized = normalizeReadingPreferences(preferences);
  const lines: Array<string> = [];
  normalized.fieldOrder.forEach((field: ReadingTemplateField): void => {
    if (!normalized.enabledFields.includes(field)) {
      return;
    }
    const text = fieldText(field, source, normalized, nowSeconds);
    if (text.length > 0) {
      lines.push(text);
    }
  });
  return lines.join('\n').trim();
}

export function readingFieldLabel(field: ReadingTemplateField): string {
  switch (field) {
    case ReadingTemplateField.CONTENT_TYPE:
      return '内容类型';
    case ReadingTemplateField.TITLE:
      return '标题';
    case ReadingTemplateField.AUTHOR:
      return '作者';
    case ReadingTemplateField.BODY:
      return '正文';
    case ReadingTemplateField.PUBLISHED_AT:
      return '发布时间';
    case ReadingTemplateField.VOTE_UP_COUNT:
      return '点赞数';
    case ReadingTemplateField.COMMENTS:
      return '评论区';
    default:
      return '';
  }
}

export function readingFieldHint(field: ReadingTemplateField): string {
  switch (field) {
    case ReadingTemplateField.CONTENT_TYPE:
      return '例如“这是一条回答”';
    case ReadingTemplateField.TITLE:
      return '回答的问题标题或专栏文章标题';
    case ReadingTemplateField.AUTHOR:
      return '内容作者名称';
    case ReadingTemplateField.BODY:
      return '内容的主要文字';
    case ReadingTemplateField.PUBLISHED_AT:
      return '发布时间，或距最后编辑多久';
    case ReadingTemplateField.VOTE_UP_COUNT:
      return '当前赞同或点赞数量';
    case ReadingTemplateField.COMMENTS:
      return '按所选排序朗读前 N 条评论';
    default:
      return '';
  }
}

function precisionLabel(precision: ReadingRelativeTimePrecision): string {
  return precision === ReadingRelativeTimePrecision.DAY ? '天' :
    (precision === ReadingRelativeTimePrecision.HOUR ? '时' : '秒');
}

/** 设置页预览：用占位符展示当前模板会读出的内容与顺序。 */
export function buildReadingTemplatePreview(preferences: ReadingPreferences): string {
  const normalized = normalizeReadingPreferences(preferences);
  const lines: Array<string> = [];
  normalized.fieldOrder.forEach((field: ReadingTemplateField): void => {
    if (!normalized.enabledFields.includes(field)) {
      return;
    }
    switch (field) {
      case ReadingTemplateField.CONTENT_TYPE:
        lines.push('{内容类型}');
        break;
      case ReadingTemplateField.TITLE:
        lines.push('标题：{标题}。');
        break;
      case ReadingTemplateField.AUTHOR:
        lines.push('作者：{作者}。');
        break;
      case ReadingTemplateField.BODY:
        lines.push('{正文}');
        break;
      case ReadingTemplateField.PUBLISHED_AT:
        lines.push(normalized.publishedTimeMode === ReadingPublishedTimeMode.RELATIVE ?
          `最后编辑于{距最后编辑时间，精确到${precisionLabel(normalized.relativeTimePrecision)}}。` :
          '发布时间：{绝对时间}。');
        break;
      case ReadingTemplateField.VOTE_UP_COUNT:
        lines.push('点赞数：{点赞数}。');
        break;
      case ReadingTemplateField.COMMENTS:
        if (normalized.commentCount > 0) {
          const author = normalized.readCommentAuthor ? '评论作者：{评论作者}。' : '';
          lines.push(`第{评论序号（1-${normalized.commentCount}）}条评论。${author}{评论正文}`);
        }
        break;
      default:
        break;
    }
  });
  return lines.join('\n');
}
