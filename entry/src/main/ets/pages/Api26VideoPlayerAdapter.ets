import media from '@ohos.multimedia.media';
import { VideoPlaybackSource, VideoPlayerAdapter, VideoPlayerCallbacks } from './VideoPlaybackController';

/** 平台层实际需要观察的 AVPlayer 状态。 */
export type Api26VideoPlayerState = 'initialized' | 'prepared' | 'completed';

export type Api26VideoPlayerStateListener = (state: Api26VideoPlayerState) => void;
export type Api26VideoPlayerErrorListener = () => void;
export type Api26VideoPlayerTimeListener = (positionMs: number) => void;

/**
 * 对 AVPlayer 的窄封装，便于在 Hypium 中验证资源释放和 XComponent 绑定。
 * 该接口不提供 Header、Cookie 或任意网络选项；媒体 URL 必须已由数据层解析并校验。
 */
export interface Api26NativeVideoPlayer {
  setSource(url: string): void;
  setSurfaceId(surfaceId: string): void;
  setScaleToAspect(): void;
  getDuration(): number;
  onStateChange(listener: Api26VideoPlayerStateListener): void;
  onTimeUpdate(listener: Api26VideoPlayerTimeListener): void;
  onError(listener: Api26VideoPlayerErrorListener): void;
  prepare(): Promise<void>;
  play(): Promise<void>;
  pause(): Promise<void>;
  seek(positionMs: number): void;
  onSeekDone(listener: (positionMs: number) => void): void;
  getCurrentTime(): number;
  release(): Promise<void>;
}

export interface Api26NativeVideoPlayerFactory {
  create(): Promise<Api26NativeVideoPlayer>;
}

/** 直接使用 API 26 Media Kit，不通过媒体源 Header API。 */
export class HarmonyApi26NativeVideoPlayer implements Api26NativeVideoPlayer {
  private readonly player: media.AVPlayer;

  constructor(player: media.AVPlayer) {
    this.player = player;
  }

  setSource(url: string): void {
    this.player.url = url;
  }

  setSurfaceId(surfaceId: string): void {
    this.player.surfaceId = surfaceId;
  }

  setScaleToAspect(): void {
    // 上游播放器按视频原始宽高比居中展示；API 20+ 的该模式等价于 contain，空余区域留黑。
    this.player.videoScaleType = media.VideoScaleType.VIDEO_SCALE_TYPE_SCALED_ASPECT;
  }

  getDuration(): number {
    return this.player.duration;
  }

  onStateChange(listener: Api26VideoPlayerStateListener): void {
    this.player.on('stateChange', (state: media.AVPlayerState): void => {
      if (state === 'initialized' || state === 'prepared' || state === 'completed') {
        listener(state);
      }
    });
  }

  onTimeUpdate(listener: Api26VideoPlayerTimeListener): void {
    this.player.on('timeUpdate', (positionMs: number): void => {
      listener(positionMs);
    });
  }

  onError(listener: Api26VideoPlayerErrorListener): void {
    this.player.on('error', (): void => {
      listener();
    });
  }

  prepare(): Promise<void> {
    return this.player.prepare();
  }

  play(): Promise<void> {
    return this.player.play();
  }

  pause(): Promise<void> {
    return this.player.pause();
  }

  seek(positionMs: number): void {
    // SEEK_CLOSEST：seek 到最接近目标的帧（精确 seek）。
    // 默认的 SEEK_PREV_SYNC 会回退到前一个关键帧——MP4 直链实测会回跳近 10 秒。
    this.player.seek(positionMs, media.SeekMode.SEEK_CLOSEST);
  }

  onSeekDone(listener: (positionMs: number) => void): void {
    this.player.on('seekDone', (positionMs: number): void => {
      listener(positionMs);
    });
  }

  getCurrentTime(): number {
    return this.player.currentTime;
  }

  release(): Promise<void> {
    return this.player.release();
  }
}

export class HarmonyApi26NativeVideoPlayerFactory implements Api26NativeVideoPlayerFactory {
  create(): Promise<Api26NativeVideoPlayer> {
    return media.createAVPlayer().then((player: media.AVPlayer): Api26NativeVideoPlayer => {
      return new HarmonyApi26NativeVideoPlayer(player);
    });
  }
}

const SEEK_SETTLE_TIMEOUT_MS: number = 5000;

