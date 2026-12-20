import {
  TOP_BAR_BUTTON_DIAMETER_VP,
  TOP_BAR_ICON_FONT_SIZE
} from '../common/style/TopBarMaterial';
import {
  UnavailableVideoSourceResolver,
  VideoPlaybackController,
  VideoPlaybackPageViewState,
  VideoPlayerAdapter,
  VideoSourceResolver
} from './VideoPlaybackController';
import { Api26VideoPlayerAdapter } from './Api26VideoPlayerAdapter';
import { VideoPlaybackPhase } from './VideoPlaybackState';
import { VideoRepository } from 'data';
import { RepositoryVideoSourceResolver } from './RepositoryVideoSourceResolver';
import { takeVideoPlaybackContext, VideoPlaybackContext } from './VideoPlaybackHandoff';
import { window } from '@kit.ArkUI';
import { getAbilityContext } from '../entryability/AbilityContextHolder';
import { HarmonyVideoFullscreenTarget, VideoFullscreenController } from './VideoFullscreenController';

const CONTROLS_HIDE_DELAY_MS: number = 3000;
const videoFullscreen = new VideoFullscreenController();

@Component
export struct VideoPlaybackPage {
  contentId: string = '';
  sourceResolver: VideoSourceResolver | undefined = undefined;
  player: VideoPlayerAdapter | undefined = undefined;
  repository: VideoRepository | undefined = undefined;
  onBack: () => void = (): void => {};
  @State private viewState: VideoPlaybackPageViewState = {
    playback: { phase: VideoPlaybackPhase.IDLE, generation: 0, positionMs: 0, durationMs: 0 },
    message: '正在准备视频…'
  };
  @State private surfaceReady: boolean = false;
  @State private controlsVisible: boolean = true;
  @State private landscapeFullScreen: boolean = false;
  // 进度条本地交互位置：非空期间进度条显示该值，避免外部播放进度把滑块拽回（拖拽/点按跟手）。
  @State private scrubPositionMs: number | undefined = undefined;
  private seekInteractionId: number = 0;
  private lastSeekClickTargetMs: number = -1;
  private lastSeekClickAtMs: number = 0;
  @StorageProp('statusBarHeight') private statusBarHeightVp: number = 0;
  private readonly surfaceController: XComponentController = new XComponentController();
  private controller: VideoPlaybackController | undefined = undefined;
  private appeared: boolean = false;
  private surfaceId: string = '';
  private playbackContext: VideoPlaybackContext | undefined = undefined;
  private controlsHideTimerId: number = -1;

  aboutToAppear(): void {
    this.appeared = true;
    if (this.playbackContext === undefined) {
      this.playbackContext = takeVideoPlaybackContext(this.contentId);
    }
    this.activateWhenSurfaceReady();
  }

