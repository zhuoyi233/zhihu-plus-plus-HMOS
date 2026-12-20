import { describe, expect, it } from '@ohos/hypium';
import {
  parseZhihuHtml,
  renderSpeechTransition,
  speechTextFromBlocks
} from 'reader';
import {
  CommentSortOrder,
  DEFAULT_READING_TRANSITION_TEXT,
  decodeReadingFields,
  defaultReadingPreferences,
  encodeReadingFields,
  normalizeReadingPreferences,
  ReadingPreferences,
  ReadingPublishedTimeMode,
  ReadingRelativeTimePrecision,
  readingShouldLoadComments,
  ReadingTemplateField
} from 'data';
import { ReadingContentKind } from '../main/ets/pages/ReadingQueue';
import {
  buildReadingSpeechText,
  buildReadingTemplatePreview,
  formatReadingRelativeTime,
  ReadingSpeechSource
} from '../main/ets/pages/ReadingSpeechTemplate';

function preferencesWith(fields: Array<ReadingTemplateField>): ReadingPreferences {
  const value = defaultReadingPreferences();
  value.enabledFields = fields;
  return value;
}

function answerSource(): ReadingSpeechSource {
  return {
    kind: ReadingContentKind.ANSWER,
    title: '为什么天空是蓝的？',
    author: '张三',
    body: '因为瑞利散射。',
    publishedAt: 0,
    updatedAt: 1000,
    voteUpCount: 42,
    comments: [{ author: '李四', body: '说得好。' }, { author: '', body: '同意' },
      { author: '王五', body: '第三条' }]
  };
}

export default function speechTextTest(): void {
  describe('speechTextTest', () => {
    it('readsOnlyTextBlocksAndSkipsMediaAndFormulas', 0, () => {
      const blocks = parseZhihuHtml('<h2>小标题</h2><p>第一段。</p>' +
        '<figure><img src="https://pic1.zhimg.com/a.jpg" alt="图片说明"/></figure>' +
        '<ul><li>列表项</li></ul><hr/>');
      const text = speechTextFromBlocks(blocks);
      expect(text).assertEqual('小标题。\n第一段。\n列表项。');
      expect(text.includes('图片说明')).assertFalse();
      expect(text.includes('zhimg')).assertFalse();
    });

    it('keepsOnlyTextRunsOfParagraphsWithInlineFormulas', 0, () => {
      const blocks = parseZhihuHtml('<p>面积为<img src="https://www.zhihu.com/equation?tex=x%5E2" ' +
        'alt="x^2" eeimg="1"/>平方米</p>');
      const text = speechTextFromBlocks(blocks);
      expect(text.includes('x^2')).assertFalse();
      expect(text.includes('面积为')).assertTrue();
      expect(text.includes('平方米')).assertTrue();
    });

    it('rendersTransitionPlaceholders', 0, () => {
      const text = renderSpeechTransition(DEFAULT_READING_TRANSITION_TEXT, {
        index: 1, total: 5, contentTypeLabel: '回答', title: '标题', author: '张三'
      });
      expect(text).assertEqual('本条内容朗读完毕，接下来朗读第 2 条，共 5 条：回答。');
      const custom = renderSpeechTransition('下一条：{title}，作者：{author}。', {
        index: 0, total: 1, contentTypeLabel: '文章', title: '标题', author: ''
      });
      expect(custom).assertEqual('下一条：标题。');
    });

    it('normalizesReadingPreferences', 0, () => {
      const value = defaultReadingPreferences();
      value.queueLimit = 500;
      value.transitionText = '  过渡\u0001语  ';
      value.commentCount = 99;
      value.fieldOrder = [ReadingTemplateField.BODY, ReadingTemplateField.BODY];
      const normalized = normalizeReadingPreferences(value);
      expect(normalized.queueLimit).assertEqual(100);
      expect(normalized.transitionText).assertEqual('过渡语');
      expect(normalized.commentCount).assertEqual(50);
      expect(normalized.fieldOrder.length).assertEqual(7);
      expect(normalized.fieldOrder[0]).assertEqual(ReadingTemplateField.BODY);
      value.queueLimit = Number.NaN;
      expect(normalizeReadingPreferences(value).queueLimit).assertEqual(5);
      expect(normalizeReadingPreferences(preferencesWith([])).enabledFields.join()).assertEqual('body');
      const commentsOnly = preferencesWith([ReadingTemplateField.COMMENTS]);
      commentsOnly.commentCount = 0;
      expect(normalizeReadingPreferences(commentsOnly).enabledFields.join()).assertEqual('body');
      expect(readingShouldLoadComments(defaultReadingPreferences())).assertFalse();
      expect(decodeReadingFields(encodeReadingFields([ReadingTemplateField.AUTHOR, ReadingTemplateField.COMMENTS]) +
        ',unknown').join()).assertEqual('author,comments');
    });

    it('buildsSpeechTextInTemplateOrderAndSkipsMissingFields', 0, () => {
      const defaults = buildReadingSpeechText(answerSource(), defaultReadingPreferences(), 2000);
      expect(defaults).assertEqual('这是一条回答。\n标题：为什么天空是蓝的？\n作者：张三。\n因为瑞利散射。');
      const custom = preferencesWith([ReadingTemplateField.BODY, ReadingTemplateField.VOTE_UP_COUNT,
        ReadingTemplateField.PUBLISHED_AT, ReadingTemplateField.COMMENTS]);
      custom.fieldOrder = [ReadingTemplateField.VOTE_UP_COUNT, ReadingTemplateField.BODY,
        ReadingTemplateField.PUBLISHED_AT, ReadingTemplateField.COMMENTS];
      custom.commentCount = 2;
      // 绝对时间缺失（publishedAt 为 0）时整行跳过。
      expect(buildReadingSpeechText(answerSource(), custom, 2000)).assertEqual(
        '点赞数：42。\n因为瑞利散射。\n第1条评论。评论作者：李四。说得好。\n第2条评论。同意');
      custom.readCommentAuthor = false;
      custom.commentOrder = CommentSortOrder.TIME;
      custom.publishedTimeMode = ReadingPublishedTimeMode.RELATIVE;
      expect(buildReadingSpeechText(answerSource(), custom, 1000 + 3 * 86400 + 5 * 3600 + 61).includes(
        '最后编辑于3天5小时1分钟1秒前。')).assertTrue();
      expect(buildReadingSpeechText(answerSource(), custom, 2000).includes('评论作者')).assertFalse();
    });

    it('skipsTitleForPinsAndFormatsRelativeTime', 0, () => {
      const pin = answerSource();
      pin.kind = ReadingContentKind.PIN;
      pin.title = '';
      expect(buildReadingSpeechText(pin, defaultReadingPreferences(), 2000))
        .assertEqual('这是一条想法。\n作者：张三。\n因为瑞利散射。');
      expect(formatReadingRelativeTime(100, 100, ReadingRelativeTimePrecision.SECOND)).assertEqual('刚刚');
      expect(formatReadingRelativeTime(0, 1800, ReadingRelativeTimePrecision.HOUR)).assertEqual('不到1小时前');
      expect(formatReadingRelativeTime(0, 2 * 86400 + 7200, ReadingRelativeTimePrecision.DAY)).assertEqual('2天前');
    });

    it('previewsTheTemplate', 0, () => {
      const value = preferencesWith([ReadingTemplateField.TITLE, ReadingTemplateField.COMMENTS]);
      expect(buildReadingTemplatePreview(value)).assertEqual(
        '标题：{标题}。\n第{评论序号（1-3）}条评论。评论作者：{评论作者}。{评论正文}');
    });
  });
}
