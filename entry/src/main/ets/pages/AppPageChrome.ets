/**
 * 全应用页面壳的基础构件。
 *
 * 页面只传递语义（标题、状态、尾部文本和操作），颜色、间距和可访问性保持一致，
 * 避免各业务页继续复制一套标题行、空态和设置导航行。
 */
import { DEFAULT_THEME_COLOR, onThemeColor } from 'data';
import { ComponentContent, UIContext } from '@kit.ArkUI';
import { performConfirmHaptic } from '../platform/HapticFeedback';
import {
  TOP_BAR_AREA_HEIGHT_VP,
  topBarFeedStartOffsetVp,
  topBarStartOffsetVp
} from '../common/style/TopBarMaterial';

export enum AppPageStatusKind {
  LOADING = 'loading',
  EMPTY = 'empty',
  ERROR = 'error'
}

/**
 * 悬浮标题栏让位高度（状态栏 + 标题栏占位）。
 *
 * 统一约定（覆盖式顶栏，2026-09-23 起）：页面内容容器**不设** top padding，滚动视口
 * 一直延伸到屏幕顶端，滚动内容因此能穿过玻璃标题栏形成沉浸光感；首屏内容的起始
 * 位置改由滚动容器的 `.contentStartOffset(FLOATING_TITLE_BAR_OFFSET)` 内缩——未滚动
 * 时内容仍从标题栏下沿开始，滚起来后才从标题栏后面穿过。
 *
 * 不要把让位写回内容容器的 top padding：那会把整个滚动视口压到标题栏下方，内容
 * 永远到不了标题栏后面（详情页改造前的表现，dumpLayout 实测 List top ≈ 标题栏底）。
 *
 * 带下拉刷新的页面同样适用：下拉只发生在列表处于顶部（未滚动）时，此刻标题栏走
 * originalStyle 的透明底，Refresh 指示圆圈不会被滚动态白纱遮住，因此 Refresh 的
 * offset/friction 无需为让位做补偿。
 */
export const FLOATING_TITLE_BAR_OFFSET: number = 94;

/** HDS 标题栏内容区域高度（vp）：首屏让位 = 状态栏高度 + 该值；取自共享顶栏几何。 */
export const ROOT_TITLE_BAR_CONTENT_HEIGHT: number = TOP_BAR_AREA_HEIGHT_VP;

/** 当前状态栏高度（vp）：由 AppShell 广播，读数未就绪时按 0 处理（走 94vp 下限）。 */
function currentStatusBarHeightVp(): number {
  const statusBar: number = AppStorage.get<number>('statusBarHeightVp') ?? 0;
  return statusBar > 0 ? statusBar : 0;
}

/**
 * 顶栏让位高度（vp）：状态栏高度 + 顶栏内容区域高度（56vp），并按 94vp 下限兜底。
 *
 * 根顶栏已按华为官方样例改成「透明底 + HDS 自带滚动模糊」，玻璃只在标题栏自身
 * 高度内生效，因此让位不再跟随标题栏下方那段模糊蒙层（maskExtraHeight，默认
 * 32vp），内容可以像系统应用一样紧贴顶栏下沿。
 */
export function floatingTitleBarOffset(): number {
  return topBarStartOffsetVp(currentStatusBarHeightVp());
}

/**
 * 信息流首屏让位的上浮量（vp）：标题栏自身的 56vp 里只有居中搜索胶囊，
 * 整段都让给内容会让首屏卡片明显低于华为官方应用的信息流。上浮这一段后
 * 首个条目贴住胶囊下沿，滚动穿透与回顶让位都不受影响。
 */
export const FEED_TOP_CONTENT_OVERLAP_VP: number = 10;

/** 信息流首个内容条目的让位高度（vp）：标题栏下沿再上浮上一条的幅度。 */
export function feedTopContentInset(): number {
  return topBarFeedStartOffsetVp(currentStatusBarHeightVp(), FEED_TOP_CONTENT_OVERLAP_VP);
}

