import { DEFAULT_THEME_COLOR, onThemeColor } from 'data';
import { GlassCapsule } from './MaterialCanvas';
import {
  playNextReading,
  readingPlaybackInfo,
  ReadingPlaybackInfo,
  showReadingPanel,
  stopReading,
  toggleReadingPlayback
} from '../ReadingPlayerRuntime';

/**
 * 连续朗读播放胶囊：与详情页底部悬浮操作胶囊同款玻璃材质，四个图标——主题色播放/暂停、详情（展开系统朗读面板）、
 * 下一条、停止。替代系统朗读控件的悬浮小窗（样式不可定制）。
 * 没有朗读会话时不渲染任何内容。
 */
@Component
export struct ReadingPlayerCapsule {
  @Prop useMaterial: boolean = true;
  @StorageProp('readingPlayerTick') private playerTick: number = 0;
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;

  /** 读取 tick 建立依赖：运行时状态不是可观察对象，靠 AppStorage 广播驱动刷新。 */
  private info(): ReadingPlaybackInfo {
    const _tick = this.playerTick;
    return readingPlaybackInfo();
  }

  build() {
    if (this.info().active) {
      GlassCapsule({ useMaterial: this.useMaterial }) {
        this.content()
      }
    }
  }

  @Builder
  private content() {
    Row({ space: 4 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph(this.info().playing ? $r('sys.symbol.pause') : $r('sys.symbol.play_fill'))
          .fontSize(16)
          .fontColor([onThemeColor(this.resolvedThemeColor)])
      }
      .id('reading_capsule_toggle')
      .width(36)
      .height(36)
      .backgroundColor(this.resolvedThemeColor)
      .accessibilityText(this.info().playing ? '暂停朗读' : '继续朗读')
      .onClick((): void => toggleReadingPlayback())

      Button({ type: ButtonType.Normal, stateEffect: false }) {
        SymbolGlyph($r('sys.symbol.line_3_horizontal'))
          .fontSize('20vp')
          .fontColor([$r('app.color.secondary_text')])
      }
      .id('reading_capsule_panel')
      .width(36)
      .height(36)
      .backgroundColor(Color.Transparent)
      .accessibilityText('展开朗读面板')
      .onClick((): void => showReadingPanel())

      Button({ type: ButtonType.Normal, stateEffect: false }) {
        SymbolGlyph($r('sys.symbol.forward_end_fill'))
          .fontSize('20vp')
          .fontColor([$r('app.color.secondary_text')])
      }
      .id('reading_capsule_next')
      .width(36)
      .height(36)
      .backgroundColor(Color.Transparent)
      .enabled(this.info().hasNext)
      .opacity(this.info().hasNext ? 1 : 0.35)
      .accessibilityText('下一条')
      .onClick((): void => playNextReading())

      Button({ type: ButtonType.Normal, stateEffect: false }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize('20vp')
          .fontColor([$r('app.color.secondary_text')])
      }
      .id('reading_capsule_stop')
      .width(36)
      .height(36)
      .backgroundColor(Color.Transparent)
      .accessibilityText('停止朗读')
      .onClick((): void => stopReading())
    }
    .alignItems(VerticalAlign.Center)
  }
}
