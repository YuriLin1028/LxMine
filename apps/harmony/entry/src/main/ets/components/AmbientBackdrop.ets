import { image } from '@kit.ImageKit';
import { buffer } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { INK } from './Theme';

export function normalizeBgMode(mode: string): string {
  const m = (mode || 'cover').toLowerCase();
  return (m === 'contain' || m === 'stretch' || m === 'tile' || m === 'depth') ? m : 'cover';
}

/**
 * 统一自定义壁纸渲染层（播放页与非播放页共用）：
 * 支持 自动裁切(cover) / 完整适应(contain) / 拉伸铺满(stretch) / 无缝平铺(tile) / 景深虚化(depth) 五种显示模式，
 * 以及实时背景模糊（0..24vp）与画面缩放（100%..160%）。
 * 注意：统一通过 ImageKit 仅按等比 sampleSize 解码为 PixelMap（不传非等比 desiredSize / sourceSize），
 * 并关闭 ArkUI 二次 autoResize，确保 EXIF 方向与原图宽高比 100% 保真、自动模式绝不拉伸变形。
 */
@Component
export struct CustomWallpaperLayer {
  @Prop @Watch('onImageChanged') bgImage: string = '';
  @Prop @Watch('onTileDepChanged') bgMode: string = 'cover';
  @Prop bgBlur: number = 0;
  @Prop @Watch('onTileDepChanged') bgScale: number = 1.0;
  @Prop bgOpacity: number = 0.78;
  @State private mainPixelMap: image.PixelMap | null = null;
  @State private tilePixelMap: image.PixelMap | null = null;
  private mainBuildToken: number = 0;
  private lastMainSig: string = '';
  private tileBuildToken: number = 0;
  private tileDebounceTimer: number = -1;
  private lastTileSig: string = '';

  aboutToAppear(): void {
    this.scheduleMainRebuild();
    this.scheduleTileRebuild(true);
  }

  aboutToDisappear(): void {
    this.mainBuildToken++;
    this.tileBuildToken++;
    if (this.tileDebounceTimer !== -1) {
      clearTimeout(this.tileDebounceTimer);
      this.tileDebounceTimer = -1;
    }
    this.releaseMainPixelMap();
    this.releaseTilePixelMap();
  }

  private releaseMainPixelMap(): void {
    const old = this.mainPixelMap;
    this.mainPixelMap = null;
    this.lastMainSig = '';
    if (old) {
      old.release().catch(() => {});
    }
  }

  private releaseTilePixelMap(): void {
    const old = this.tilePixelMap;
    this.tilePixelMap = null;
    this.lastTileSig = '';
    if (old) {
      old.release().catch(() => {});
    }
  }

  private onImageChanged(): void {
    this.scheduleMainRebuild();
    this.onTileDepChanged();
  }

  private scheduleMainRebuild(): void {
    if (!this.bgImage) {
      this.mainBuildToken++;
      this.releaseMainPixelMap();
      return;
    }
    const sig = `${this.bgImage.length}:${this.bgImage.slice(0, 64)}:${this.bgImage.slice(-32)}`;
    if (sig === this.lastMainSig && this.mainPixelMap) return;
    this.buildMainPixelMap(this.bgImage, sig).catch(() => {});
  }

