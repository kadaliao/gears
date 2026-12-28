"""把 GitHub 上的发布说明整理成商店页里的一段：只留当前语言，去掉安装步骤。"""

import re

from markdown_it import MarkdownIt

md = MarkdownIt("commonmark", {"html": False, "linkify": False}).enable("table")

CJK = re.compile(r"[\u3400-\u9fff]")
HEADING = re.compile(r"^(?:#{1,6}\s+(.+?)\s*#*|\*\*([^*]+)\*\*[:：]?)$")
# 安装、测试记录：商店页自己有下载按钮，测试过程留给 GitHub
SKIP = re.compile(
    r"^(install|安装|升级|upgrad|checked before release|how this was tested|测试情况|license|许可|网站|compared with)", re.I
)
LANG_MARK = re.compile(r"^(简体中文|中文|english)$", re.I)
SKIP_BLOCK = re.compile(
    r"^(\*\*(install|安装|homebrew)|requires macos|需要 macos|download `|下载 `|\*\*english\*\*|"
    r"(\d+\. )?.*brew (install|upgrade)|sha-?256|full (list|changelog)|(\*\*)?完整(对比|更新)|-{3,}$)", re.I
)


def _blocks(body):
    """切成标题、列表项、段落、代码块。"""
    out, cur, fence = [], [], False

    def flush():
        if cur:
            out.append("\n".join(cur))
            cur.clear()

    for line in re.sub(r"<!--.*?-->", "", body, flags=re.S).split("\n"):
        if line.lstrip().startswith("```"):
            if not fence:
                flush()
            cur.append(line)
            fence = not fence
            if not fence:
                flush()
        elif fence:
            cur.append(line)
        elif not line.strip():
            flush()
        elif HEADING.match(line.strip()) or re.match(r"^([-*]|\d+\.)\s", line):
            flush()
            cur.append(line)
            if HEADING.match(line.strip()):
                flush()
        else:
            cur.append(line)
    flush()
    return out


def _lang(text):
    text = re.sub(r"https?://\S+", "", text)
    letters = len(re.findall(r"[A-Za-z]", text))
    han = len(CJK.findall(text))
    if not letters and not han:
        return None
    return "zh" if han * 4 >= letters else "en"


def _split_pair(text):
    """「English. / 中文。」写在同一行的，拆成两段；拆不出来就原样返回。"""
    mark = re.match(r"^([-*]|\d+\.)\s+", text)
    prefix = mark.group(0) if mark else ""
    rest = text[len(prefix):]
    for m in re.finditer(r"\s/\s", rest):
        a, b = rest[: m.start()], rest[m.end():]
        if _lang(a) == "en" and _lang(b) == "zh" and CJK.search(b[:12]):
            return [prefix + a, prefix + b]
    return [text]


def localize(body, lang, version):
    """返回 (markdown, 说明实际用的语言)。"""
    kept, skipping = [], False
    for b in _blocks(body):
        m = HEADING.match(b.strip())
        if m:
            title = (m.group(1) or m.group(2)).strip()
            skipping = bool(SKIP.match(title))
            if skipping or LANG_MARK.match(title) or title.lstrip("v") == version:
                continue
            kept.append(("h", title))
        elif not skipping and not SKIP_BLOCK.match(b.strip()):
            if b.lstrip().startswith("```"):
                kept.append(("code", b))
            else:
                b = re.sub(r"^> \[!\w+\]\n", "", b)  # GitHub 的提示框标记
                kept += [("p", x) for x in _split_pair(b)]

    langs = [_lang(t) for k, t in kept if k == "p"]
    zh, en = langs.count("zh"), langs.count("en")
    both = min(zh, en) >= 1 and min(zh, en) * 4 >= max(zh, en)
    actual = lang if both else ("zh" if zh >= en else "en")

    out, near = [], None
    for kind, text in kept:
        if kind == "p":
            near = _lang(text) or near
        if kind == "h":
            parts = re.split(r"\s+/\s+", text)
            if len(parts) == 2:
                text = next((p for p in parts if _lang(p) == actual), parts[0])
            elif both and _lang(text) != actual:
                continue
            out.append(("h", f"#### {text}"))
        elif not both or (near if kind == "code" else _lang(text)) in (actual, None):
            out.append((kind, text))
    # 后面没有内容的标题不留
    out = [x for i, x in enumerate(out) if x[0] != "h" or (i + 1 < len(out) and out[i + 1][0] != "h")]
    return "\n\n".join(t for _, t in out), actual


def render(body, lang, version, repo_url):
    text, actual = localize(body, lang, version)
    html = md.render(text)
    # 发布说明里的相对链接是相对仓库的
    html = re.sub(r'(href|src)="(?!https?:|#|mailto:)/?([^"]+)"', rf'\1="{repo_url}/blob/HEAD/\2"', html)
    html = re.sub(r"<img [^>]*>", "", html)
    return html, actual
