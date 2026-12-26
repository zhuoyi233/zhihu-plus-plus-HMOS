import { parseAbsoluteUrl, ParsedAbsoluteUrl } from 'core';

function trustedFormulaTex(value: string): string | undefined {
  const parsed: ParsedAbsoluteUrl | undefined = parseAbsoluteUrl(value);
  if (parsed === undefined) {
    return undefined;
  }
  const tex = parsed.params.get('tex');
  return parsed.protocol === 'https:' &&
    parsed.hostname === 'www.zhihu.com' &&
    parsed.port.length === 0 &&
    !parsed.hasUserInfo &&
    parsed.pathname === '/equation' &&
    tex !== undefined && tex.length > 0 ? tex : undefined;
}

export function isTrustedFormulaUrl(value: string): boolean {
  return trustedFormulaTex(value) !== undefined;
}

/** 末尾空行会让知乎将短公式居中排进 75ex 宽的 SVG，适配屏宽时连笔画一起缩小。 */
export function formulaRenderUrl(value: string): string {
  const tex = trustedFormulaTex(value);
  if (tex === undefined) {
    return '';
  }
  let content = tex.trimEnd();
  if (!content.endsWith('\\\\')) {
    return value;
  }
  // 只去掉末尾的空行，保留 aligned、矩阵等内部的换行及原始替代文本。
  while (content.endsWith('\\\\')) {
    content = content.slice(0, -2).trimEnd();
  }
  if (content.length === 0) {
    return value;
  }
  // 仅替换查询串中的首个 tex，保留其他参数及片段。
  return value.replace(/^([^?#]*\?(?:[^&#]*&)*?tex=)[^&#]*/, '$1' + encodeURIComponent(content));
}
