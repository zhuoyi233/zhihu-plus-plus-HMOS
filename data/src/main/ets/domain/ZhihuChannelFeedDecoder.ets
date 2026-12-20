import {
  ChannelContentItem,
  ChannelDailyStoryItem,
  ChannelFeedItem,
  ChannelFeedItemKind,
  ChannelFeedPage,
  DailyStorySummary,
  isDailyFeedDateCursor,
  RecentFollowingUser
} from './ChannelFeedModels';
import { FeedItem, FeedPage, FeedTargetKind, FeedTargetSummary, PageCursor, UserProfile } from './DomainModels';
import {
  JsonArrayValue,
  jsonBoolean,
  JsonBooleanValue,
  jsonIntegerLiteral,
  jsonNumber,
  JsonNumberValue,
  jsonObject,
  JsonObjectValue,
  jsonString,
  JsonStringValue,
  JsonValue,
  parseStrictJson,
  StrictJsonError
} from 'core';
import {
  decodeFeedPage,
  DomainDecodeError,
  DomainDecodeFailureKind,
  FeedDecodeOptions
} from './ZhihuDomainDecoder';
import { htmlExcerptToText } from './HtmlExcerpt';

function root(json: string, label: string): JsonObjectValue {
  try {
    const value = parseStrictJson(json);
    if (value instanceof JsonObjectValue) {
      return value;
    }
  } catch (error) {
    if (error instanceof StrictJsonError) {
      throw new DomainDecodeError(DomainDecodeFailureKind.INVALID_JSON, `${label} 响应不是有效 JSON`);
    }
  }
  throw invalid(`${label} 响应结构无效`);
}

function requiredArray(object: JsonObjectValue, name: string, field: string): JsonArrayValue {
  const value = object.get(name);
  if (value instanceof JsonArrayValue) {
    return value;
  }
  throw invalid(`${field} 不能为空`);
}

function wireId(value: JsonValue | undefined, field: string): string {
  if (value instanceof JsonStringValue && /^\d{1,30}$/.test(value.value)) {
    return value.value;
  }
  const integerLiteral = jsonIntegerLiteral(value);
  if (integerLiteral !== undefined && /^[1-9][0-9]{0,29}$/.test(integerLiteral)) {
    return integerLiteral;
  }
  throw invalid(`${field} 缺少有效 ID`);
}

function requiredText(value: JsonValue | undefined, field: string): string {
  const text = jsonString(value);
  if (text !== undefined && text.trim().length > 0) {
    return text;
  }
  throw invalid(`${field} 不能为空`);
}

function optionalText(value: JsonValue | undefined, field: string): string {
  if (value === undefined) {
    return '';
  }
  const text = jsonString(value);
  if (text === undefined) {
    throw invalid(`${field} 类型无效`);
  }
  return text;
}

function topicIds(target: JsonObjectValue | undefined): Array<string> {
  if (target === undefined) {
    return [];
  }
  let value = target.get('bound_topic_ids');
  const question = jsonObject(target.get('question'));
  if (value === undefined && question !== undefined) {
    value = question.get('bound_topic_ids');
  }
  if (value === undefined) {
    return [];
  }
  if (!(value instanceof JsonArrayValue)) {
    throw invalid('feed.target.bound_topic_ids 类型无效');
  }
  const result: Array<string> = [];
  value.items.forEach((item: JsonValue): void => {
    const id = wireId(item, 'feed.target.bound_topic_ids');
    if (!result.includes(id)) {
      result.push(id);
    }
  });
  return result;
}

/** 热榜等聚合条目的子项封面（children[*].thumbnail，通常是视频封面或内容配图）。 */
function firstChildThumbnail(item: JsonObjectValue): string {
  const children = item.get('children');
  if (!(children instanceof JsonArrayValue)) {
    return '';
  }
  for (let index = 0; index < children.items.length; index += 1) {
    const child = jsonObject(children.items[index]);
    const thumbnail = child === undefined ? undefined : jsonString(child.get('thumbnail'));
    if (thumbnail !== undefined && thumbnail.trim().length > 0) {
      return thumbnail;
    }
  }
  return '';
}

