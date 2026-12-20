import { CommentSortOrder } from '../domain/CommentModels';

/**
 * 连续朗读偏好：队列长度、切篇过渡语与朗读模板（对齐上游 shared-reading 的 ReadingPreferences）。
 * 模板决定每条内容朗读哪些字段、按什么顺序；系统朗读控件只负责把生成的文本读出来。
 */

/** 可朗读字段；枚举值即存储值，顺序即默认顺序。 */
export enum ReadingTemplateField {
  CONTENT_TYPE = 'contentType',
  TITLE = 'title',
  AUTHOR = 'author',
  BODY = 'body',
  PUBLISHED_AT = 'publishedAt',
  VOTE_UP_COUNT = 'voteUpCount',
  COMMENTS = 'comments'
}

/** 发布时间读法：绝对时间读发布时刻，相对时间读距最后编辑多久。 */
export enum ReadingPublishedTimeMode {
  ABSOLUTE = 'absolute',
  RELATIVE = 'relative'
}

export enum ReadingRelativeTimePrecision {
  SECOND = 'second',
  HOUR = 'hour',
  DAY = 'day'
}

export interface ReadingPreferences {
  queueLimit: number;
  transitionText: string;
  /** 全部字段的朗读顺序（含未启用字段，便于开关后保持原位）。 */
  fieldOrder: Array<ReadingTemplateField>;
  enabledFields: Array<ReadingTemplateField>;
  publishedTimeMode: ReadingPublishedTimeMode;
  relativeTimePrecision: ReadingRelativeTimePrecision;
  /** 朗读前 N 条评论（0–50）。 */
  commentCount: number;
  commentOrder: CommentSortOrder;
  readCommentAuthor: boolean;
}

export const ALL_READING_TEMPLATE_FIELDS: Array<ReadingTemplateField> = [
  ReadingTemplateField.CONTENT_TYPE,
  ReadingTemplateField.TITLE,
  ReadingTemplateField.AUTHOR,
  ReadingTemplateField.BODY,
  ReadingTemplateField.PUBLISHED_AT,
  ReadingTemplateField.VOTE_UP_COUNT,
  ReadingTemplateField.COMMENTS
];

export const DEFAULT_READING_QUEUE_LIMIT: number = 5;
export const MIN_READING_QUEUE_LIMIT: number = 1;
export const MAX_READING_QUEUE_LIMIT: number = 100;
export const MAX_READING_TRANSITION_LENGTH: number = 200;
export const DEFAULT_READING_COMMENT_COUNT: number = 3;
export const MAX_READING_COMMENT_COUNT: number = 50;
export const DEFAULT_READING_TRANSITION_TEXT: string =
  '本条内容朗读完毕，接下来朗读第 {index} 条，共 {total} 条：{contentType}。';

export function defaultReadingPreferences(): ReadingPreferences {
  return {
    queueLimit: DEFAULT_READING_QUEUE_LIMIT,
    transitionText: DEFAULT_READING_TRANSITION_TEXT,
    fieldOrder: ALL_READING_TEMPLATE_FIELDS.slice(),
    enabledFields: [ReadingTemplateField.CONTENT_TYPE, ReadingTemplateField.TITLE, ReadingTemplateField.AUTHOR,
      ReadingTemplateField.BODY],
    publishedTimeMode: ReadingPublishedTimeMode.ABSOLUTE,
    relativeTimePrecision: ReadingRelativeTimePrecision.SECOND,
    commentCount: DEFAULT_READING_COMMENT_COUNT,
    commentOrder: CommentSortOrder.SCORE,
    readCommentAuthor: true
  };
}

export function normalizeReadingQueueLimit(value: number): number {
  if (!Number.isFinite(value)) {
    return DEFAULT_READING_QUEUE_LIMIT;
  }
  return Math.min(MAX_READING_QUEUE_LIMIT, Math.max(MIN_READING_QUEUE_LIMIT, Math.round(value)));
}

/** 过渡语去掉控制字符并限长；空串表示用户关闭过渡语，予以保留。 */
export function normalizeReadingTransitionText(value: string): string {
  return value.replace(/[\u0000-\u0008\u000B-\u001F\u007F]/g, '').trim().slice(0, MAX_READING_TRANSITION_LENGTH);
}

export function readingTemplateFieldOf(value: string): ReadingTemplateField | undefined {
  return ALL_READING_TEMPLATE_FIELDS.find((field: ReadingTemplateField): boolean => field === value);
}

function normalizeCommentCount(value: number): number {
  if (!Number.isFinite(value)) {
    return DEFAULT_READING_COMMENT_COUNT;
  }
  return Math.min(MAX_READING_COMMENT_COUNT, Math.max(0, Math.round(value)));
}

function normalizeFieldOrder(order: Array<ReadingTemplateField>): Array<ReadingTemplateField> {
  const result: Array<ReadingTemplateField> = [];
  order.concat(ALL_READING_TEMPLATE_FIELDS).forEach((value: ReadingTemplateField): void => {
    const field = readingTemplateFieldOf(value);
    if (field !== undefined && !result.includes(field)) {
      result.push(field);
    }
  });
  return result;
}

export function normalizeReadingPreferences(value: ReadingPreferences): ReadingPreferences {
  const commentCount = normalizeCommentCount(value.commentCount);
  const fieldOrder = normalizeFieldOrder(value.fieldOrder);
  let enabled = fieldOrder.filter((field: ReadingTemplateField): boolean => value.enabledFields.includes(field));
  // 至少读点什么：全关、或只开了评论却不读评论时退回只读正文。
  if (enabled.length === 0 ||
    (enabled.length === 1 && enabled[0] === ReadingTemplateField.COMMENTS && commentCount === 0)) {
    enabled = [ReadingTemplateField.BODY];
  }
  return {
    queueLimit: normalizeReadingQueueLimit(value.queueLimit),
    transitionText: normalizeReadingTransitionText(value.transitionText),
    fieldOrder: fieldOrder,
    enabledFields: enabled,
    publishedTimeMode: value.publishedTimeMode === ReadingPublishedTimeMode.RELATIVE ?
      ReadingPublishedTimeMode.RELATIVE : ReadingPublishedTimeMode.ABSOLUTE,
    relativeTimePrecision: value.relativeTimePrecision === ReadingRelativeTimePrecision.HOUR ||
      value.relativeTimePrecision === ReadingRelativeTimePrecision.DAY ? value.relativeTimePrecision :
      ReadingRelativeTimePrecision.SECOND,
    commentCount: commentCount,
    commentOrder: value.commentOrder === CommentSortOrder.TIME ? CommentSortOrder.TIME : CommentSortOrder.SCORE,
    readCommentAuthor: value.readCommentAuthor
  };
}

export function readingFieldEnabled(preferences: ReadingPreferences, field: ReadingTemplateField): boolean {
  return preferences.enabledFields.includes(field);
}

/** 只有启用评论字段且条数大于 0 时才请求评论。 */
export function readingShouldLoadComments(preferences: ReadingPreferences): boolean {
  return readingFieldEnabled(preferences, ReadingTemplateField.COMMENTS) && preferences.commentCount > 0;
}

/** 字段列表的存储形式：逗号分隔的枚举值（未知值在规范化时丢弃）。 */
export function encodeReadingFields(fields: Array<ReadingTemplateField>): string {
  return fields.join(',');
}

export function decodeReadingFields(value: string): Array<ReadingTemplateField> {
  const result: Array<ReadingTemplateField> = [];
  value.split(',').forEach((part: string): void => {
    const field = readingTemplateFieldOf(part.trim());
    if (field !== undefined) {
      result.push(field);
    }
  });
  return result;
}