  private async buildMainPixelMap(src: string, sig: string): Promise<void> {
    const token = ++this.mainBuildToken;
    let imgSrc: image.ImageSource | null = null;
    let openedFile: fileIo.File | null = null;
    try {
      if (src.startsWith('data:')) {
        const comma = src.indexOf(',');
        const b64 = comma >= 0 ? src.slice(comma + 1) : src;
        const buf = buffer.from(b64, 'base64');
        const ab = buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.length);
        imgSrc = image.createImageSource(ab);
      } else if (src.startsWith('file://')) {
        const path = decodeURIComponent(src.slice(7));
        openedFile = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
        imgSrc = image.createImageSource(openedFile.fd);
      } else {
        return;
      }
      const info = await imgSrc.getImageInfo();
      if (token !== this.mainBuildToken) return;
      const natW = Math.max(1, info.size?.width ?? 1);
      const natH = Math.max(1, info.size?.height ?? 1);
      const natLongest = Math.max(natW, natH);
      let sample = 1;
      while (natLongest / (sample * 2) >= 1920 && sample < 8) {
        sample *= 2;
      }
      // 仅使用等比 sampleSize 解码，ImageKit 原生应用 EXIF 旋转且严格保持原始宽高比
      const pm = await imgSrc.createPixelMap({ editable: false, sampleSize: sample });
      if (token !== this.mainBuildToken) {
        pm.release().catch(() => {});
        return;
      }
      const prev = this.mainPixelMap;
      this.mainPixelMap = pm;
      this.lastMainSig = sig;
      if (prev && prev !== pm) {
        prev.release().catch(() => {});
      }
    } catch (_) {
    } finally {
      if (imgSrc) {
        imgSrc.release().catch(() => {});
      }
      if (openedFile) {
        try { fileIo.closeSync(openedFile); } catch (_) {}
      }
    }
  }

  private onTileDepChanged(): void {
    if (this.mode() !== 'tile' || !this.bgImage) {
      this.tileBuildToken++;
      if (this.tileDebounceTimer !== -1) {
        clearTimeout(this.tileDebounceTimer);
        this.tileDebounceTimer = -1;
      }
      if (this.tilePixelMap) this.releaseTilePixelMap();
      return;
    }
    this.scheduleTileRebuild(false);
  }

  private scheduleTileRebuild(immediate: boolean): void {
    if (this.mode() !== 'tile' || !this.bgImage) return;
    const targetPx = Math.max(120, Math.min(720, Math.round(vp2px(150 * this.scaleVal()))));
    const sig = `${this.bgImage.length}:${this.bgImage.slice(0, 64)}:${this.bgImage.slice(-32)}:${targetPx}`;
    if (sig === this.lastTileSig && this.tilePixelMap) return;
    if (this.tileDebounceTimer !== -1) {
      clearTimeout(this.tileDebounceTimer);
      this.tileDebounceTimer = -1;
    }
    if (immediate) {
      this.buildTilePixelMap(this.bgImage, targetPx, sig).catch(() => {});
    } else {
      this.tileDebounceTimer = setTimeout(() => {
        this.tileDebounceTimer = -1;
        this.buildTilePixelMap(this.bgImage, targetPx, sig).catch(() => {});
      }, 60);
    }
  }

  private async buildTilePixelMap(src: string, targetLongestPx: number, sig: string): Promise<void> {
    const token = ++this.tileBuildToken;
    let imgSrc: image.ImageSource | null = null;
    let openedFile: fileIo.File | null = null;
    try {
      if (src.startsWith('data:')) {
        const comma = src.indexOf(',');
        const b64 = comma >= 0 ? src.slice(comma + 1) : src;
        const buf = buffer.from(b64, 'base64');
        const ab = buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.length);
        imgSrc = image.createImageSource(ab);
      } else if (src.startsWith('file://')) {
        const path = decodeURIComponent(src.slice(7));
        openedFile = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
        imgSrc = image.createImageSource(openedFile.fd);
      } else {
        return;
      }
      const info = await imgSrc.getImageInfo();
      if (token !== this.tileBuildToken) return;
      const natW = Math.max(1, info.size?.width ?? 1);
      const natH = Math.max(1, info.size?.height ?? 1);
      const natLongest = Math.max(natW, natH);
      let sample = 1;
      while (natLongest / (sample * 2) >= targetLongestPx * 1.5 && sample < 16) {
        sample *= 2;
      }
      const pm = await imgSrc.createPixelMap({ editable: true, sampleSize: sample });
      if (token !== this.tileBuildToken) {
        pm.release().catch(() => {});
        return;
      }
      const pmInfo = await pm.getImageInfo();
      const curW = Math.max(1, pmInfo.size?.width ?? 1);
      const curH = Math.max(1, pmInfo.size?.height ?? 1);
      // 严格按单一等比因子缩放 X/Y，完整保留原图 EXIF 方向与真实长宽比
      const ratio = targetLongestPx / Math.max(curW, curH);
      if (Math.abs(ratio - 1) > 0.02) {
        await pm.scale(ratio, ratio);
      }
      if (token !== this.tileBuildToken) {
        pm.release().catch(() => {});
        return;
      }
      const prev = this.tilePixelMap;
      this.tilePixelMap = pm;
      this.lastTileSig = sig;
      if (prev && prev !== pm) {
        prev.release().catch(() => {});
      }
    } catch (_) {
    } finally {
      if (imgSrc) {
        imgSrc.release().catch(() => {});
      }
      if (openedFile) {
        try { fileIo.closeSync(openedFile); } catch (_) {}
      }
    }
  }

  private mode(): string {
    return normalizeBgMode(this.bgMode);
  }
  private blurVal(): number {
    return Math.max(0, Math.min(24, Number.isFinite(this.bgBlur) ? this.bgBlur : 0));
  }
  private scaleVal(): number {
    return Math.max(1.0, Math.min(1.6, Number.isFinite(this.bgScale) ? this.bgScale : 1.0));
  }
  private bleedScale(): number {
    const b = this.blurVal();
    return b > 0 ? (1 + b * 0.0045) : 1;
  }
  private effOpacity(): number {
    return Math.max(0, Math.min(1, Number.isFinite(this.bgOpacity) ? this.bgOpacity : 0.78));
  }
  private mainSource(): image.PixelMap | string {
    return this.mainPixelMap !== null ? this.mainPixelMap : this.bgImage;
  }

  build() {
    Stack() {
      if (this.bgImage.length > 0) {
        if (this.mode() === 'contain') {
          Image(this.mainSource())
            .id('wp-contain-back')
            .autoResize(this.mainPixelMap === null)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .objectRepeat(ImageRepeat.NoRepeat)
            .blur(Math.max(24, this.blurVal() + 20))
            .scale({ x: 1.14, y: 1.14 })
            .opacity(0.92)
          Column().width('100%').height('100%').backgroundColor('#59000000')
          Image(this.mainSource())
            .id('wp-contain-front')
            .autoResize(this.mainPixelMap === null)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Contain)
            .objectRepeat(ImageRepeat.NoRepeat)
            .blur(this.blurVal())
            .scale({ x: this.scaleVal(), y: this.scaleVal() })
        } else if (this.mode() === 'stretch') {
          Image(this.mainSource())
            .id('wp-stretch')
            .autoResize(this.mainPixelMap === null)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Fill)
            .objectRepeat(ImageRepeat.NoRepeat)
            .blur(this.blurVal())
            .scale({ x: this.scaleVal() * this.bleedScale(), y: this.scaleVal() * this.bleedScale() })
        } else if (this.mode() === 'tile') {
          if (this.tilePixelMap) {
            Image(this.tilePixelMap)
              .id('wp-tile')
              .autoResize(false)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.None)
              .objectRepeat(ImageRepeat.XY)
              .blur(this.blurVal())
              .scale({ x: this.bleedScale(), y: this.bleedScale() })
          } else {
            Image(this.mainSource())
              .id('wp-tile-fallback')
              .autoResize(this.mainPixelMap === null)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .objectRepeat(ImageRepeat.NoRepeat)
              .blur(this.blurVal())
              .opacity(0.6)
          }
        } else if (this.mode() === 'depth') {
          Image(this.mainSource())
            .id('wp-depth-back')
            .autoResize(this.mainPixelMap === null)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .objectRepeat(ImageRepeat.NoRepeat)
            .blur(Math.max(20, this.blurVal() + 20))
            .scale({ x: this.scaleVal() * 1.14, y: this.scaleVal() * 1.14 })
          Column().width('100%').height('100%').backgroundColor('#33000000')
          Stack() {
            Image(this.mainSource())
              .id('wp-depth-front')
              .autoResize(this.mainPixelMap === null)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .objectRepeat(ImageRepeat.NoRepeat)
              .blur(Math.round(this.blurVal() * 0.22 * 10) / 10)
              .scale({ x: this.scaleVal() * 1.02, y: this.scaleVal() * 1.02 })
            Column()
              .width('100%')
              .height('100%')
              .radialGradient({
                center: ['50%', '46%'],
                radius: '62%',
                colors: [
                  ['#FF000000', 0.0],
                  ['#FF000000', 0.32],
                  ['#CC000000', 0.56],
                  ['#00000000', 1.0]
                ]
              })
              .blendMode(BlendMode.DST_IN, BlendApplyType.FAST)
          }
          .width('100%')
          .height('100%')
          .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
          Column()
            .width('100%')
            .height('100%')
            .radialGradient({
              center: ['50%', '46%'],
              radius: '78%',
              colors: [
                ['#00000000', 0.0],
                ['#00000000', 0.45],
                ['#56000000', 1.0]
              ]
            })
        } else {
          Image(this.mainSource())
            .id('wp-cover')
            .autoResize(this.mainPixelMap === null)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .objectRepeat(ImageRepeat.NoRepeat)
            .blur(this.blurVal())
            .scale({ x: this.scaleVal() * this.bleedScale(), y: this.scaleVal() * this.bleedScale() })
        }
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .opacity(this.effOpacity())
    .hitTestBehavior(HitTestMode.None)
  }
}

