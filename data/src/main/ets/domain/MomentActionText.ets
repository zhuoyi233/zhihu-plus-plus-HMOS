import { JsonArrayValue, jsonObject, JsonObjectValue, jsonString } from 'core';

/**
 * 知乎动态流 verb → 可读动作文案映射。
 *
 * 仅映射已知的知乎动态协议 verb，未知值返回 undefined，避免把原始英文协议串泄漏到界面。
 */
export function zhihuVerbActionText(verb: string | undefined): string | undefined {
  const normalized = (verb ?? '').trim().toUpperCase();
  if (normalized.length === 0) {
    return undefined;
  }
  switch (normalized) {
    case 'ANSWER_CREATE':
    case 'MEMBER_ANSWER_QUESTION':
      return '回答了问题';
    case 'ANSWER_VOTE_UP':
    case 'MEMBER_VOTEUP_ANSWER':
      return '赞同了回答';
    case 'ARTICLE_CREATE':
    case 'MEMBER_CREATE_ARTICLE':
      return '发表了文章';
    case 'ARTICLE_VOTE_UP':
    case 'MEMBER_VOTEUP_ARTICLE':
      return '赞同了文章';
    case 'MEMBER_COLLECT_ANSWER':
      return '收藏了回答';
    case 'MEMBER_COLLECT_ARTICLE':
      return '收藏了文章';
    case 'QUESTION_FOLLOW':
    case 'MEMBER_FOLLOW_QUESTION':
      return '关注了问题';
    case 'QUESTION_CREATE':
    case 'MEMBER_ASK_QUESTION':
      return '提出了问题';
    case 'PIN_CREATE':
    case 'MEMBER_CREATE_PIN':
      return '发布了想法';
    case 'PIN_LIKE':
    case 'PIN_VOTE_UP':
    case 'MEMBER_LIKE_PIN':
    case 'MEMBER_VOTEUP_PIN':
      return '赞了想法';
    case 'PIN_REPIN':
    case 'MEMBER_REPIN_PIN':
      return '转发了想法';
    case 'ZVIDEO_CREATE':
    case 'MEMBER_CREATE_VIDEO':
    case 'MEMBER_CREATE_ZVIDEO':
      return '发布了视频';
    case 'ZVIDEO_VOTE_UP':
    case 'MEMBER_VOTEUP_ZVIDEO':
      return '赞同了视频';
    case 'TOPIC_FOLLOW':
    case 'MEMBER_FOLLOW_TOPIC':
      return '关注了话题';
    case 'COLUMN_FOLLOW':
    case 'MEMBER_FOLLOW_COLUMN':
      return '关注了专栏';
    case 'ROUNDTABLE_FOLLOW':
    case 'MEMBER_FOLLOW_ROUNDTABLE':
      return '关注了圆桌';
    case 'LIVE_JOIN':
    case 'MEMBER_JOIN_LIVE':
      return '参与了 Live';
    default:
      return undefined;
  }
}

/**
 * 是否为「原创内容」动作：发起者就是内容作者（发表文章、回答问题、提出问题、发布想法/视频）。
 * 这类卡片下方已有作者行，调用方可据此在动作文案里省略发起者姓名。
 */
export function isOriginalContentVerb(verb: string | undefined): boolean {
  const normalized = (verb ?? '').trim().toUpperCase();
  switch (normalized) {
    case 'ANSWER_CREATE':
    case 'MEMBER_ANSWER_QUESTION':
    case 'ARTICLE_CREATE':
    case 'MEMBER_CREATE_ARTICLE':
    case 'QUESTION_CREATE':
    case 'MEMBER_ASK_QUESTION':
    case 'PIN_CREATE':
    case 'MEMBER_CREATE_PIN':
    case 'ZVIDEO_CREATE':
    case 'MEMBER_CREATE_VIDEO':
    case 'MEMBER_CREATE_ZVIDEO':
      return true;
    default:
      return false;
  }
}

/** 从动态条目中提取动作发起者名称（actors[0].name / actor.name / source.actor_text）。 */
export function extractMomentActorName(object: JsonObjectValue): string | undefined {
  const actors = object.get('actors');
  if (actors instanceof JsonArrayValue && actors.items.length > 0) {
    const first = jsonObject(actors.items[0]);
    const name = first === undefined ? undefined : jsonString(first.get('name'))?.trim();
    if (name !== undefined && name.length > 0) {
      return name;
    }
  }
  const actor = jsonObject(object.get('actor'));
  const actorName = actor === undefined ? undefined : jsonString(actor.get('name'))?.trim();
  if (actorName !== undefined && actorName.length > 0) {
    return actorName;
  }
  const source = jsonObject(object.get('source'));
  if (source !== undefined) {
    const sourceActorText = jsonString(source.get('actor_text'))?.trim();
    if (sourceActorText !== undefined && sourceActorText.length > 0) {
      return sourceActorText;
    }
    const sourceActor = jsonObject(source.get('actor'));
    const sourceActorName = sourceActor === undefined ? undefined : jsonString(sourceActor.get('name'))?.trim();
    if (sourceActorName !== undefined && sourceActorName.length > 0) {
      return sourceActorName;
    }
  }
  return undefined;
}

/** 从动态条目的 source 对象提取 action_text（/moments_v3 常见字段）。 */
export function extractSourceActionText(object: JsonObjectValue): string | undefined {
  const source = jsonObject(object.get('source'));
  if (source === undefined) {
    return undefined;
  }
  const text = jsonString(source.get('action_text'))?.trim();
  return text !== undefined && text.length > 0 ? text : undefined;
}

/**
 * 从动态条目的 source 对象提取 action_type。
 * 关注推荐（/moments_v3）条目没有顶层 verb，动作类型（如 MEMBER_CREATE_ARTICLE）只在这里给出。
 */
export function extractSourceActionType(object: JsonObjectValue): string | undefined {
  const source = jsonObject(object.get('source'));
  if (source === undefined) {
    return undefined;
  }
  const type = jsonString(source.get('action_type'))?.trim();
  return type !== undefined && type.length > 0 ? type : undefined;
}

/**
 * 组合动作发起者与动作文案：
 * - explicitAction 优先，否则按 verb 映射；
 * - includeActor 为 true（关注流）且发起者姓名尚未出现在文案中时拼接为「姓名 动作」。
 */
export function formatMomentActionText(explicitAction: string | undefined, verb: string | undefined,
  actorName: string | undefined, includeActor: boolean): string | undefined {
  const base = (explicitAction ?? '').trim();
  const action = base.length > 0 ? base : zhihuVerbActionText(verb);
  if (action === undefined || action.length === 0) {
    return undefined;
  }
  if (!includeActor) {
    return action;
  }
  const trimmedActor = (actorName ?? '').trim();
  if (trimmedActor.length === 0 || action.includes(trimmedActor)) {
    return action;
  }
  return `${trimmedActor} ${action}`;
}