export function decodeChannelContentPage(json: string, options?: FeedDecodeOptions): ChannelFeedPage {
  const object = root(json, 'Feed');
  const data = requiredArray(object, 'data', 'feed.data');
  const targetsByItemId: Map<string, JsonObjectValue> = new Map<string, JsonObjectValue>();
  const childThumbnailsByItemId: Map<string, string> = new Map<string, string>();
  data.items.forEach((value: JsonValue): void => {
    const item = jsonObject(value);
    if (item === undefined) {
      return;
    }
    const type = jsonString(item.get('type'));
    const target = jsonObject(item.get('target'));
    const targetType = target === undefined ? undefined : jsonString(target.get('type'));
    const skipped = type === 'invited_answer' || type === 'tab_list' || type === 'feed_item_index_group';
    const unsupported = targetType !== undefined && targetType.trim().length > 0 && targetType !== 'answer' &&
      targetType !== 'article' && targetType !== 'question';
    if (skipped || unsupported) {
      return;
    }
    const keyValue = item.get('id');
    let key: string | undefined;
    if (keyValue instanceof JsonStringValue && keyValue.value.trim().length > 0) {
      key = keyValue.value;
    } else {
      const integerLiteral = jsonIntegerLiteral(keyValue);
      if (integerLiteral !== undefined && integerLiteral.length <= 30) {
        key = integerLiteral;
      }
    }
    if (key !== undefined && target !== undefined) {
      targetsByItemId.set(key, target);
      // 热榜条目自身往往没有 target.thumbnail，封面在 children 里（对齐上游 HotListScreen）。
      const childThumbnail = firstChildThumbnail(item);
      if (childThumbnail.length > 0) {
        childThumbnailsByItemId.set(key, childThumbnail);
      }
    }
  });
  const decoded: FeedPage = decodeFeedPage(json, options);
  const items: Array<ChannelFeedItem> = decoded.items.map((item: FeedItem): ChannelContentItem => {
    if (!/^\d{1,30}$/.test(item.target.id)) {
      throw invalid('feed.target.id 缺少有效十进制 ID');
    }
    const childThumbnail = childThumbnailsByItemId.get(item.id);
    if (childThumbnail !== undefined && (item.target.thumbnailUrl ?? '').length === 0) {
      item.target.thumbnailUrl = childThumbnail;
    }
    // 热榜视频条目的摘要只有「[视频]」占位：应用内无法播放/没有可展示内容时该字面无意义，直接去掉。
    if (/^[\[【]视频[\]】]$/.test(item.target.excerpt.trim())) {
      item.target.excerpt = '';
    }
    return {
      kind: ChannelFeedItemKind.CONTENT,
      feedItem: item,
      topicIds: topicIds(targetsByItemId.get(item.id))
    };
  });
  return { items: items, cursor: decoded.cursor };
}

export function decodeDailyFeedPage(json: string): ChannelFeedPage {
  const object = root(json, '日报');
  const date = requiredText(object.get('date'), 'daily.date');
  if (!isDailyFeedDateCursor(date)) {
    throw invalid('daily.date 格式无效');
  }
  const stories = requiredArray(object, 'stories', 'daily.stories');
  const items: Array<ChannelFeedItem> = stories.items.map((value: JsonValue): ChannelDailyStoryItem => {
    const story = jsonObject(value);
    if (story === undefined) {
      throw invalid('daily.story 结构无效');
    }
    const imagesValue = story.get('images');
    let imageUrl: string | undefined;
    if (imagesValue !== undefined) {
      if (!(imagesValue instanceof JsonArrayValue)) {
        throw invalid('daily.story.images 类型无效');
      }
      let firstImage: JsonValue | undefined;
      imagesValue.items.forEach((candidate: JsonValue): void => {
        if (firstImage === undefined) {
          firstImage = candidate;
        }
      });
      if (firstImage !== undefined) {
        const text = optionalText(firstImage, 'daily.story.images[0]');
        imageUrl = text.length === 0 ? undefined : text;
      }
    }
    const typeValue = story.get('type');
    const storyType = typeValue === undefined ? 0 : jsonNumber(typeValue);
    if (storyType === undefined || !Number.isSafeInteger(storyType) || storyType < 0) {
      throw invalid('daily.story.type 类型无效');
    }
    const summary: DailyStorySummary = {
      id: wireId(story.get('id'), 'daily.story.id'),
      title: requiredText(story.get('title'), 'daily.story.title'),
      hint: optionalText(story.get('hint'), 'daily.story.hint'),
      url: optionalText(story.get('url'), 'daily.story.url'),
      imageUrl: imageUrl,
      storyType: storyType,
      date: date
    };
    return { kind: ChannelFeedItemKind.DAILY_STORY, story: summary };
  });
  const cursor: PageCursor = {
    isEnd: false,
    isStart: false,
    next: date,
    page: -1,
    total: items.length
  };
  return { items: items, cursor: cursor };
}

/**
 * 最近更新的关注用户（/moments/recent?type=raw）解码。
 * 对齐上游 RecentMomentsViewModel：逐条独立解析，失败条目直接跳过不中断整行。
 */
export function decodeRecentFollowingUsers(json: string): Array<RecentFollowingUser> {
  const object = root(json, '关注动态');
  const data = requiredArray(object, 'data', 'recent.data');
  const users: Array<RecentFollowingUser> = [];
  data.items.forEach((value: JsonValue): void => {
    const item = jsonObject(value);
    if (item === undefined) {
      return;
    }
    const actor = jsonObject(item.get('actor'));
    if (actor === undefined) {
      return;
    }
    const id = optionalText(actor.get('id'), 'recent.actor.id');
    const name = requiredText(actor.get('name'), 'recent.actor.name');
    const avatarUrl = optionalText(actor.get('avatar_url'), 'recent.actor.avatar_url');
    const urlToken = optionalText(actor.get('url_token'), 'recent.actor.url_token');
    if (id.trim().length === 0 || name.trim().length === 0 || avatarUrl.trim().length === 0) {
      return;
    }
    const unreadCount = jsonNumber(item.get('unread_count'));
    users.push({
      actor: {
        id: id,
        urlToken: urlToken.trim().length > 0 ? urlToken : id,
        name: name,
        avatarUrl: avatarUrl
      },
      unreadCount: unreadCount !== undefined && Number.isSafeInteger(unreadCount) && unreadCount > 0
        ? unreadCount : 0
    });
  });
  return users;
}

