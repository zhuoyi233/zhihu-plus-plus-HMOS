import { FeedItem, FeedPage } from '../domain/DomainModels';

export interface FeedRepository {
  loadHomePage(cursor?: string): Promise<FeedPage>;
  /** 首屏来自快照时是否还要补一次静默刷新（沿用「启动时自动刷新首页」）。 */
  refreshAfterStartupCache?(): boolean;
  /**
   * 页面已用预热快照预填首屏：消费启动快照状态，返回是否应静默网络刷新一次。
   * 调用后后续 loadHomePage() 不再读取启动快照，手动刷新直接请求网络。
   */
  consumeStartupSeed?(): Promise<boolean>;
  cancel(): void;
  subscribeRemoteReads?(listener: () => void): () => void;
  filterRemoteReads?(items: Array<FeedItem>): Promise<Array<FeedItem>>;
  startRemoteReadSync?(): void;
}
