import { relationalStore } from '@kit.ArkData';
import { AppDatabase } from './AppDatabase';

const TABLE_NAME = 'opened_content';
export const MAX_READ_HISTORY_ITEMS: number = 1000;

export interface OpenedContent {
  contentKey: string;
  openedAt: number;
  contentType: string;
  /** 打开时的展示标题；本地库始终存储，旧记录或未知场景为 undefined/空串。 */
  title?: string;
}

export interface ReadHistoryGateway {
  queryRecent(limit?: number): Promise<Array<OpenedContent>>;
  delete(contentKey: string): Promise<boolean>;
  clear(): Promise<void>;
}

export class OpenedContentStore implements ReadHistoryGateway {
  private readonly database: AppDatabase;
  private mutationQueue: Promise<void> = Promise.resolve();

  constructor(database: AppDatabase) {
    this.database = database;
  }

  upsert(content: OpenedContent): Promise<void> {
    this.validateContent(content);
    const operation = this.mutationQueue.then(async (): Promise<void> => {
      const store = await this.database.open();
      const values: relationalStore.ValuesBucket = {
        content_key: content.contentKey,
        opened_at: content.openedAt,
        content_type: content.contentType,
        title: content.title ?? ''
      };
      const rowId = await store.insert(TABLE_NAME, values, relationalStore.ConflictResolution.ON_CONFLICT_REPLACE);
      if (rowId === -1) {
        throw new Error('Opened content upsert failed');
      }
      // 1000 条仅限制历史页的展示数量，实际打开身份持续保留，供首页已读过滤使用。
    });
    this.mutationQueue = operation.then((): void => {}, (): void => {});
    return operation;
  }

  async query(contentKey: string): Promise<OpenedContent | undefined> {
    this.validateContentKey(contentKey);
    await this.mutationQueue;
    const store = await this.database.open();
    const predicates = new relationalStore.RdbPredicates(TABLE_NAME).equalTo('content_key', contentKey);
    const resultSet = await store.query(predicates, ['content_key', 'opened_at', 'content_type', 'title']);
    try {
      if (!resultSet.goToFirstRow()) {
        return undefined;
      }
      return {
        contentKey: resultSet.getString(resultSet.getColumnIndex('content_key')),
        openedAt: resultSet.getLong(resultSet.getColumnIndex('opened_at')),
        contentType: resultSet.getString(resultSet.getColumnIndex('content_type')),
        title: resultSet.getString(resultSet.getColumnIndex('title'))
      };
    } finally {
      resultSet.close();
    }
  }

  /** 批量查询已打开身份：返回 contentKeys 中已有打开记录的键（连续朗读跳过已读回答用）。 */
  async queryOpenedKeys(contentKeys: Array<string>): Promise<Array<string>> {
    const keys = contentKeys.filter((key: string): boolean => key.trim().length > 0);
    const opened: Array<string> = [];
    if (keys.length === 0) {
      return opened;
    }
    await this.mutationQueue;
    const store = await this.database.open();
    const predicates = new relationalStore.RdbPredicates(TABLE_NAME).in('content_key', keys);
    const resultSet = await store.query(predicates, ['content_key']);
    try {
      if (resultSet.goToFirstRow()) {
        do {
          opened.push(resultSet.getString(resultSet.getColumnIndex('content_key')));
        } while (resultSet.goToNextRow());
      }
      return opened;
    } finally {
      resultSet.close();
    }
  }

  async queryRecent(limit: number = MAX_READ_HISTORY_ITEMS): Promise<Array<OpenedContent>> {
    if (!Number.isSafeInteger(limit) || limit <= 0 || limit > MAX_READ_HISTORY_ITEMS) {
      throw new Error('Read history limit must be between 1 and 1000');
    }
    await this.mutationQueue;
    const store = await this.database.open();
    const predicates = new relationalStore.RdbPredicates(TABLE_NAME)
      .orderByDesc('opened_at').orderByDesc('content_key').limitAs(limit);
    const resultSet = await store.query(predicates, ['content_key', 'opened_at', 'content_type', 'title']);
    const result: Array<OpenedContent> = [];
    try {
      if (resultSet.goToFirstRow()) {
        do {
          result.push({
            contentKey: resultSet.getString(resultSet.getColumnIndex('content_key')),
            openedAt: resultSet.getLong(resultSet.getColumnIndex('opened_at')),
            contentType: resultSet.getString(resultSet.getColumnIndex('content_type')),
            title: resultSet.getString(resultSet.getColumnIndex('title'))
          });
        } while (resultSet.goToNextRow());
      }
      return result;
    } finally {
      resultSet.close();
    }
  }

  delete(contentKey: string): Promise<boolean> {
    this.validateContentKey(contentKey);
    const operation = this.mutationQueue.then(async (): Promise<boolean> => {
      const store = await this.database.open();
      const predicates = new relationalStore.RdbPredicates(TABLE_NAME).equalTo('content_key', contentKey);
      return await store.delete(predicates) > 0;
    });
    this.mutationQueue = operation.then((): void => {}, (): void => {});
    return operation;
  }

  clear(): Promise<void> {
    const operation = this.mutationQueue.then(async (): Promise<void> => {
      const store = await this.database.open();
      await store.delete(new relationalStore.RdbPredicates(TABLE_NAME));
    });
    this.mutationQueue = operation.then((): void => {}, (): void => {});
    return operation;
  }

  private validateContent(content: OpenedContent): void {
    this.validateContentKey(content.contentKey);
    if (!Number.isSafeInteger(content.openedAt) || content.openedAt < 0) {
      throw new Error('Opened timestamp must be a non-negative safe integer');
    }
    if (content.contentType.trim().length === 0) {
      throw new Error('Content type must not be blank');
    }
  }

  private validateContentKey(contentKey: string): void {
    if (contentKey.trim().length === 0) {
      throw new Error('Content key must not be blank');
    }
  }
}
