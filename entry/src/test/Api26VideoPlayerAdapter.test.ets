import { describe, expect, it } from '@ohos/hypium';
import {
  Api26NativeVideoPlayer,
  Api26NativeVideoPlayerFactory,
  Api26VideoPlayerAdapter,
  Api26VideoPlayerErrorListener,
  Api26VideoPlayerState,
  Api26VideoPlayerStateListener,
  Api26VideoPlayerTimeListener,
  isApi26VideoSurfaceId
} from '../main/ets/pages/Api26VideoPlayerAdapter';
import {
  VideoPlaybackController, VideoPlaybackPageViewState, VideoPlaybackSource, VideoPlayerCallbacks, VideoSourceResolver
} from '../main/ets/pages/VideoPlaybackController';

class FakeApi26NativeVideoPlayer implements Api26NativeVideoPlayer {
  source: string = '';
  surfaceId: string = '';
  duration: number = 1200;
  prepareCalls: number = 0;
  releaseCalls: number = 0;
  playCalls: number = 0;
  pauseCalls: number = 0;
  seekCalls: number = 0;
  readonly seekPositions: number[] = [];
  private currentTimeMs: number = 0;
  scaleToAspectCalls: number = 0;
  readonly lifecycle: Array<string> = [];
  private stateListener: Api26VideoPlayerStateListener | undefined = undefined;
  private timeListener: Api26VideoPlayerTimeListener | undefined = undefined;
  private errorListener: Api26VideoPlayerErrorListener | undefined = undefined;
  private seekDoneListener: ((positionMs: number) => void) | undefined = undefined;

  setSource(url: string): void {
    this.source = url;
    this.lifecycle.push('source');
    this.stateListener?.('initialized');
  }

  setSurfaceId(surfaceId: string): void {
    this.surfaceId = surfaceId;
    this.lifecycle.push('surface');
  }

  setScaleToAspect(): void {
    this.scaleToAspectCalls += 1;
    this.lifecycle.push('aspect');
  }

  getDuration(): number {
    return this.duration;
  }

  onStateChange(listener: Api26VideoPlayerStateListener): void {
    this.stateListener = listener;
  }

  onTimeUpdate(listener: Api26VideoPlayerTimeListener): void {
    this.timeListener = listener;
  }

  onError(listener: Api26VideoPlayerErrorListener): void {
    this.errorListener = listener;
  }

  onSeekDone(listener: (positionMs: number) => void): void {
    this.seekDoneListener = listener;
  }

  prepare(): Promise<void> {
    this.prepareCalls += 1;
    this.lifecycle.push('prepare');
    return Promise.resolve();
  }

  play(): Promise<void> {
    this.playCalls += 1;
    return Promise.resolve();
  }

  pause(): Promise<void> {
    this.pauseCalls += 1;
    return Promise.resolve();
  }

  seek(positionMs: number): void {
    this.seekCalls += 1;
    this.seekPositions.push(positionMs);
  }

  getCurrentTime(): number {
    return this.currentTimeMs;
  }

  release(): Promise<void> {
    this.releaseCalls += 1;
    return Promise.resolve();
  }

  emitState(state: Api26VideoPlayerState): void {
    this.stateListener?.(state);
  }

  emitError(): void {
    this.errorListener?.();
  }

  emitTime(positionMs: number): void {
    this.timeListener?.(positionMs);
  }

  emitSeekDone(positionMs: number, actualPositionMs: number = positionMs): void {
    this.currentTimeMs = actualPositionMs;
    this.seekDoneListener?.(positionMs);
  }
}

class FakeApi26NativeVideoPlayerFactory implements Api26NativeVideoPlayerFactory {
  readonly player: FakeApi26NativeVideoPlayer = new FakeApi26NativeVideoPlayer();
  createCalls: number = 0;

  create(): Promise<Api26NativeVideoPlayer> {
    this.createCalls += 1;
    return Promise.resolve(this.player);
  }
}

function fixtureSource(): VideoPlaybackSource {
  return { contentId: 'fixture-1', url: 'https://video.zhimg.com/fixture.mp4' };
}

class Api26FixtureVideoSourceResolver implements VideoSourceResolver {
  resolve(_id: string): Promise<VideoPlaybackSource | undefined> {
    return Promise.resolve(fixtureSource());
  }
}

function createCallbacks(ready: Array<number>, positions: Array<number>, completed: Array<boolean>,
  errors: Array<boolean>): VideoPlayerCallbacks {
  return {
    onReady: (durationMs: number): void => {
      ready.push(durationMs);
    },
    onPosition: (positionMs: number): void => {
      positions.push(positionMs);
    },
    onCompleted: (): void => {
      completed.push(true);
    },
    onError: (): void => {
      errors.push(true);
    }
  };
}

