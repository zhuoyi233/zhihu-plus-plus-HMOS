// 从「探头」原稿提取静态路径。只对已加载的图层做变换，不在播放时切换图源。
@Component
export struct LaunchMotion {
  @Prop side: number = 0;
  onDone: () => void = () => {};
  private started: boolean = false;
  @State private rise: number = 0.45;
  @State private headScale: number = 0.84;
  @State private leftScale: number = 0;
  @State private rightScale: number = 0;
  @State private eyeScale: number = 1;

  private play(): void {
    if (this.started) { return; }
    this.started = true;
    const ui = this.getUIContext();
    ui.keyframeAnimateTo({}, [
      { duration: 280, curve: Curve.EaseOut, event: () => {
        this.rise = -0.025;
        this.headScale = 1.025;
      } },
      { duration: 125, curve: Curve.EaseInOut, event: () => {
        this.rise = 0.008;
        this.headScale = 0.993;
      } },
      { duration: 100, curve: Curve.EaseOut, event: () => {
        this.rise = 0;
        this.headScale = 1;
      } }
    ]);
    ui.keyframeAnimateTo({ delay: 95 }, [
      { duration: 205, curve: Curve.EaseInOut, event: () => { this.leftScale = 1.09; } },
      { duration: 130, curve: Curve.EaseOut, event: () => { this.leftScale = 1; } }
    ]);
    ui.keyframeAnimateTo({ delay: 155 }, [
      { duration: 205, curve: Curve.EaseInOut, event: () => { this.rightScale = 1.09; } },
      { duration: 130, curve: Curve.EaseOut, event: () => { this.rightScale = 1; } }
    ]);
    ui.keyframeAnimateTo({ delay: 510, onFinish: () => this.onDone() }, [
      { duration: 85, curve: Curve.EaseInOut, event: () => { this.eyeScale = 0.105; } },
      { duration: 105, curve: Curve.EaseInOut, event: () => { this.eyeScale = 1; } }
    ]);
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Image($r('app.media.launch_plus_left'))
        .syncLoad(true).width('100%').height('100%')
        .scale({ x: this.leftScale, y: this.leftScale, centerX: '15.6%', centerY: '48.4%' })
      Image($r('app.media.launch_plus_right'))
        .syncLoad(true).width('100%').height('100%')
        .scale({ x: this.rightScale, y: this.rightScale, centerX: '48.4%', centerY: '15.6%' })
      Stack() {
        Image($r('app.media.launch_head'))
          .syncLoad(true).width('100%').height('100%')
        Image($r('app.media.launch_eyes'))
          .syncLoad(true).width('100%').height('100%')
          .scale({ x: 1, y: this.eyeScale, centerY: '71.5%' })
      }
      .width('100%').height('100%')
      .scale({ x: this.headScale, y: this.headScale, centerX: '53.6%', centerY: '89.4%' })
      .translate({ y: this.rise * this.side })
      // 原稿 viewBox 为 76 76 463 463，探头遮罩底边固定在 y=490。
      Row().width('100%').height(this.side * 49 / 463)
        .backgroundColor($r('app.color.start_window_background'))
    }
    .width(this.side).height(this.side)
    .clip(true)
    .onVisibleAreaChange([0], (visible: boolean) => {
      if (visible) { this.play(); }
    })
  }
}