// Album colour and motion come from the shared MineRadio engine. The cover wash
// also fills the gap left by the stage spring before it settles.
@Component
export struct AmbientBackdrop {
  @Prop playing: boolean = false;
  @Prop styleName: string = 'mine-0';
  @Prop coverUrl: string = '';
  @Prop bgImage: string = '';
  @Prop bgOpacity: number = 0.78;
  @Prop bgMode: string = 'cover';
  @Prop bgBlur: number = 0;
  @Prop bgScale: number = 1.0;
  @Prop colorFirst: string = '#FFFFFF';
  @Prop colorLast: string = '#B8B8B8';
  @Prop light: boolean = false;
  build() {
    Stack() {
      if (this.bgImage.length > 0) {
        CustomWallpaperLayer({
          bgImage: this.bgImage,
          bgMode: this.bgMode,
          bgBlur: this.bgBlur,
          bgScale: this.bgScale,
          bgOpacity: this.bgOpacity
        })
      } else if (this.coverUrl) {
        Image(this.coverUrl)
          .sourceSize({ width: 128, height: 128 })
          .autoResize(true)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .blur(24)
          .opacity(Math.max(0, Math.min(1, this.bgOpacity)))
      }
      Column().width('100%').height('100%').backgroundColor(
        this.bgImage.length > 0
          ? (this.light ? '#38EBF0F6' : '#420C0E12')
          : (this.light ? '#4CC8CDD4' : '#5C101216')
      )
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.light ? '#D0D4DB' : INK)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .hitTestBehavior(HitTestMode.None)
  }
}