export default function api26VideoPlayerAdapterTest(): void {
  describe('api26VideoPlayerAdapterTest', () => {
    it('bindsTrustedFixtureToSurfaceWithoutHeaders', 0, (done: Function) => {
      const factory = new FakeApi26NativeVideoPlayerFactory();
      const adapter = new Api26VideoPlayerAdapter('fixture-surface-26', factory);
      const ready: Array<number> = [];
      const positions: Array<number> = [];
      const completed: Array<boolean> = [];
      const errors: Array<boolean> = [];

      adapter.prepare(fixtureSource(), createCallbacks(ready, positions, completed, errors)).then((): void => {
        expect(factory.createCalls).assertEqual(1);
        expect(factory.player.surfaceId).assertEqual('fixture-surface-26');
        expect(factory.player.source).assertEqual('https://video.zhimg.com/fixture.mp4');
        expect(factory.player.prepareCalls).assertEqual(1);
        expect(factory.player.lifecycle.join(',')).assertEqual('source,surface,prepare');
        factory.player.emitState('prepared');
        expect(factory.player.scaleToAspectCalls).assertEqual(1);
        factory.player.emitTime(500);
        factory.player.emitState('completed');
        expect(ready[0]).assertEqual(1200);
        expect(positions[0]).assertEqual(500);
        expect(completed.length).assertEqual(1);
        expect(errors.length).assertEqual(0);
        done();
      });
    });

    it('dropsNativeCallbacksAfterRelease', 0, (done: Function) => {
      const factory = new FakeApi26NativeVideoPlayerFactory();
      const adapter = new Api26VideoPlayerAdapter('fixture-surface-26', factory);
      const ready: Array<number> = [];
      const positions: Array<number> = [];
      const completed: Array<boolean> = [];
      const errors: Array<boolean> = [];

      adapter.prepare(fixtureSource(), createCallbacks(ready, positions, completed, errors)).then((): Promise<void> => {
        return adapter.release();
      }).then((): void => {
        factory.player.emitState('prepared');
        factory.player.emitTime(500);
        factory.player.emitError();
        expect(factory.player.releaseCalls).assertEqual(1);
        expect(ready.length).assertEqual(0);
        expect(positions.length).assertEqual(0);
        expect(completed.length).assertEqual(0);
        expect(errors.length).assertEqual(0);
        done();
      });
    });

    it('rejectsMissingSurfaceBeforeCreatingNativePlayer', 0, (done: Function) => {
      const factory = new FakeApi26NativeVideoPlayerFactory();
      const adapter = new Api26VideoPlayerAdapter('', factory);
      const ready: Array<number> = [];
      const positions: Array<number> = [];
      const completed: Array<boolean> = [];
      const errors: Array<boolean> = [];

      adapter.prepare(fixtureSource(), createCallbacks(ready, positions, completed, errors)).catch((_error: Error): void => {
        expect(factory.createCalls).assertEqual(0);
        expect(isApi26VideoSurfaceId('fixture-surface-26')).assertTrue();
        expect(isApi26VideoSurfaceId('bad\nvalue')).assertFalse();
        done();
      });
    });

    it('settlesSeekOnlyAfterSeekDoneConfirmation', 0, (done: Function) => {
      const factory = new FakeApi26NativeVideoPlayerFactory();
      const adapter = new Api26VideoPlayerAdapter('fixture-surface-26', factory);
      const ready: Array<number> = [];
      const positions: Array<number> = [];
      const completed: Array<boolean> = [];
      const errors: Array<boolean> = [];
      let settledCount: number = 0;

      adapter.prepare(fixtureSource(), createCallbacks(ready, positions, completed, errors))
        .then((): Promise<number | undefined> => {
        const seekCall = adapter.seek(500);
        seekCall.then((): void => {
          settledCount += 1;
        });
        // seekDone 尚未触发：seek 必须保持挂起，避免乐观写回被真实进度覆盖。
        expect(settledCount).assertEqual(0);
        expect(factory.player.seekCalls).assertEqual(1);
        factory.player.emitSeekDone(500, 480);
        return seekCall;
      }).then((positionMs: number | undefined): void => {
        expect(settledCount).assertEqual(1);
        expect(positionMs).assertEqual(480);
        done();
      });
    });

    it('ignoresOldSeekAndTimeCallbacksUntilTheLatestTargetIsConfirmed', 0, async (): Promise<void> => {
      const factory = new FakeApi26NativeVideoPlayerFactory();
      const adapter = new Api26VideoPlayerAdapter('fixture-surface-26', factory);
      let latestPositionMs: number = 0;
      const controller = new VideoPlaybackController(new Api26FixtureVideoSourceResolver(), adapter,
        (state: VideoPlaybackPageViewState): void => {
          latestPositionMs = state.playback.positionMs;
        });
      controller.activate(fixtureSource().contentId);
      await Promise.resolve();
      await Promise.resolve();
      factory.player.emitState('prepared');
      await Promise.resolve();
      factory.player.emitTime(100);

      const first = controller.seek(300);
      const skipped = controller.seek(500);
      const latest = controller.seek(800);
      await skipped;
      expect(factory.player.seekPositions.join(',')).assertEqual('300');
      expect(latestPositionMs).assertEqual(100);

      factory.player.emitSeekDone(300);
      await first;
      expect(factory.player.seekPositions.join(',')).assertEqual('300,800');
      factory.player.emitSeekDone(300);
      factory.player.emitTime(300);
      await Promise.resolve();
      expect(latestPositionMs).assertEqual(100);

      factory.player.emitSeekDone(800, 790);
      await latest;
      expect(latestPositionMs).assertEqual(790);
      factory.player.emitTime(850);
      expect(latestPositionMs).assertEqual(850);
      controller.deactivate();
    });
  });
}