/**
 * 分割线模式信息流条目的左右内边距（vp）：信息流容器自身已有 page_padding（12vp），
 * 这里补到 20vp，与详情页正文两侧留白（readerHorizontalPaddingVp）对齐——分割线样式
 * 没有卡面，再按卡片的 card_padding 内缩会让两侧空白明显大于正文页。
 * 卡片模式仍用 card_padding，保持卡面内的呼吸留白。
 */
export const FEED_DIVIDER_ITEM_HORIZONTAL_PADDING_VP: number = 8;

const FEED_RING_SIZE_VP: number = 30;
// LoadingProgress 为拖尾留有内边距：30vp 布局下主体约 19vp。仅放大绘制，不改变占位和圆心。
const FEED_SPINNER_SCALE: number = 1.6;

/** 加载更多时给悬浮底栏及系统手势区留出空间，圆圈完整停在底栏上方。 */
@Component
export struct FeedLoadMoreIndicator {
  elementId: string = '';
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  @StorageProp('bottomRectHeight') private bottomRectHeightVp: number = 0;

  build() {
    Column() {
      LoadingProgress()
        .id(this.elementId)
        .width(FEED_RING_SIZE_VP)
        .height(FEED_RING_SIZE_VP)
        .color(this.resolvedThemeColor)
        .scale({ x: FEED_SPINNER_SCALE, y: FEED_SPINNER_SCALE })
        .transition(TransitionEffect.asymmetric(
          TransitionEffect.opacity(0).combine(TransitionEffect.scale({ x: 0.75, y: 0.75 }))
            .animation({ duration: 160, curve: Curve.EaseOut }),
          TransitionEffect.opacity(0).animation({ duration: 120, curve: Curve.EaseIn })))
    }
    .width('100%')
    // 只对圆环做转场，布局不随动画缩放；底栏上方和卡片下方各留 16vp。
    .padding({ top: 16, bottom: 64 + Math.max(0, this.bottomRectHeightVp) + 16 })
  }
}

@Component
export struct AppPageHeader {
  /** 当前生效主题色（AppShell 广播），驱动标题栏动作按钮强调色。 */
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  title: string = '';
  actionLabel: string = '';
  actionId: string = '';
  actionEnabled: boolean = true;
  actionAccessibilityText: string = '';
  onAction: () => void = (): void => {
  };