interface Api26VideoSeekRequest {
  positionMs: number;
  resolve: (actualPositionMs: number | undefined) => void;
  reject: (error: Error) => void;
}

/**
 * 播放器每次 prepare 仅创建一个实例；release 会使尚未返回的 create 结果立即释放，
 * 避免页面离开后迟到的系统回调重新占用 surface。
 */
export class Api26VideoPlayerAdapter implements VideoPlayerAdapter {
  private readonly surfaceId: string;
  private readonly factory: Api26NativeVideoPlayerFactory;
  private nativePlayer: Api26NativeVideoPlayer | undefined = undefined;
  private callbacks: VideoPlayerCallbacks | undefined = undefined;
  private operation: number = 0;
  private released: boolean = false;
  private pendingPrepareReject: ((error: Error) => void) | undefined = undefined;
  private activeSeek: Api26VideoSeekRequest | undefined = undefined;
  private queuedSeek: Api26VideoSeekRequest | undefined = undefined;
  private seekTimeoutId: number = -1;

  constructor(surfaceId: string, factory: Api26NativeVideoPlayerFactory = new HarmonyApi26NativeVideoPlayerFactory()) {
    this.surfaceId = surfaceId;
    this.factory = factory;
  }

  prepare(source: VideoPlaybackSource, callbacks: VideoPlayerCallbacks): Promise<void> {
    if (!isApi26VideoSurfaceId(this.surfaceId)) {
      return Promise.reject(new Error('视频画面尚未准备完成'));
    }
    this.cancelSeeks();
    const currentOperation = this.nextOperation();
    this.callbacks = callbacks;
    return this.factory.create().then((player: Api26NativeVideoPlayer): Promise<void> => {
      if (!this.isCurrent(currentOperation)) {
        return player.release().then((): Promise<void> => {
          return Promise.reject(new Error('视频播放器已释放'));
        }, (_error: Error): Promise<void> => {
          return Promise.reject(new Error('视频播放器已释放'));
        });
      }
      this.nativePlayer = player;
      return new Promise<void>((resolve: () => void, reject: (error: Error) => void): void => {
        let prepareStarted: boolean = false;
        let prepareSettled: boolean = false;
        this.pendingPrepareReject = reject;
        player.onStateChange((state: Api26VideoPlayerState): void => {
          if (state === 'initialized') {
            if (!this.isCurrent(currentOperation) || prepareStarted) {
              return;
            }
            prepareStarted = true;
            try {
              // AVPlayer.url 的状态切换是异步的；API 23 也要求 initialized 后才能绑定 surface。
              player.setSurfaceId(this.surfaceId);
              player.prepare().then((): void => {
                if (this.isCurrent(currentOperation) && !prepareSettled) {
                  prepareSettled = true;
                  this.pendingPrepareReject = undefined;
                  resolve();
                }
              }).catch((error: Error): void => {
                if (!prepareSettled) {
                  prepareSettled = true;
                  this.pendingPrepareReject = undefined;
                  reject(new Error(error.message));
                }
              });
            } catch (_error) {
              if (!prepareSettled) {
                prepareSettled = true;
                this.pendingPrepareReject = undefined;
                reject(new Error('视频播放器准备失败'));
              }
            }
            return;
          }
          this.onNativeState(currentOperation, state);
        });
        player.onTimeUpdate((positionMs: number): void => {
          this.onNativeTimeUpdate(currentOperation, positionMs);
        });
        player.onError((): void => {
          if (!this.isCurrent(currentOperation)) {
            return;
          }
          if (!prepareSettled) {
            prepareSettled = true;
            this.pendingPrepareReject = undefined;
            reject(new Error('视频播放器准备失败'));
            return;
          }
          this.onNativeError(currentOperation);
        });
        player.onSeekDone((positionMs: number): void => {
          this.onNativeSeekDone(currentOperation, positionMs);
        });
        try {
          player.setSource(source.url);
        } catch (_error) {
          prepareSettled = true;
          this.pendingPrepareReject = undefined;
          reject(new Error('视频地址加载失败'));
        }
      });
    }).catch((error: Error): Promise<void> => {
      if (this.isCurrent(currentOperation)) {
        this.nativePlayer = undefined;
        this.callbacks?.onError();
      }
      return Promise.reject(new Error(error.message));
    });
  }