function invalid(message: string): DomainDecodeError {
  return new DomainDecodeError(DomainDecodeFailureKind.MISSING_FIELD, message);
}

/**
 * 问题回答信息流（/api/v4/questions/{id}/feeds）解码。
 * 与 moments/hot 条目不同：条目无顶层 id/verb，形如
 * {type:'question_feed_card', target_type:'answer', target:{...}}；
 * target 亦无嵌套 question 对象，标题从 target 自身尽力取值。
 */
export function decodeQuestionAnswerFeedPage(json: string): ChannelFeedPage {
  const object = root(json, '问题回答信息流');
  const data = requiredArray(object, 'data', 'feed.data');
  const items: Array<ChannelContentItem> = [];
  data.items.forEach((value: JsonValue): void => {
    const item = jsonObject(value);
    if (item === undefined) {
      return;
    }
    const target = jsonObject(item.get('target'));
    const targetType = jsonString(item.get('target_type')) ?? jsonString(target?.get('type')) ??
      jsonString(item.get('type'));
    if (targetType !== 'answer') {
      // 跳过置顶/聚合等非内容条目，对齐上游按 target 类型过滤的语义。
      return;
    }
    if (target === undefined) {
      return;
    }
    const targetId = wireId(target.get('id'), 'feed.target.id');
    const kind: FeedTargetKind = FeedTargetKind.ANSWER;
    const question = jsonObject(target.get('question'));
    const title = jsonString(target.get('title')) ?? jsonString(target.get('name')) ??
      (question === undefined ? undefined : jsonString(question.get('title'))) ?? '';
    const authorObject = jsonObject(target.get('author'));
    const questionAuthorObject = jsonObject(question?.get('author'));
    const questionAuthorId = jsonString(questionAuthorObject?.get('id'));
    const questionAuthorName = jsonString(questionAuthorObject?.get('name'));
    const questionAuthor: UserProfile | undefined = questionAuthorId === undefined || questionAuthorName === undefined
      ? undefined : {
        id: questionAuthorId,
        name: questionAuthorName,
        headline: jsonString(questionAuthorObject?.get('headline')) ?? '',
        urlToken: jsonString(questionAuthorObject?.get('url_token')),
        avatarUrl: jsonString(questionAuthorObject?.get('avatar_url')),
        followerCount: jsonNumber(questionAuthorObject?.get('follower_count')) ?? 0,
        isFollowing: jsonBoolean(questionAuthorObject?.get('is_following')) ?? false,
        isOrganization: false
      };
    const author: UserProfile = {
      id: jsonString(authorObject?.get('id')) ?? '',
      name: jsonString(authorObject?.get('name')) ?? '',
      headline: jsonString(authorObject?.get('headline')) ?? '',
      urlToken: jsonString(authorObject?.get('url_token')),
      avatarUrl: jsonString(authorObject?.get('avatar_url')),
      followerCount: 0,
      isFollowing: false,
      isOrganization: false
    };
    const targetTopicIds = topicIds(target);
    const feedTarget: FeedTargetSummary = {
      kind: kind,
      id: targetId,
      title: title,
      excerpt: htmlExcerptToText(jsonString(target.get('excerpt')) ?? ''),
      url: jsonString(target.get('url')) ?? '',
      voteupCount: jsonNumber(target.get('voteup_count')),
      commentCount: jsonNumber(target.get('comment_count')),
      author: author,
      questionAuthor: questionAuthor,
      authorFollowerCount: jsonNumber(authorObject?.get('follower_count')) ??
        jsonNumber(authorObject?.get('followers_count')),
      authorIsFollowing: jsonBoolean(authorObject?.get('is_following')),
      topicIds: targetTopicIds,
      content: jsonString(target.get('content')) ?? ''
    };
    const feedEntry: FeedItem = {
      id: targetId,
      verb: '',
      createdAt: jsonNumber(target.get('created_time')) ?? 0,
      updatedAt: jsonNumber(target.get('updated_time')) ?? 0,
      target: feedTarget
    };
    const contentItem: ChannelContentItem = {
      kind: ChannelFeedItemKind.CONTENT,
      feedItem: feedEntry,
      topicIds: targetTopicIds
    };
    items.push(contentItem);
  });
  const paging = jsonObject(object.get('paging'));
  const next = paging === undefined ? undefined : jsonString(paging.get('next'));
  const end = paging?.get('is_end');
  const isEnd = (end instanceof JsonBooleanValue && end.value) || next === undefined || next.trim().length === 0;
  const cursor: PageCursor = {
    isEnd: isEnd,
    isStart: false,
    next: !isEnd ? next : undefined,
    page: -1,
    total: items.length
  };
  return { items: items, cursor: cursor };
}
