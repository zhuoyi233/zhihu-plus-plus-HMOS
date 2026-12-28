import { common } from '@kit.AbilityKit';
import { buffer } from '@kit.ArkTS';
import { BusinessError, pasteboard, zlib } from '@kit.BasicServicesKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { systemShare } from '@kit.ShareKit';
import uniformTypeDescriptor from '@ohos.data.uniformTypeDescriptor';
import { sanitizeArticleExportFileNamePart, utf8Encode } from 'data';
import { ShareFailureKind, toShareFailure } from './ShareContracts';

export enum ExportDeliveryOutcome {
  SAVED = 'saved',
  CANCELLED = 'cancelled'
}

/** ShareKit 纯文本直传上限（预留安全裕量，超过则改走临时 .md 文件分享）。 */
const INLINE_MARKDOWN_SHARE_MAX_BYTES: number = 60 * 1024;

function toErrorMessage(error: Object | null | undefined, fallback: string): string {
  if (error instanceof Error && error.message.trim().length > 0) {
    return error.message;
  }
  const businessError = error as BusinessError;
  if (businessError !== undefined && businessError !== null &&
    typeof businessError.message === 'string' && businessError.message.trim().length > 0) {
    return businessError.message;
  }
  return fallback;
}

function closeFileBestEffort(file: fileIo.File | undefined): void {
  if (file === undefined) {
    return;
  }
  try {
    fileIo.closeSync(file);
  } catch (_error) {
  }
}

function existsPathBestEffort(path: string): boolean {
  try {
    return fileIo.accessSync(path);
  } catch (_error) {
    return false;
  }
}

export function stringToUtf8ArrayBuffer(text: string): ArrayBuffer {
  const encoded = utf8Encode(text);
  const bytes = new Uint8Array(encoded.length);
  for (let index = 0; index < encoded.length; index += 1) {
    bytes[index] = encoded[index];
  }
  return bytes.buffer;
}

export function uint8ArrayToArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  if (bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength) {
    return bytes.buffer;
  }
  return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
}

export async function writeBufferToSandboxFile(path: string, buffer: ArrayBuffer): Promise<void> {
  let file: fileIo.File | undefined = undefined;
  try {
    file = await fileIo.open(
      path,
      fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
    );
    await writeDocumentContent(file.fd, buffer);
  } catch (error) {
    throw new Error(toErrorMessage(error as Object, `无法写入 ${path}`));
  } finally {
    if (file !== undefined) {
      await fileIo.close(file);
    }
  }
}

export interface ExportFileSource {
  readonly path: string;
}

/** 直接写 UTF-8 字符串，避免为超长 data URI 构造逐字节的 ArkTS 数组。 */
async function writeDocumentContent(fd: number, content: string | ArrayBuffer): Promise<void> {
  const expected = typeof content === 'string' ? buffer.byteLength(content, 'utf8') : content.byteLength;
  try {
    if (await fileIo.write(fd, content) !== expected) {
      throw new Error('文件写入不完整，请检查可用空间');
    }
  } catch (error) {
    throw new Error(toErrorMessage(error as Object, '写入文件失败'));
  }
}