  play(): Promise<void> {
    if (this.nativePlayer === undefined || this.released) {
      return Promise.reject(new Error('视频播放器尚未就绪'));
    }
    return this.nativePlayer.play();
  }

  pause(): Promise<void> {
    if (this.nativePlayer === undefined || this.released) {
      return Promise.resolve();
    }
    return this.nativePlayer.pause();
  }

  seek(positionMs: number): Promise<number | undefined> {
    if (this.nativePlayer === undefined || this.released) {
      return Promise.resolve(undefined);
    }
    return new Promise<number | undefined>((resolve: (actualPositionMs: number | undefined) => void,
      reject: (error: Error) => void): void => {
      // 原生播放器一次只处理一个定位，中间排队的目标合并成最后一次。
      this.queuedSeek?.resolve(undefined);
      this.queuedSeek = { positionMs: positionMs, resolve: resolve, reject: reject };
      this.startQueuedSeek();
    });
  }

  release(): Promise<void> {
    const pendingReject = this.pendingPrepareReject;
    this.pendingPrepareReject = undefined;
    this.cancelSeeks();
    this.nextOperation();
    this.released = true;
    this.callbacks = undefined;
    pendingReject?.(new Error('视频播放器已释放'));
    const player = this.nativePlayer;
    this.nativePlayer = undefined;
    if (player === undefined) {
      return Promise.resolve();
    }
    return player.release().then((): void => {
    }, (_error: Error): void => {
    });
  }

  private onNativeState(operation: number, state: Api26VideoPlayerState): void {
    if (!this.isCurrent(operation)) {
      return;
    }
    if (state === 'prepared') {
      this.nativePlayer?.setScaleToAspect();
      const durationMs = this.nativePlayer?.getDuration() ?? 0;
      if (Number.isSafeInteger(durationMs) && durationMs > 0) {
        this.callbacks?.onReady(durationMs);
      } else {
        this.callbacks?.onError();
      }
      return;
    }
    if (state === 'completed') {
      this.callbacks?.onCompleted();
    }
  }

  private onNativeError(operation: number): void {
    if (this.isCurrent(operation)) {
      this.callbacks?.onError();
    }
  }

  private onNativeTimeUpdate(operation: number, positionMs: number): void {
    if (this.isCurrent(operation) && Number.isSafeInteger(positionMs) && positionMs >= 0) {
      this.callbacks?.onPosition(positionMs);
    }
  }

  private onNativeSeekDone(operation: number, positionMs: number): void {
    if (!this.isCurrent(operation) || this.activeSeek?.positionMs !== positionMs) {
      return;
    }
    // seekDone 参数是请求的目标位置，currentTime 才是实际落点。
    this.finishSeek(this.nativePlayer?.getCurrentTime());
  }

  private startQueuedSeek(): void {
    const request = this.queuedSeek;
    const player = this.nativePlayer;
    if (this.activeSeek !== undefined || request === undefined || player === undefined) {
      return;
    }
    this.queuedSeek = undefined;
    this.activeSeek = request;
    this.seekTimeoutId = setTimeout((): void => this.finishSeek(undefined), SEEK_SETTLE_TIMEOUT_MS);
    try {
      player.seek(request.positionMs);
    } catch (_error) {
      this.takeActiveSeek()?.reject(new Error('视频进度调整失败'));
    }
  }

  private finishSeek(positionMs: number | undefined): void {
    this.takeActiveSeek()?.resolve(positionMs);
    this.startQueuedSeek();
  }

  private takeActiveSeek(): Api26VideoSeekRequest | undefined {
    if (this.seekTimeoutId >= 0) {
      clearTimeout(this.seekTimeoutId);
      this.seekTimeoutId = -1;
    }
    const request = this.activeSeek;
    this.activeSeek = undefined;
    return request;
  }

  private cancelSeeks(): void {
    this.takeActiveSeek()?.resolve(undefined);
    this.queuedSeek?.resolve(undefined);
    this.queuedSeek = undefined;
  }

  private nextOperation(): number {
    this.operation += 1;
    this.released = false;
    return this.operation;
  }

  private isCurrent(operation: number): boolean {
    return !this.released && operation === this.operation;
  }
}

/** XComponent 的 surface 标识由系统生成；仅拒绝空白和控制字符。 */
export function isApi26VideoSurfaceId(value: string): boolean {
  return value.length > 0 && value.length <= 4096 && !/[\u0000-\u001F\u007F]/.test(value);
}
