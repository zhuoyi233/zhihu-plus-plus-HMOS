/** start() 成功只表示系统接受了请求，须等本次首条的播放状态确认。 */
export class ReadingStartWatch {
  private timer: number = -1;
  private key: string = '';

  begin(key: string, onTimeout: () => void, timeoutMs: number = 10000): void {
    this.cancel();
    this.key = key;
    this.timer = setTimeout((): void => {
      this.timer = -1;
      this.key = '';
      onTimeout();
    }, timeoutMs);
  }

  confirm(key: string): void {
    if (key === this.key) {
      this.cancel();
    }
  }

  cancel(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.key = '';
  }
}
