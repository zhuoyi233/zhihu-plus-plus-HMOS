import { describe, expect, it } from '@ohos/hypium';
import {
  analyzeZhihuEquationSemantics,
  ArticleExportKind,
  ArticleExportSource,
  buildArticleExportMarkdown,
  zhihuHtmlToMarkdown
} from 'data';

export default function articleExportMarkdownTest(): void {
  describe('ArticleExportMarkdown', () => {
    it('convertsHeadingsParagraphsInlineStylesAndLinkUnwrapping', 0, () => {
      const html = '<h2>二级标题</h2>' +
        '<p>包含 <strong>加粗</strong>、<em>斜体</em>、<del>删除线</del>、<code>code()</code> 与 ' +
        '<a href="https://link.zhihu.com/?target=https%3A%2F%2Fexample.com%2Fdocs">外链</a></p>';
      const md = zhihuHtmlToMarkdown(html);

      expect(md.indexOf('## 二级标题') >= 0).assertTrue();
      expect(md.indexOf('**加粗**') >= 0).assertTrue();
      expect(md.indexOf('*斜体*') >= 0).assertTrue();
      expect(md.indexOf('~~删除线~~') >= 0).assertTrue();
      expect(md.indexOf('`code()`') >= 0).assertTrue();
      expect(md.indexOf('[外链](https://example.com/docs)') >= 0).assertTrue();
    });

    it('convertsBlockquotesFencedCodeListsTablesAndFigures', 0, () => {
      const html = '<blockquote><p>引用第一段</p></blockquote>' +
        '<pre><code class="language-ts">const x = 1;</code></pre>' +
        '<ol start="3"><li>第三项<ul><li>子项</li></ul></li></ol>' +
        '<table><thead><tr><th>列一</th><th>列二</th></tr></thead><tbody><tr><td>A</td><td>B</td></tr></tbody></table>' +
        '<figure><img data-original="https://pic1.zhimg.com/f.png" /><figcaption>图注</figcaption></figure>' +
        '<a class="video-box" href="https://www.zhihu.com/video/12345">视频卡片</a>';
      const md = zhihuHtmlToMarkdown(html);

      expect(md.indexOf('> 引用第一段') >= 0).assertTrue();
      expect(md.indexOf('```ts\nconst x = 1;\n```') >= 0).assertTrue();
      expect(md.indexOf('3. 第三项') >= 0).assertTrue();
      expect(md.indexOf('  - 子项') >= 0).assertTrue();
      expect(md.indexOf('| 列一 | 列二 |') >= 0).assertTrue();
      expect(md.indexOf('| --- | --- |') >= 0).assertTrue();
      expect(md.indexOf('| A | B |') >= 0).assertTrue();
      expect(md.indexOf('![图注](https://pic1.zhimg.com/f.png)') >= 0).assertTrue();
      expect(md.indexOf('[视频](https://www.zhihu.com/video/12345)') >= 0).assertTrue();
    });

    it('convertsInlineAndDisplayEquationsAndFootnotes', 0, () => {
      expect(analyzeZhihuEquationSemantics('E = mc^2').isDisplay).assertFalse();
      expect(analyzeZhihuEquationSemantics('\\begin{pmatrix}1\\\\2\\end{pmatrix}').isDisplay).assertFalse();
      expect(analyzeZhihuEquationSemantics('a = 1 \\\\ b = 2').isDisplay).assertTrue();
      expect(analyzeZhihuEquationSemantics('\\begin{align}x &= 1\\end{align}').isDisplay).assertTrue();
      expect(analyzeZhihuEquationSemantics('x = 1 \\tag{1}').hasEquationTag).assertTrue();

      const html = '<p>行内公式 <img src="https://www.zhihu.com/equation?tex=a%2Bb" eeimg="1" /> ' +
        '以及脚注<sup data-draft-type="reference" data-numero="1" data-text="论文 " data-url="https://example.com/p">[1]</sup></p>' +
        '<p><img src="https://www.zhihu.com/equation?tex=x%5E2%2By%5E2%3D1" eeimg="2" /></p>';
      const md = zhihuHtmlToMarkdown(html);

      expect(md.indexOf('$a+b$') >= 0).assertTrue();
      expect(md.indexOf('$$x^2+y^2=1$$') >= 0).assertTrue();
      expect(md.indexOf('[^1]') >= 0).assertTrue();
      expect(md.indexOf('[^1]: 论文 [https://example.com/p](https://example.com/p)') >= 0).assertTrue();
    });

    it('buildsFullArticleMarkdownWithHeaderAndOptionalBio', 0, () => {
      const source: ArticleExportSource = {
        kind: ArticleExportKind.ARTICLE,
        id: '100',
        title: '文章标题',
        authorName: '作者',
        authorBio: '个人简介',
        authorAvatarSrc: '',
        voteUpCount: 10,
        commentCount: 2,
        contentHtml: '<p>第一段内容</p>',
        createdAt: 0,
        updatedAt: 0
      };
      const md = buildArticleExportMarkdown(source);
      expect(md).assertEqual('# 文章标题\n\n**作者**: 作者\n\n**简介**: 个人简介\n\n---\n\n第一段内容');
    });
  });
}
