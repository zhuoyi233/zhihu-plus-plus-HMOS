import { DEFAULT_THEME_COLOR, PeopleContentSection, themeColorContainerColor } from 'data';
import { HarmonyOSCapabilities } from '../common/platform/HarmonyOSCapabilities';
import { materialCanvas } from './components/MaterialCanvas';
import { peopleTitleText, PeopleTitleState } from './PeopleTitleBar';
import { PeopleTabsLayout, PeopleTabsState, peopleTabsInTitleBar, requestPeopleSection,
  resolvePeopleTabsLayout } from './PeopleContentTabsState';

/** 三处复用同一控件与选中状态：资料下方、窄窗悬浮、宽窗顶栏中央。 */
@Component
export struct PeopleContentTabs {
  personId: string = '';
  @Prop presentation: string = 'inline';
  @Prop viewportWidthVp: number = 0;
  @StorageProp('peopleContentTabsStates') private states: PeopleTabsState[] = [];
  @StorageProp('resolvedThemeColor') private resolvedThemeColor: string = DEFAULT_THEME_COLOR;
  @StorageProp('systemFontSizeScale') private fontScale: number = 1;

  private layout(): PeopleTabsLayout {
    return resolvePeopleTabsLayout(this.viewportWidthVp, this.fontScale);
  }

  private selected(section: PeopleContentSection): boolean {
    return (this.states.find((state: PeopleTabsState): boolean => state.id === this.personId)?.selected
      ?? PeopleContentSection.ANSWERS) === section;
  }

  @Builder
  private tab(label: string, section: PeopleContentSection) {
    Button(label, { type: ButtonType.Capsule, stateEffect: true })
      .width(this.layout().buttonWidth)
      .height(this.layout().buttonHeight)
      .padding({ left: 12, right: 12 })
      .id(`people_content_tab_${section}`)
      .fontSize($r('app.float.body_font_size'))
      .fontWeight(this.selected(section) ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.selected(section) ? this.resolvedThemeColor : $r('app.color.primary_text'))
      .backgroundColor(this.selected(section) ? themeColorContainerColor(this.resolvedThemeColor) : Color.Transparent)
      .responseRegion({ x: 0, y: -4, width: '100%', height: this.layout().height })
      .accessibilitySelected(this.selected(section))
      .onClick((): void => requestPeopleSection(this.personId, section))
  }

  @Builder
  private tabs() {
    Scroll() {
      Row() {
        this.tab('回答', PeopleContentSection.ANSWERS)
        this.tab('文章', PeopleContentSection.ARTICLES)
        this.tab('动态', PeopleContentSection.ACTIVITIES)
      }
      .height(this.layout().buttonHeight)
    }
    .id('people_content_tabs')
    .width('100%')
    .height(this.layout().buttonHeight)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
  }

  private capsuleId(): string {
    if (this.presentation === 'floating') {
      return 'people_content_floating_capsule';
    }
    if (this.presentation === 'title') {
      return 'people_content_title_capsule';
    }
    return 'people_content_inline_capsule';
  }

  build() {
    // 资料下方、窄窗悬浮与宽窗顶栏统一使用沉浸光感玻璃胶囊：
    // 复用详情页/评论输入栏同款 HDS 材质画布，不支持沉浸材质的设备退回组件模糊 + 半透明底，
    // 避免呈现纯透明无玻璃质感或被实色底遮挡材质采样。
    Stack({ alignContent: Alignment.Center }) {
      if (HarmonyOSCapabilities.supportsImmersiveMaterial()) {
        materialCanvas(this.layout().width + 48, this.layout().height)
      } else {
        Row()
          .width('100%')
          .height(this.layout().height)
          .backgroundColor($r('app.color.root_chrome_glass_background'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THIN)
      }
      Row() {
        this.tabs()
      }
      .width('100%')
      .height(this.layout().height)
      .padding(4)
      .alignItems(VerticalAlign.Center)
    }
    .id(this.capsuleId())
    .width(this.layout().width)
    .height(this.layout().height)
    .borderRadius(this.layout().height / 2)
    .clip(true)
    .accessibilityText('个人主页内容栏目')
  }
}

/** 叠在 HDS 原生标题栏内；原生返回与更多菜单仍由 HDS 承载。 */
@Component
export struct PeopleTitleTabs {
  personId: string = '';
  @State private widthVp: number = 0;
  @StorageProp('peopleContentTabsStates') private states: PeopleTabsState[] = [];
  @StorageProp('peopleTitleStates') private titles: PeopleTitleState[] = [];
  @StorageProp('systemFontSizeScale') private fontScale: number = 1;

  build() {
    Stack({ alignContent: Alignment.Start }) {
      if (peopleTabsInTitleBar(this.states, this.personId)) {
        Text(peopleTitleText(this.titles, this.personId))
          .id('people_detail_page_title')
          .fontSize($r('app.float.heading_font_size'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.primary_text'))
          .width(Math.max(0, (this.widthVp - resolvePeopleTabsLayout(this.widthVp, this.fontScale).width) / 2 - 96))
          .height(48)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: 80 })
        Row() {
          PeopleContentTabs({ personId: this.personId, presentation: 'title', viewportWidthVp: this.widthVp })
        }
        .width('100%').height(48)
        .justifyContent(FlexAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
    .width('100%').height(48)
    .hitTestBehavior(HitTestMode.Transparent)
    .onAreaChange((_oldArea: Area, area: Area): void => {
      const width = Number(area.width);
      if (width > 0 && Math.abs(width - this.widthVp) > 0.5) { this.widthVp = width; }
    })
  }
}