export async function writeHtmlToSandboxFile(path: string, html: string): Promise<void> {
  let file: fileIo.File | undefined = undefined;
  try {
    file = await fileIo.open(path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    await writeDocumentContent(file.fd, html);
  } catch (error) {
    closeFileBestEffort(file);
    file = undefined;
    removeFileBestEffort(path);
    throw new Error(toErrorMessage(error as Object, '写入 HTML 失败'));
  } finally {
    closeFileBestEffort(file);
  }
}

export async function writeBufferToPickerUri(uri: string, buffer: ArrayBuffer): Promise<void> {
  let file: fileIo.File | undefined = undefined;
  try {
    file = await fileIo.open(uri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    await writeDocumentContent(file.fd, buffer);
  } catch (error) {
    throw new Error(toErrorMessage(error as Object, '无法写入所选文件'));
  } finally {
    if (file !== undefined) {
      await fileIo.close(file);
    }
  }
}

export function removeFileBestEffort(path: string): void {
  if (path.length === 0) {
    return;
  }
  try {
    if (fileIo.accessSync(path)) {
      fileIo.unlinkSync(path);
    }
  } catch (_error) {
    // 清理临时缓存失败不影响已交付结果
  }
}

export function removeDirectoryBestEffort(path: string): void {
  if (path.length === 0) {
    return;
  }
  try {
    if (fileIo.accessSync(path)) {
      fileIo.rmdirSync(path);
    }
  } catch (_error) {
    // 清理临时目录失败不影响已交付结果
  }
}

export function ensureDirectory(path: string): void {
  try {
    if (!fileIo.accessSync(path)) {
      fileIo.mkdirSync(path, true);
    }
  } catch (error) {
    if (!existsPathBestEffort(path)) {
      throw new Error(toErrorMessage(error as Object, '无法创建导出缓存目录'));
    }
  }
}

/** 文件选择器只负责交付。ZIP 直接复制，不读回 ArkTS 堆。 */
export async function saveDocumentWithPicker(
  context: common.Context,
  fileName: string,
  fileSuffixChoices: Array<string>,
  content: ArrayBuffer | string | ExportFileSource
): Promise<ExportDeliveryOutcome> {
  const options = new picker.DocumentSaveOptions();
  options.newFileNames = [fileName];
  options.fileSuffixChoices = fileSuffixChoices;
  const destinations = await new picker.DocumentViewPicker(context).save(options);
  if (destinations.length === 0) {
    return ExportDeliveryOutcome.CANCELLED;
  }
  let file: fileIo.File | undefined = undefined;
  try {
    file = await fileIo.open(destinations[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    if (typeof content === 'string' || content instanceof ArrayBuffer) {
      await writeDocumentContent(file.fd, content);
    } else {
      await fileIo.copyFile(content.path, file.fd);
    }
    return ExportDeliveryOutcome.SAVED;
  } catch (error) {
    throw new Error(toErrorMessage(error as Object, '无法写入所选文件'));
  } finally {
    closeFileBestEffort(file);
  }
}

/** 通过系统相册授权弹窗保存导出长图（JPEG），与图片预览页一致，无需申请相册写入权限。 */
export async function saveImageBufferToGallery(
  context: common.Context,
  titleBase: string,
  jpegBuffer: ArrayBuffer
): Promise<ExportDeliveryOutcome> {
  const sanitized = sanitizeArticleExportFileNamePart(titleBase);
  const photoTitle = sanitized.length > 0 ? sanitized.slice(0, 64) : `zhihu_export_${Date.now()}`;
  const tempDir = `${context.cacheDir}/export`;
  ensureDirectory(tempDir);
  const tempPath = `${tempDir}/export-img-${Date.now()}.jpg`;
  try {
    await writeBufferToSandboxFile(tempPath, jpegBuffer);
    const config: photoAccessHelper.PhotoCreationConfig = {
      title: photoTitle,
      fileNameExtension: 'jpg',
      photoType: photoAccessHelper.PhotoType.IMAGE
    };
    const uris = await photoAccessHelper.getPhotoAccessHelper(context)
      .showAssetsCreationDialog([fileUri.getUriFromPath(tempPath)], [config]);
    if (uris.length === 0) {
      return ExportDeliveryOutcome.CANCELLED;
    }
    await writeBufferToPickerUri(uris[0], jpegBuffer);
    return ExportDeliveryOutcome.SAVED;
  } catch (error) {
    throw new Error(toErrorMessage(error as Object, '无法在相册中创建图片'));
  } finally {
    removeFileBestEffort(tempPath);
  }
}

/** 将多个沙箱文件压缩为单个 ZIP 归档。 */
export async function compressFilesToZip(filePaths: Array<string>, zipPath: string): Promise<void> {
  removeFileBestEffort(zipPath);
  const options: zlib.Options = {
    level: zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION
  };
  try {
    await zlib.compressFiles(filePaths, zipPath, options);
  } catch (error) {
    throw new Error(toErrorMessage(error as Object, '压缩导出 ZIP 失败'));
  }
}

export async function copyTextToPasteboard(text: string): Promise<void> {
  try {
    const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    await pasteboard.getSystemPasteboard().setData(pasteData);
  } catch (error) {
    throw new Error(toErrorMessage(error as Object, '未能写入剪贴板，请允许剪贴板权限后重试'));
  }
}

/** 通过系统分享面板分享 Markdown 正文（小文本直传 PLAIN_TEXT，超长正文写为临时 .md 文件）。 */
export async function shareMarkdownContent(
  context: common.UIAbilityContext,
  title: string,
  fileName: string,
  markdown: string
): Promise<ExportDeliveryOutcome> {
  const bytes = utf8Encode(markdown);
  let record: systemShare.SharedRecord;

  if (bytes.length <= INLINE_MARKDOWN_SHARE_MAX_BYTES) {
    record = {
      utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT,
      title: title,
      content: markdown
    };
  } else {
    const shareDir = `${context.cacheDir}/share`;
    ensureDirectory(shareDir);
    const safeName = fileName.endsWith('.md') ? fileName : `${fileName}.md`;
    const filePath = `${shareDir}/${safeName}`;
    const buffer = stringToUtf8ArrayBuffer(markdown);
    await writeBufferToSandboxFile(filePath, buffer);
    record = {
      utd: uniformTypeDescriptor.UniformDataType.FILE,
      title: title,
      uri: fileUri.getUriFromPath(filePath)
    };
  }

  const sharedData = new systemShare.SharedData(record);
  const controller = new systemShare.ShareController(sharedData);
  const options: systemShare.ShareControllerOptions = {};
  try {
    await controller.show(context, options);
    return ExportDeliveryOutcome.SAVED;
  } catch (error) {
    const businessError = error as BusinessError;
    const failure = toShareFailure(new Error(`${businessError.code}: ${businessError.message}`));
    if (failure.kind === ShareFailureKind.CANCELLED) {
      return ExportDeliveryOutcome.CANCELLED;
    }
    throw new Error(toErrorMessage(error as Object, '系统分享失败'));
  }
}