  aboutToDisappear(): void {
    this.appeared = false;
    this.clearControlsHideTimer();
    this.restoreOrientationDisplay();
    this.releaseController();
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      XComponent({ id: 'video_surface', type: XComponentType.SURFACE, controller: this.surfaceController })
        .id('video_surface')
        .width('100%')
        .height('100%')
        .onLoad((): void => this.onSurfaceReady())
        .onDestroy((): void => this.onSurfaceDestroyed())
        .onClick((): void => this.toggleControls())
      if (!this.surfaceReady) {
        Text('正在初始化视频画面')
          .id('video_surface_placeholder')
          .fontSize($r('app.float.body_font_size'))
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .padding($r('app.float.card_padding'))
          .align(Alignment.Center)
      }

      if (this.controlsVisible) {
        Column() {
          Row({ space: $r('app.float.spacing_small') }) {
            Blank()
            // 视频覆盖层保留自管工具栏与实色暗底（保证任意画面上可读），
            // 但轮廓与尺寸对齐顶栏统一规则：可见 40vp、图标 20vp。
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph(this.landscapeFullScreen
                ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
                : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                .fontSize(TOP_BAR_ICON_FONT_SIZE)
                .fontColor([Color.White])
            }
              .width(TOP_BAR_BUTTON_DIAMETER_VP)
              .height(TOP_BAR_BUTTON_DIAMETER_VP)
              .id('video_fullscreen')
              .padding(0)
              .backgroundColor('#80000000')
              .accessibilityText(this.landscapeFullScreen ? '退出横屏全屏' : '横屏全屏')
              .onClick((): void => this.toggleLandscapeFullScreen())
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(TOP_BAR_ICON_FONT_SIZE)
                .fontColor([Color.White])
            }
              .width(TOP_BAR_BUTTON_DIAMETER_VP)
              .height(TOP_BAR_BUTTON_DIAMETER_VP)
              .id('video_back')
              .padding(0)
              .backgroundColor('#80000000')
              .accessibilityText('退出播放')
              .onClick((): void => this.closePlayer())
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: Math.max(this.statusBarHeightVp, 0) + 12 })

          Blank()

          Row({ space: $r('app.float.spacing_small') }) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph(this.viewState.playback.phase === VideoPlaybackPhase.PLAYING
                ? $r('sys.symbol.pause') : $r('sys.symbol.play_fill'))
                .fontSize(24)
                .fontColor([Color.White])
            }
              .id('video_playback_toggle')
              .width(44)
              .height(44)
              .padding(0)
              .backgroundColor(Color.Transparent)
              .enabled(this.canTogglePlayback())
              .accessibilityText(this.playButtonLabel())
              .onClick((): void => this.togglePlayback())
            if (this.viewState.playback.durationMs > 0) {
              Slider({
                value: this.scrubPositionMs ?? this.viewState.playback.positionMs,
                min: 0,
                max: this.viewState.playback.durationMs,
                step: 100
              })
                .id('video_playback_seek')
                .layoutWeight(1)
                .enabled(this.canSeek())
                .onChange((value: number, mode: SliderChangeMode): void => this.onSeekChanged(value, mode))
              Text(`${this.formatDuration(this.scrubPositionMs ?? this.viewState.playback.positionMs)} / ${this.formatDuration(this.viewState.playback.durationMs)}`)
                .id('video_playback_progress')
                .fontSize($r('app.float.secondary_font_size'))
                .fontColor(Color.White)
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)
          .width('100%')
          .padding({ left: 12, right: 16, top: 6, bottom: 6 })
          .margin({ left: 12, right: 12, bottom: 12 })
          .backgroundColor('#80000000')
          .borderRadius(24)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.showPlaybackMessage()) {
        Text(this.viewState.message)
          .id('video_playback_status')
          .fontSize($r('app.float.body_font_size'))
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .padding({ left: 20, right: 20, top: 10, bottom: 10 })
          .backgroundColor('#80000000')
          .borderRadius(10)
          .align(Alignment.Center)
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)
  }

  private togglePlayback(): void {
    if (this.viewState.playback.phase === VideoPlaybackPhase.PLAYING) {
      this.controller?.pause();
      return;
    }
    this.controller?.play();
  }

  // 进度条交互：拖拽期间本地跟随手指位置（避免被外部进度更新拽回），
  // 抬手或点按轨道时提交一次 seek，并保持显示目标位置直到 seek 写回，
  // 修复“点进度条没反应/滑块回跳”的问题；任何交互都会重置控制条自动隐藏计时。
  private onSeekChanged(value: number, mode: SliderChangeMode): void {
    this.showControls();
    const targetMs = Math.floor(value);
    if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
      this.seekInteractionId += 1;
      this.lastSeekClickTargetMs = -1;
      this.scrubPositionMs = targetMs;
      return;
    }
    // 点按可能同时产生 Click 和 End，只忽略与刚才点按成对的 End。
    const now = Date.now();
    if (mode === SliderChangeMode.End && targetMs === this.lastSeekClickTargetMs &&
      now - this.lastSeekClickAtMs < 500) {
      this.lastSeekClickTargetMs = -1;
      return;
    }
    const controller = this.controller;
    if (controller === undefined) {
      this.scrubPositionMs = undefined;
      return;
    }
    this.lastSeekClickTargetMs = mode === SliderChangeMode.Click ? targetMs : -1;
    this.lastSeekClickAtMs = now;
    const interactionId = ++this.seekInteractionId;
    this.scrubPositionMs = targetMs;
    controller.seek(targetMs).then((): void => {
      if (interactionId === this.seekInteractionId) {
        this.scrubPositionMs = undefined;
      }
    });
  }

  private toggleControls(): void {
    this.controlsVisible = !this.controlsVisible;
    if (this.controlsVisible) {
      this.scheduleControlsHide();
    } else {
      this.clearControlsHideTimer();
    }
  }

  private showControls(): void {
    this.controlsVisible = true;
    this.scheduleControlsHide();
  }

  private scheduleControlsHide(): void {
    this.clearControlsHideTimer();
    if (this.viewState.playback.phase !== VideoPlaybackPhase.PLAYING) {
      return;
    }
    this.controlsHideTimerId = setTimeout((): void => {
      this.controlsHideTimerId = -1;
      if (this.viewState.playback.phase === VideoPlaybackPhase.PLAYING) {
        this.controlsVisible = false;
      }
    }, CONTROLS_HIDE_DELAY_MS);
  }

  private clearControlsHideTimer(): void {
    if (this.controlsHideTimerId >= 0) {
      clearTimeout(this.controlsHideTimerId);
      this.controlsHideTimerId = -1;
    }
  }

  private toggleLandscapeFullScreen(): void {
    this.showControls();
    if (this.landscapeFullScreen) {
      this.restoreOrientationDisplay();
      return;
    }
    const mainWindow = getAbilityContext()?.windowStage?.getMainWindowSync();
    if (mainWindow === undefined) {
      return;
    }
    this.landscapeFullScreen = true;
    videoFullscreen.enter(new HarmonyVideoFullscreenTarget(mainWindow), window.Orientation.LANDSCAPE)
      .catch((_error: Object): void => {});
  }

  private restoreOrientationDisplay(): void {
    if (!this.landscapeFullScreen) {
      return;
    }
    this.landscapeFullScreen = false;
    videoFullscreen.exit().catch((_error: Object): void => {});
  }

  private closePlayer(): void {
    // 立即退出页面；方向与系统栏恢复由 aboutToDisappear 异步处理。
    // 不再串在窗口 API promise 链后，避免 promise 卡住导致关闭按钮失效。
    this.onBack();
  }

  private onSurfaceReady(): void {
    const surfaceId = this.surfaceController.getXComponentSurfaceId();
    if (surfaceId.length === 0) {
      return;
    }
    this.surfaceId = surfaceId;
    this.surfaceReady = true;
    this.activateWhenSurfaceReady();
  }

  private onSurfaceDestroyed(): void {
    this.surfaceReady = false;
    this.surfaceId = '';
    this.releaseController();
  }

  private activateWhenSurfaceReady(): void {
    if (!this.appeared || !this.surfaceReady || this.controller !== undefined) {
      return;
    }
    const sourceResolver = this.resolveSourceResolver();
    const player = this.player ?? new Api26VideoPlayerAdapter(this.surfaceId);
    this.controller = new VideoPlaybackController(sourceResolver, player, (state: VideoPlaybackPageViewState): void => {
      const previousPhase = this.viewState.playback.phase;
      this.viewState = state;
      if (state.playback.phase === VideoPlaybackPhase.PLAYING) {
        if (previousPhase !== VideoPlaybackPhase.PLAYING) {
          this.scheduleControlsHide();
        }
      } else {
        this.clearControlsHideTimer();
        this.controlsVisible = true;
      }
    });
    this.controller.activate(this.contentId);
  }

  private resolveSourceResolver(): VideoSourceResolver {
    if (this.sourceResolver !== undefined) {
      return this.sourceResolver;
    }
    if (this.repository !== undefined && this.playbackContext !== undefined) {
      return new RepositoryVideoSourceResolver(this.repository, this.playbackContext);
    }
    return new UnavailableVideoSourceResolver();
  }

  private releaseController(): void {
    this.seekInteractionId += 1;
    this.scrubPositionMs = undefined;
    this.lastSeekClickTargetMs = -1;
    this.controller?.deactivate();
    this.controller = undefined;
  }

  private playButtonLabel(): string {
    return this.viewState.playback.phase === VideoPlaybackPhase.PLAYING ? '暂停' : '播放';
  }

  private canTogglePlayback(): boolean {
    return this.viewState.playback.phase === VideoPlaybackPhase.READY ||
      this.viewState.playback.phase === VideoPlaybackPhase.PLAYING ||
      this.viewState.playback.phase === VideoPlaybackPhase.PAUSED;
  }

  private canSeek(): boolean {
    return this.viewState.playback.phase === VideoPlaybackPhase.PLAYING ||
      this.viewState.playback.phase === VideoPlaybackPhase.PAUSED ||
      this.viewState.playback.phase === VideoPlaybackPhase.READY;
  }

  private showPlaybackMessage(): boolean {
    return this.viewState.playback.phase === VideoPlaybackPhase.IDLE ||
      this.viewState.playback.phase === VideoPlaybackPhase.PREPARING ||
      this.viewState.playback.phase === VideoPlaybackPhase.ERROR;
  }

  private formatDuration(value: number): string {
    const totalSeconds = Math.floor(value / 1000);
    const minutes = Math.floor(totalSeconds / 60);
    const seconds = totalSeconds % 60;
    return `${minutes}:${seconds < 10 ? '0' : ''}${seconds}`;
  }
}