  build() {
    Row({ space: $r('app.float.spacing_small') }) {
      Text(this.title)
        .fontSize($r('app.float.heading_font_size'))
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.primary_text'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.actionLabel.length > 0) {
        Button(this.actionLabel)
          .id(this.actionId)
          .fontSize($r('app.float.body_font_size'))
          .fontColor(onThemeColor(this.resolvedThemeColor))
          .backgroundColor(this.resolvedThemeColor)
          .enabled(this.actionEnabled)
          .accessibilityText(this.actionAccessibilityText.length > 0 ? this.actionAccessibilityText : this.actionLabel)
          .onClick((): void => this.onAction())
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct AppPageStatusPanel {
  kind: AppPageStatusKind = AppPageStatusKind.LOADING;
  message: string = '';
  testId: string = '';
  actionLabel: string = '';
  actionId: string = '';
  actionAccessibilityText: string = '';
  onAction: () => void = (): void => {
  };
  /** 当前生效主题色（AppShell 启动时广播），驱动加载指示器颜色。 */
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;

  build() {
    Column({ space: $r('app.float.spacing_medium') }) {
      if (this.kind === AppPageStatusKind.LOADING) {
        LoadingProgress()
          .width(40)
          .height(40)
          .color(this.resolvedThemeColor)
          .accessibilityText('正在加载')
      }
      Text(this.message)
        .fontSize($r('app.float.body_font_size'))
        .fontColor($r('app.color.secondary_text'))
        .textAlign(TextAlign.Center)
        .width('100%')
      if (this.actionLabel.length > 0) {
        Button(this.actionLabel)
          .id(this.actionId)
          .fontSize($r('app.float.body_font_size'))
          .fontColor(onThemeColor(this.resolvedThemeColor))
          .backgroundColor(this.resolvedThemeColor)
          .accessibilityText(this.actionAccessibilityText.length > 0 ? this.actionAccessibilityText : this.actionLabel)
          .onClick((): void => this.onAction())
      }
    }
    .id(this.testId)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .width('100%')
    .layoutWeight(1)
  }
}

@Component
export struct AppNavigationRow {
  title: string = '';
  description: string = '';
  trailingText: string = '';
  testId: string = '';
  rowAccessibilityText: string = '';
  grouped: boolean = false;
  showLeadingIcon: boolean = false;
  leadingIcon: Resource = $r('sys.symbol.circle');
  leadingIconIsMedia: boolean = false;
  onRowClick: () => void = (): void => {
  };

  build() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: $r('app.float.spacing_medium') }) {
        if (this.showLeadingIcon) {
          if (this.leadingIconIsMedia) {
            Image(this.leadingIcon)
              .width(24)
              .height(24)
              .fillColor($r('app.color.primary_text'))
              .objectFit(ImageFit.Contain)
          } else {
            SymbolGlyph(this.leadingIcon)
              .fontSize(24)
              .fontColor([$r('app.color.primary_text')])
          }
        }
        Column({ space: $r('app.float.spacing_xsmall') }) {
          Text(this.title)
            .fontSize($r('app.float.body_font_size'))
            .fontColor($r('app.color.primary_text'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.description.length > 0) {
            Text(this.description)
              .fontSize($r('app.float.secondary_font_size'))
              .fontColor($r('app.color.secondary_text'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.trailingText.length > 0) {
          Text(this.trailingText)
            .fontSize($r('app.float.secondary_font_size'))
            .fontColor($r('app.color.secondary_text'))
            .maxLines(1)
        }
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(16)
          .fontColor([$r('app.color.secondary_text')])
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .id(this.testId)
    .width('100%')
    .padding($r('app.float.card_padding'))
    .backgroundColor(this.grouped ? Color.Transparent : $r('app.color.surface_background'))
    // 分组只决定静态底色，单行按压反馈始终使用圆角矩形。
    .borderRadius($r('app.float.card_radius'))
    .accessibilityText(this.rowAccessibilityText.length > 0 ? this.rowAccessibilityText : this.title)
    .onClick((): void => this.onRowClick())
  }
}

const PULL_RING_START_VP: number = 24;

/** 偏移只驱动圆环，不让整个列表或 ComponentContent 每帧重建。 */
@Observed
export class FeedPullDownIndicatorOptions {
  topInset: number = 0;
  distance: number = 0;
  spinning: boolean = false;
}

/** 从顶栏下沿（占位式页面为 0）起算，只跟随下拉间隙的一半，不改变列表布局。 */
@Component
struct FeedPullDownIndicatorView {
  /**
   * 主题色必须经 @StorageProp 订阅，不能在 feedPullDownIndicator 里直读 AppStorage：
   * 按值传参的 @Builder 只在首次渲染时求值、之后 params 不变就不再重算，而首次渲染时机
   * 各页签不同——首页是启动那一帧就渲染的（此时 AppShell 的 restoreThemeColor 仍在异步
   * 等待，生效色还是默认知乎蓝），圆圈因此永久停在默认色；其余页签首次渲染发生在主题
   * 恢复之后，看起来才"正常"（2026-09-25 主页下拉刷新不跟随主题色的根因）。
   */
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  @ObjectLink motion: FeedPullDownIndicatorOptions;

  private reveal(): number {
    return Math.max(0, Math.min(1, (this.motion.distance - PULL_RING_START_VP) / 40));
  }

  private ringScale(): number {
    return 0.65 + 0.35 * this.reveal();
  }

  build() {
    Column() {
      // Refresh 收起后仍可能绘制子节点，不能只依赖父容器裁剪。
      if (this.motion.distance > PULL_RING_START_VP) {
        if (this.motion.spinning) {
          LoadingProgress()
            .width(FEED_RING_SIZE_VP).height(FEED_RING_SIZE_VP)
            .color(this.resolvedThemeColor)
            .scale({ x: FEED_SPINNER_SCALE, y: FEED_SPINNER_SCALE })
        } else {
          Progress({ value: Math.min(this.motion.distance, PULL_REFRESH_TRIGGER_OFFSET_VP),
            total: PULL_REFRESH_TRIGGER_OFFSET_VP, type: ProgressType.Ring })
            .width(FEED_RING_SIZE_VP).height(FEED_RING_SIZE_VP)
            .style({ strokeWidth: 2.5, enableSmoothEffect: false })
            .color(this.resolvedThemeColor)
            .backgroundColor(Color.Transparent)
        }
      }
    }
    .id('feed_pull_indicator')
    .width('100%')
    .opacity(this.reveal())
    .scale({ x: this.ringScale(), y: this.ringScale() })
    .translate({ y: this.motion.topInset + (this.motion.distance - FEED_RING_SIZE_VP) / 2 })
    .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * Refresh 的 refreshingContent 要求 ComponentContent，故经文件级 @Builder 包一层；
 * 主题色与展开态由 FeedPullDownIndicatorView 自己订阅/接收，不依赖这里的求值时机。
 */
@Builder
export function feedPullDownIndicator(options: FeedPullDownIndicatorOptions) {
  FeedPullDownIndicatorView({ motion: options })
}

/**
 * 下拉间隙的空占位（Refresh 的 builder）。
 *
 * Refresh 不指定 builder 时会画系统默认的圆形箭头（形似“刷新”图标），任何下拉——包括
 * 未达刷新阈值、以及拉到顶回弹后再次下滑——都会出现，松手即消失，容易被误认为正在
 * 刷新但内容没变。用空占位替换默认箭头，由 refreshingContent 绘制跟手进度，松手刷新才旋转。
 */
@Builder
export function pullDownRefreshPlaceholder() {
}

/**
 * 触发下拉刷新所需的下拉距离（vp）：远大于普通回弹的越界量，需明显下拉才会刷新。
 * 替代已废弃的 Refresh offset（其语义是下拉起点距组件顶部距离，且被钳到 64vp）。
 */
export const PULL_REFRESH_TRIGGER_OFFSET_VP: number = 112;

/** 下拉跟手比例：固定 0.8，避免动态衰减让“轻拉也够阈值”。替代已废弃的 friction。 */
export const PULL_REFRESH_PULL_DOWN_RATIO: number = 0.8;

/**
 * 手势和程序化刷新共用同一个指示器。松手后沿用旋转样式，直至间隙收起，避免回弹时闪回进度环。
 */
export class FeedPullDownIndicatorHost {
  private readonly content: ComponentContent<FeedPullDownIndicatorOptions>;
  private readonly motion: FeedPullDownIndicatorOptions = new FeedPullDownIndicatorOptions();
  private confirmed: boolean = false;

  constructor(uiContext: UIContext, topInset: number) {
    this.motion.topInset = topInset;
    this.content = new ComponentContent(uiContext, wrapBuilder(feedPullDownIndicator), this.motion);
  }

  /** 传给 Refresh 的 refreshingContent。 */
  view(): ComponentContent<FeedPullDownIndicatorOptions> {
    return this.content;
  }

  onOffsetChange(distance: number): void {
    this.motion.distance = Math.max(0, distance);
    if (distance <= 0) {
      this.confirmed = false;
      this.motion.spinning = false;
    }
  }

  onStateChange(status: RefreshStatus, eligible: boolean = true): void {
    if (status === RefreshStatus.OverDrag && eligible && !this.confirmed) {
      this.confirmed = true;
      performConfirmHaptic();
    } else if (status === RefreshStatus.Refresh) {
      this.motion.spinning = true;
    } else if (status === RefreshStatus.Inactive) {
      this.onOffsetChange(0);
    }
  }

  setRefreshing(refreshing: boolean): void {
    // 程序化刷新可能在间隙展开前已结束，不把旋转状态留给下一次拖动。
    if (refreshing || this.motion.distance === 0) {
      this.motion.spinning = refreshing;
    }
  }

  dispose(): void {
    this.content.dispose();
  }
}
