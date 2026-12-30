#!/usr/bin/env python3
import argparse
from collections import Counter
import concurrent.futures
import datetime
import hashlib
import html
import json
import pathlib
import re
import struct
import subprocess
import sys
import urllib.parse
from html.parser import HTMLParser

VAULT_ROOT = pathlib.Path.home() / "Library/Mobile Documents/iCloud~com~acdian~reader/Documents"
ATTACHMENTS_DIR = VAULT_ROOT / "Attachments"
USER_AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"

VOID_TAGS = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"}
DROP_TAGS = {"script", "style", "noscript", "template", "svg", "iframe", "button", "form", "input", "select", "textarea", "canvas", "audio", "video", "nav", "footer", "aside"}
NEGATIVE_RE = re.compile(
    r"(^|[-_\s])(comment|comments|sidebar|side-bar|related|recommend|share|social|footer|header|nav|navbar|menu|banner|popup|modal|cookie|subscribe|newsletter|advert|ads|ad-|promo|breadcrumb|pagination|pager|copyright|toolbar|floating|widget|code-snippet__line-index|qr_code|qrcode|reward|appreciate|original_area_primary|rich_media_tool|profile_container)($|[-_\s])",
    re.I,
)
POSITIVE_RE = re.compile(
    r"(^|[-_\s])(article|content|entry|post|body|prose|markdown|story|main|rich_media_content|richtext|available-content|detail)($|[-_\s])",
    re.I,
)
WECHAT_NOISE_LINES = re.compile(
    r"^(点击蓝字|关注我们|设为星标|往期推荐|往期回顾|推荐阅读|延伸阅读|阅读原文|点赞|在看|点个在看|转发|分享|收藏|长按识别|扫码关注|扫描二维码|商务合作|投稿邮箱|版权声明|免责声明|本文来自|未经授权|转载须知|END|—\s*END\s*—|-\s*END\s*-)\s*[:：]?$",
    re.I,
)


def curl_fetch(url: str, referer: str = "", timeout: int = 25, retries: int = 2) -> tuple[bytes, str]:
    cmd = [
        "curl", "-fsSL", "--compressed",
        "--max-time", str(timeout),
        "--retry", str(retries),
        "--retry-delay", "1",
        "-A", USER_AGENT,
        "-H", "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8",
        "-H", "Accept-Language: zh-CN,zh;q=0.9,en;q=0.8",
        "-H", "Upgrade-Insecure-Requests: 1",
        "-D", "-",
    ]
    if referer:
        cmd += ["-H", f"Referer: {referer}"]
    cmd.append(url)
    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if res.returncode != 0:
        raise RuntimeError(res.stderr.decode("utf-8", "ignore").strip() or f"curl exit {res.returncode}")
    raw = res.stdout
    content_type = ""
    while raw.startswith(b"HTTP/"):
        sep = raw.find(b"\r\n\r\n")
        if sep == -1:
            sep = raw.find(b"\n\n")
            if sep == -1:
                break
            hdr_block = raw[:sep].decode("latin-1", "ignore")
            raw = raw[sep + 2:]
        else:
            hdr_block = raw[:sep].decode("latin-1", "ignore")
            raw = raw[sep + 4:]
        for line in hdr_block.splitlines():
            if line.lower().startswith("content-type:"):
                content_type = line.split(":", 1)[1].strip()
    return raw, content_type


def decode_html(data: bytes, content_type: str = "") -> str:
    m = re.search(r"charset=([^\s;\"']+)", content_type, re.I)
    if not m:
        head = data[:4096].decode("latin-1", "ignore")
        m = re.search(r'<meta[^>]+charset=["\']?\s*([a-zA-Z0-9_-]+)', head, re.I)
    charset = (m.group(1) if m else "utf-8").strip().lower()
    if charset in ("gb2312", "gbk"):
        charset = "gb18030"
    try:
        return data.decode(charset, errors="replace")
    except LookupError:
        return data.decode("utf-8", errors="replace")


def detect_block_reason(raw_html: str, url: str) -> str:
    low = raw_html.lower()
    if "mp.weixin.qq.com" in url:
        if "环境异常" in raw_html or "完成验证后即可继续访问" in raw_html or "wappoc_appmsgcaptcha" in low:
            return "WeChat anti-bot verification triggered"
        if "该内容已被发布者删除" in raw_html or "此内容因违规无法查看" in raw_html:
            return "WeChat article deleted or unavailable"
    if ("just a moment..." in low and "cloudflare" in low) or "cf-browser-verification" in low:
        return "Cloudflare challenge page"
    if "enable javascript and cookies to continue" in low:
        return "JavaScript/cookie challenge page"
    return ""


def detect_image_ext(data: bytes, url: str = "") -> str:
    if data[:3] == b"\xff\xd8\xff":
        return "jpg"
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return "png"
    if data[:4] == b"GIF8":
        return "gif"
    if len(data) >= 12 and data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    if len(data) >= 12 and data[4:8] == b"ftyp" and any(b in data[8:16] for b in (b"heic", b"heix", b"hevc", b"mif1", b"msf1")):
        return "heic"
    head = data[:256].lstrip()
    if head.startswith(b"<svg") or (head.startswith(b"<?xml") and b"<svg" in head):
        return "svg"
    parsed = urllib.parse.urlparse(url)
    qs = urllib.parse.parse_qs(parsed.query)
    wx_fmt = (qs.get("wx_fmt") or [""])[0].lower()
    if wx_fmt in ("jpeg", "jpg"):
        return "jpg"
    if wx_fmt in ("png", "gif", "webp", "svg"):
        return wx_fmt
    ext = pathlib.Path(parsed.path).suffix.lstrip(".").lower()
    if ext in ("jpg", "jpeg", "png", "gif", "webp", "heic", "svg"):
        return "jpg" if ext == "jpeg" else ext
    return "jpg"


def image_dimensions(data: bytes, ext: str) -> tuple[int, int]:
    try:
        if ext == "png" and len(data) >= 24:
            return struct.unpack(">II", data[16:24])
        if ext == "gif" and len(data) >= 10:
            return struct.unpack("<HH", data[6:10])
        if ext == "webp" and len(data) >= 30:
            chunk = data[12:16]
            if chunk == b"VP8 " and len(data) >= 30:
                w, h = struct.unpack("<HH", data[26:30])
                return w & 0x3FFF, h & 0x3FFF
            if chunk == b"VP8L" and len(data) >= 25:
                b0, b1, b2, b3 = data[21:25]
                w = 1 + (((b1 & 0x3F) << 8) | b0)
                h = 1 + (((b3 & 0x0F) << 10) | (b2 << 2) | ((b1 & 0xC0) >> 6))
                return w, h
            if chunk == b"VP8X" and len(data) >= 30:
                w = 1 + int.from_bytes(data[24:27], "little")
                h = 1 + int.from_bytes(data[27:30], "little")
                return w, h
        if ext == "jpg":
            i = 2
            n = len(data)
            while i < n - 9:
                if data[i] != 0xFF:
                    i += 1
                    continue
                marker = data[i + 1]
                if marker == 0xFF:
                    i += 1
                    continue
                if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                    h, w = struct.unpack(">HH", data[i + 5:i + 9])
                    return w, h
                if marker in (0xD8, 0xD9, 0x01) or 0xD0 <= marker <= 0xD7:
                    i += 2
                else:
                    seg_len = struct.unpack(">H", data[i + 2:i + 4])[0]
                    if seg_len < 2:
                        break
                    i += 2 + seg_len
    except Exception:
        pass
    return 0, 0


def is_junk_image(data: bytes, ext: str) -> bool:
    if ext == "svg":
        return len(data) < 200
    if len(data) < 1500:
        return True
    w, h = image_dimensions(data, ext)
    if w > 0 and h > 0:
        if w < 48 and h < 48:
            return True
        if h <= 16 and w > 60:
            return True
        if ext == "gif" and w > 0 and h > 0 and (w / h) > 6.5 and h < 160:
            return True
    return False


def sanitize_filename(name: str, max_utf8: int = 180) -> str:
    name = html.unescape(name).strip()
    name = re.sub(r'[\\/:*?"<>|\[\]#^\r\n\t]+', " ", name)
    name = re.sub(r"\s+", " ", name).strip(" .")
    if not name:
        name = "Untitled"
    encoded = name.encode("utf-8")
    if len(encoded) > max_utf8:
        out = ""
        for ch in name:
            if len((out + ch).encode("utf-8")) > max_utf8:
                break
            out += ch
        name = out.strip(" .")
    return name



def _heading_token(text: str) -> str:
    t = text.replace("\\", "")
    t = re.sub(r"^\s*(?:(?:【[^】]*】|\[[^\]]*\])\s*)+", "", t)
    t = re.sub(r"（[^）]*）|\([^)]*\)", "", t)
    return "".join(ch.lower() for ch in t if ch.isalnum())


def drop_duplicate_title_heading(body_md: str, titles) -> str:
    lines = body_md.split("\n")
    idx = next((i for i, ln in enumerate(lines) if ln.strip()), None)
    if idx is None:
        return body_md
    m = re.match(r"^#{1,2}\s+(.+)$", lines[idx].strip())
    if not m:
        return body_md
    head = _heading_token(m.group(1))
    if len(head) < 2:
        return body_md
    for t in titles:
        tok = _heading_token(t or "")
        if tok and (tok == head or (len(tok) >= 4 and (tok.startswith(head) or head.startswith(tok)))):
            rest = lines[idx + 1:]
            while rest and not rest[0].strip():
                rest.pop(0)
            joined = "\n".join(rest)
            return joined if joined.strip() else body_md
    return body_md

def clean_title(title: str) -> str:
    t = html.unescape(title).strip()
    t = re.sub(r"\s+", " ", t)
    for sep in (" | ", " - ", " — ", " – ", " _ "):
        if sep in t:
            parts = t.split(sep)
            if len(parts) == 2 and len(parts[0]) >= 6 and len(parts[1]) <= 32:
                t = parts[0].strip()
                break
    return t


def parse_json_ld(raw_html: str) -> dict:
    out = {}
    for m in re.finditer(r'<script[^>]+type=["\']application/ld\+json["\'][^>]*>(.*?)</script>', raw_html, re.I | re.S):
        try:
            payload = json.loads(m.group(1).strip())
        except Exception:
            continue
        items = payload if isinstance(payload, list) else [payload]
        expanded = []
        for item in items:
            if isinstance(item, dict) and "@graph" in item and isinstance(item["@graph"], list):
                expanded.extend(item["@graph"])
            else:
                expanded.append(item)
        for obj in expanded:
            if not isinstance(obj, dict):
                continue
            typ = obj.get("@type", "")
            if isinstance(typ, list):
                typ = " ".join(str(x) for x in typ)
            if not any(k in str(typ).lower() for k in ("article", "posting", "news", "webpage", "report")):
                continue
            if not out.get("title") and obj.get("headline"):
                out["title"] = str(obj["headline"]).strip()
            if not out.get("author") and obj.get("author"):
                auth = obj["author"]
                if isinstance(auth, list) and auth:
                    auth = auth[0]
                if isinstance(auth, dict):
                    out["author"] = str(auth.get("name", "")).strip()
                elif isinstance(auth, str):
                    out["author"] = auth.strip()
            if not out.get("published") and obj.get("datePublished"):
                dm = re.search(r"(\d{4}-\d{2}-\d{2})", str(obj["datePublished"]))
                if dm:
                    out["published"] = dm.group(1)
            if not out.get("cover") and obj.get("image"):
                img = obj["image"]
                if isinstance(img, list) and img:
                    img = img[0]
                if isinstance(img, dict):
                    out["cover"] = str(img.get("url", "")).strip()
                elif isinstance(img, str):
                    out["cover"] = img.strip()
    return out


def extract_meta(raw_html: str, url: str) -> dict:
    ld = parse_json_ld(raw_html)

    def first_match(patterns):
        for pat in patterns:
            m = re.search(pat, raw_html, re.I | re.S)
            if m:
                val = html.unescape(m.group(1)).strip()
                if val:
                    return val
        return ""

    title = first_match([
        r'<meta[^>]+property=["\']og:title["\'][^>]+content=["\']([^"\']+)["\']',
        r'<meta[^>]+content=["\']([^"\']+)["\'][^>]+property=["\']og:title["\']',
        r'<meta[^>]+name=["\']twitter:title["\'][^>]+content=["\']([^"\']+)["\']',
        r'var\s+msg_title\s*=\s*["\']([^"\']+)["\']',
    ]) or ld.get("title") or clean_title(first_match([r"<title[^>]*>(.*?)</title>"]))

    author = first_match([
        r'var\s+nickname\s*=\s*htmlDecode\(["\']([^"\']+)["\']\)',
        r'<meta[^>]+name=["\']author["\'][^>]+content=["\']([^"\']+)["\']',
        r'<meta[^>]+content=["\']([^"\']+)["\'][^>]+name=["\']author["\']',
        r'<meta[^>]+property=["\']og:article:author["\'][^>]+content=["\']([^"\']+)["\']',
        r'<a[^>]*id=["\']js_name["\'][^>]*>(.*?)</a>',
    ]) or ld.get("author", "")
    author = re.sub(r"<[^>]+>", "", author).strip()

    cover = first_match([
        r'<meta[^>]+property=["\']og:image["\'][^>]+content=["\']([^"\']+)["\']',
        r'<meta[^>]+content=["\']([^"\']+)["\'][^>]+property=["\']og:image["\']',
        r'<meta[^>]+name=["\']twitter:image["\'][^>]+content=["\']([^"\']+)["\']',
        r'var\s+msg_cdn_url\s*=\s*["\']([^"\']+)["\']',
    ]) or ld.get("cover", "")
    if cover:
        cover = urllib.parse.urljoin(url, cover)

    published = ""
    ct = re.search(r'var\s+ct\s*=\s*["\'](\d{10})["\']', raw_html)
    if ct:
        published = datetime.date.fromtimestamp(int(ct.group(1))).isoformat()
    else:
        published = ld.get("published") or first_match([
            r'<meta[^>]+property=["\']article:published_time["\'][^>]+content=["\'](\d{4}-\d{2}-\d{2})',
            r'<meta[^>]+name=["\']publishdate["\'][^>]+content=["\'](\d{4}-\d{2}-\d{2})',
            r'<time[^>]+datetime=["\'](\d{4}-\d{2}-\d{2})',
        ])

    return {"title": title.strip(), "author": author, "cover": cover, "published": published, "url": url}


class Node:
    __slots__ = ("tag", "attrs", "children", "text", "parent")

    def __init__(self, tag: str, attrs: dict | None = None, text: str = "", parent=None):
        self.tag = tag
        self.attrs = attrs or {}
        self.children: list[Node] = []
        self.text = text
        self.parent = parent

    def attr(self, key: str) -> str:
        return self.attrs.get(key, "")

    def classes(self) -> set[str]:
        return set(self.attr("class").split())

    def full_text(self) -> str:
        if self.tag == "#text":
            return self.text
        return "".join(c.full_text() for c in self.children)

    def link_text_len(self) -> int:
        if self.tag == "#text":
            return 0
        if self.tag == "a":
            return len(self.full_text().strip())
        return sum(c.link_text_len() for c in self.children)

    def find_all(self, pred) -> list["Node"]:
        res = []
        stack = [self]
        while stack:
            cur = stack.pop()
            if pred(cur):
                res.append(cur)
            for c in reversed(cur.children):
                if c.tag != "#text":
                    stack.append(c)
        return res

    def find_first(self, pred):
        stack = [self]
        while stack:
            cur = stack.pop()
            if pred(cur):
                return cur
            for c in reversed(cur.children):
                if c.tag != "#text":
                    stack.append(c)
        return None


class DOMBuilder(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.root = Node("document")
        self.stack = [self.root]
        self.drop_depth = 0

    def handle_starttag(self, tag, attrs):
        tag = tag.lower()
        if self.drop_depth > 0:
            if tag not in VOID_TAGS:
                self.drop_depth += 1
            return
        if tag in DROP_TAGS:
            if tag not in VOID_TAGS:
                self.drop_depth = 1
            return
        attr_dict = {k.lower(): (v or "") for k, v in attrs}
        style = attr_dict.get("style", "").replace(" ", "").lower()
        if "display:none" in style and attr_dict.get("id") != "js_content":
            if tag not in VOID_TAGS:
                self.drop_depth = 1
            return
        node = Node(tag, attr_dict, parent=self.stack[-1])
        self.stack[-1].children.append(node)
        if tag not in VOID_TAGS:
            self.stack.append(node)

    def handle_endtag(self, tag):
        tag = tag.lower()
        if self.drop_depth > 0:
            if tag not in VOID_TAGS:
                self.drop_depth -= 1
            return
        if tag in VOID_TAGS:
            return
        for i in range(len(self.stack) - 1, 0, -1):
            if self.stack[i].tag == tag:
                del self.stack[i:]
                break

    def handle_data(self, data):
        if self.drop_depth > 0 or not data:
            return
        self.stack[-1].children.append(Node("#text", text=data, parent=self.stack[-1]))


def parse_dom(raw_html: str) -> Node:
    b = DOMBuilder()
    b.feed(raw_html)
    return b.root


def prune_noise(root: Node, is_wechat: bool):
    def walk(node: Node):
        kept = []
        for c in node.children:
            if c.tag == "#text":
                kept.append(c)
                continue
            cid = f"{c.attr('id')} {c.attr('class')}"
            if "code-snippet__line-index" in cid:
                continue
            if not is_wechat and c.tag in ("div", "section", "ul", "ol", "aside") and NEGATIVE_RE.search(cid) and not POSITIVE_RE.search(cid):
                txt_len = len(c.full_text().strip())
                if txt_len < 600:
                    continue
            walk(c)
            kept.append(c)
        node.children = kept
    walk(root)


def select_main_node(root: Node, url: str) -> Node:
    host = urllib.parse.urlparse(url).netloc.lower()

    if "mp.weixin.qq.com" in host:
        n = root.find_first(lambda x: x.attr("id") == "js_content")
        if n:
            return n

    site_classes = [
        ("zhihu.com", {"Post-RichTextContainer", "RichContent-inner", "RichText"}),
        ("substack.com", {"available-content", "markup"}),
        ("juejin.cn", {"markdown-body", "article-viewer"}),
        ("github.com", {"markdown-body"}),
        ("36kr.com", {"articleDetailContent"}),
        ("sspai.com", {"wangEditor-txt", "content"}),
        ("infoq.cn", {"article-preview"}),
        ("huxiu.com", {"article__content"}),
        ("toutiao.com", {"article-content"}),
    ]
    for domain, cls_set in site_classes:
        if domain in host:
            n = root.find_first(lambda x: bool(x.classes() & cls_set))
            if n and len(n.full_text().strip()) > 100:
                return n

    best_node = None
    best_score = -1.0
    candidates = root.find_all(lambda x: x.tag in ("article", "main", "section", "div"))
    for cand in candidates:
        txt = re.sub(r"\s+", " ", cand.full_text()).strip()
        txt_len = len(txt)
        if txt_len < 120:
            continue
        link_len = cand.link_text_len()
        link_density = link_len / max(1, txt_len)
        if link_density > 0.45:
            continue
        p_count = sum(1 for c in cand.children if c.tag in ("p", "h2", "h3", "blockquote", "pre", "li"))
        deep_p = len(cand.find_all(lambda x: x.tag == "p" and len(x.full_text().strip()) > 30))
        punct = len(re.findall(r"[，。！？,.!?；;]", txt))
        score = txt_len * (1.0 - link_density) + p_count * 40 + deep_p * 35 + punct * 8
        cid = f"{cand.attr('id')} {cand.attr('class')}"
        if cand.tag == "article":
            score *= 1.35
        elif cand.tag == "main":
            score *= 1.15
        if POSITIVE_RE.search(cid):
            score *= 1.3
        if NEGATIVE_RE.search(cid):
            score *= 0.25
        if score > best_score:
            best_score = score
            best_node = cand

    if best_node:
        return best_node
    body = root.find_first(lambda x: x.tag == "body")
    return body or root


def pick_image_url(node: Node, base_url: str) -> str:
    for key in ("data-src", "data-original", "data-actualsrc", "data-lazy-src", "data-echo"):
        val = node.attr(key).strip()
        if val and not val.startswith("data:"):
            return urllib.parse.urljoin(base_url, val)
    srcset = node.attr("srcset").strip()
    if srcset:
        best_u = ""
        best_w = -1
        for part in srcset.split(","):
            toks = part.strip().split()
            if not toks or toks[0].startswith("data:"):
                continue
            w = 0
            if len(toks) > 1 and toks[1].endswith(("w", "x")):
                try:
                    w = int(float(toks[1][:-1]) * (1000 if toks[1].endswith("x") else 1))
                except ValueError:
                    w = 0
            if w >= best_w:
                best_w = w
                best_u = toks[0]
        if best_u:
            return urllib.parse.urljoin(base_url, best_u)
    src = node.attr("src").strip()
    if src and not src.startswith("data:"):
        return urllib.parse.urljoin(base_url, src)
    return ""


def detect_code_lang(node: Node) -> str:
    for target in [node] + [c for c in node.children if c.tag == "code"]:
        dl = target.attr("data-lang").strip().lower()
        if dl:
            return re.sub(r"[^a-z0-9+#-]", "", dl)
        cls = target.attr("class")
        m = re.search(r"(?:language|lang|brush|code-snippet__)-?([a-z0-9+#]+)", cls, re.I)
        if m and m.group(1).lower() not in ("fix", "js-line", "line"):
            return m.group(1).lower()
    return ""


def wrap_inline(text: str, marker: str) -> str:
    if not text.strip():
        return text
    lead = len(text) - len(text.lstrip())
    trail = len(text) - len(text.rstrip())
    core = text.strip()
    if marker == "**" and core.startswith("**") and core.endswith("**"):
        return text
    return text[:lead] + marker + core + marker + (text[len(text) - trail:] if trail else "")


class MarkdownRenderer:
    def __init__(self, base_url: str):
        self.base_url = base_url
        self.images: list[str] = []

    def add_image(self, img_url: str) -> str:
        token = f"__ACDIAN_IMG_{len(self.images)}__"
        self.images.append(img_url)
        return token

    def render(self, root: Node) -> str:
        blocks = self._render_blocks(root)
        text = "\n\n".join(b for b in blocks if b.strip())
        lines = []
        for raw in text.splitlines():
            line = raw.rstrip()
            if line in ("**", "****", "*", "** **"):
                continue
            line = re.sub(r"\*\*\s+\*\*", " ", line)
            line = re.sub(r"\*\*\*\*", "", line)
            line = re.sub(r"^\s*#{2,4}\s*$", "", line)
            lines.append(line)
        while lines and (not lines[-1].strip() or WECHAT_NOISE_LINES.match(lines[-1].strip())):
            lines.pop()
        merged = "\n".join(lines)
        merged = re.sub(r"\n{3,}", "\n\n", merged).strip()
        return merged

    def _clean_text(self, s: str) -> str:
        s = s.replace("\u00a0", " ").replace("\u200b", "").replace("\ufeff", "").replace("\u200c", "").replace("\u200d", "")
        return re.sub(r"[ \t\r\n]+", " ", s)

    def _render_pre(self, node: Node) -> str:
        lang = detect_code_lang(node)
        parts = []

        def collect(n: Node):
            if n.tag == "#text":
                parts.append(n.text.replace("\u00a0", " "))
            elif n.tag == "br":
                parts.append("\n")
            elif n.tag in ("div", "p", "li") and parts and not parts[-1].endswith("\n"):
                parts.append("\n")
                for c in n.children:
                    collect(c)
                if parts and not parts[-1].endswith("\n"):
                    parts.append("\n")
            else:
                for c in n.children:
                    collect(c)

        collect(node)
        code = "".join(parts).strip("\n")
        return f"```{lang}\n{code}\n```" if code else ""

    def _render_table(self, node: Node) -> str:
        rows = []
        for tr in node.find_all(lambda x: x.tag == "tr"):
            cells = [c for c in tr.children if c.tag in ("th", "td")]
            if not cells:
                continue
            row_vals = []
            for cell in cells:
                val = self._render_inline(cell).strip().replace("\n", "<br>").replace("|", "\\|")
                row_vals.append(val)
            rows.append(row_vals)
        if not rows:
            return ""
        col_count = max(len(r) for r in rows)
        norm = [r + [""] * (col_count - len(r)) for r in rows]
        lines = [
            "| " + " | ".join(norm[0]) + " |",
            "| " + " | ".join(["---"] * col_count) + " |",
        ]
        for r in norm[1:]:
            lines.append("| " + " | ".join(r) + " |")
        return "\n".join(lines)

    def _render_list(self, node: Node, depth: int = 0) -> str:
        ordered = node.tag == "ol"
        lines = []
        idx = 0
        for child in node.children:
            if child.tag != "li":
                continue
            idx += 1
            marker = f"{idx}. " if ordered else "- "
            indent = "  " * depth
            inline_parts = []
            sub_lists = []
            for c in child.children:
                if c.tag in ("ul", "ol"):
                    sub_lists.append(self._render_list(c, depth + 1))
                elif c.tag == "p":
                    inline_parts.append(self._render_inline(c).strip())
                else:
                    inline_parts.append(self._render_inline(c))
            text = " ".join(p for p in inline_parts if p.strip()).strip()
            text = re.sub(r"\s+", " ", text)
            if text:
                lines.append(f"{indent}{marker}{text}")
            for sl in sub_lists:
                if sl:
                    lines.append(sl)
        return "\n".join(lines)

    def _render_inline(self, node: Node) -> str:
        if node.tag == "#text":
            return self._clean_text(node.text)
        tag = node.tag
        if tag == "br":
            return "\n"
        if tag == "img":
            w_attr = node.attr("width")
            h_attr = node.attr("height")
            if w_attr.isdigit() and h_attr.isdigit() and int(w_attr) < 36 and int(h_attr) < 36:
                return ""
            if "wx_emoticon" in node.attr("class") or "emoji" in node.attr("class").lower():
                return ""
            u = pick_image_url(node, self.base_url)
            if not u:
                return ""
            return f"\n\n{self.add_image(u)}\n\n"
        if tag == "code":
            inner = "".join(c.full_text() for c in node.children).strip()
            if not inner:
                return ""
            fence = "``" if "`" in inner else "`"
            return f"{fence}{inner}{fence}"
        if tag in ("strong", "b"):
            inner = "".join(self._render_inline(c) for c in node.children)
            if "__ACDIAN_IMG_" in inner:
                return inner
            return wrap_inline(inner, "**")
        if tag in ("em", "i"):
            inner = "".join(self._render_inline(c) for c in node.children)
            if "__ACDIAN_IMG_" in inner:
                return inner
            return wrap_inline(inner, "*")
        if tag in ("del", "s", "strike"):
            inner = "".join(self._render_inline(c) for c in node.children)
            return wrap_inline(inner, "~~")
        if tag == "a":
            href = node.attr("href").strip()
            inner = "".join(self._render_inline(c) for c in node.children).strip()
            if not inner:
                return ""
            if "__ACDIAN_IMG_" in inner:
                return inner
            if href.startswith(("http://", "https://")) and inner != href:
                return f"[{inner}]({href})"
            return inner
        return "".join(self._render_inline(c) for c in node.children)

    def _render_blocks(self, node: Node) -> list[str]:
        blocks = []
        inline_buf = []

        def flush_inline():
            if not inline_buf:
                return
            joined = "".join(inline_buf).strip()
            inline_buf.clear()
            if joined:
                for chunk in re.split(r"\n{2,}", joined):
                    c = chunk.strip()
                    if c:
                        blocks.append(c)

        for c in node.children:
            if c.tag == "#text":
                t = self._clean_text(c.text)
                if t.strip() or inline_buf:
                    inline_buf.append(t)
                continue
            tag = c.tag
            if tag in ("h1", "h2", "h3", "h4", "h5", "h6"):
                flush_inline()
                lvl = max(2, min(4, int(tag[1])))
                htxt = re.sub(r"\s+", " ", self._render_inline(c)).strip()
                htxt = re.sub(r"^\*\*(.*)\*\*$", r"\1", htxt).strip()
                if htxt:
                    if re.sub(r"__ACDIAN_IMG_\d+__", "", htxt).strip():
                        blocks.append(f"{'#' * lvl} {htxt}")
                    else:
                        for chunk in re.split(r"\s+", htxt):
                            if chunk:
                                blocks.append(chunk)
            elif tag == "hr":
                flush_inline()
                blocks.append("---")
            elif tag == "pre":
                flush_inline()
                code = self._render_pre(c)
                if code:
                    blocks.append(code)
            elif tag == "table":
                flush_inline()
                tbl = self._render_table(c)
                if tbl:
                    blocks.append(tbl)
            elif tag in ("ul", "ol"):
                flush_inline()
                lst = self._render_list(c)
                if lst:
                    blocks.append(lst)
            elif tag == "blockquote":
                flush_inline()
                sub = self._render_blocks(c)
                if sub:
                    quoted_lines = []
                    for sb in sub:
                        for ln in sb.splitlines():
                            quoted_lines.append(f"> {ln}" if ln.strip() else ">")
                        quoted_lines.append(">")
                    while quoted_lines and quoted_lines[-1] == ">":
                        quoted_lines.pop()
                    blocks.append("\n".join(quoted_lines))
            elif tag == "figure":
                flush_inline()
                sub = self._render_blocks(c)
                blocks.extend(sub)
            elif tag == "figcaption":
                flush_inline()
                cap = re.sub(r"\s+", " ", self._render_inline(c)).strip()
                if cap:
                    blocks.append(f"*{cap}*")
            elif tag == "img":
                flush_inline()
                tok = self._render_inline(c).strip()
                if tok:
                    blocks.append(tok)
            elif tag in ("p", "div", "section", "article", "main", "header"):
                has_block_child = any(
                    gc.tag in ("p", "div", "section", "article", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "ul", "ol", "table", "figure", "hr")
                    for gc in c.children
                )
                flush_inline()
                if has_block_child:
                    blocks.extend(self._render_blocks(c))
                else:
                    txt = self._render_inline(c).strip()
                    if txt:
                        for chunk in re.split(r"\n{2,}", txt):
                            ch = chunk.strip()
                            if ch:
                                blocks.append(ch)
            else:
                inline_buf.append(self._render_inline(c))

        flush_inline()
        return blocks


def download_images(urls: list[str], referer: str, slug: str, dry_run: bool = False) -> tuple[dict[int, str | None], dict[int, str], dict[int, tuple[int, int, str, int]]]:
    if not dry_run:
        ATTACHMENTS_DIR.mkdir(parents=True, exist_ok=True)
    results: dict[int, str | None] = {}
    hashes: dict[int, str] = {}
    dims: dict[int, tuple[int, int, str, int]] = {}

    def fetch_one(idx_url):
        idx, img_url = idx_url
        data = None
        for ref in (referer, ""):
            try:
                data, _ = curl_fetch(img_url, referer=ref, timeout=20, retries=1)
                if data:
                    break
            except Exception:
                continue
        if not data:
            return idx, None, "", (0, 0, "", 0)
        ext = detect_image_ext(data, img_url)
        if is_junk_image(data, ext):
            return idx, None, "", (0, 0, "", 0)
        w, h = image_dimensions(data, ext)
        content_hash = hashlib.sha1(data).hexdigest()[:10]
        fname = f"{slug}-{idx:02d}-{content_hash}.{ext}"
        if not dry_run:
            dest = ATTACHMENTS_DIR / fname
            if not dest.exists():
                dest.write_bytes(data)
        return idx, fname, content_hash, (w, h, ext, len(data))

    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        seen_hashes: dict[str, str] = {}
        for idx, fname, chash, dim in pool.map(fetch_one, enumerate(urls, start=1)):
            if fname and chash in seen_hashes:
                if not dry_run:
                    dup_path = ATTACHMENTS_DIR / fname
                    if dup_path.exists() and fname != seen_hashes[chash]:
                        dup_path.unlink(missing_ok=True)
                results[idx - 1] = seen_hashes[chash]
                hashes[idx - 1] = chash
                dims[idx - 1] = dim
            else:
                if fname and chash:
                    seen_hashes[chash] = fname
                results[idx - 1] = fname
                hashes[idx - 1] = chash
                dims[idx - 1] = dim
    return results, hashes, dims


def main():
    parser = argparse.ArgumentParser(description="Clip a web or WeChat article into ACdian with embedded images.")
    parser.add_argument("url", help="Article URL to clip")
    parser.add_argument("--folder", default="wandering-wondering", help="Target folder inside ACdian vault")
    parser.add_argument("--title", default="", help="Optional custom note title")
    parser.add_argument("--no-cover", action="store_true", help="Do not embed cover image")
    parser.add_argument("--overwrite", action="store_true", help="Overwrite existing note with the same title")
    parser.add_argument("--html-file", default="", help="Read pre-fetched HTML from file path (or '-' for stdin) instead of fetching URL")
    parser.add_argument("--dry-run", action="store_true", help="Parse and print summary without writing files")
    parser.add_argument("--json", action="store_true", help="Output result as JSON")
    args = parser.parse_args()

    if args.html_file == "-":
        raw_html = sys.stdin.read()
    elif args.html_file:
        raw_html = pathlib.Path(args.html_file).read_text(encoding="utf-8", errors="ignore")
    else:
        raw_bytes, ctype = curl_fetch(args.url)
        raw_html = decode_html(raw_bytes, ctype)

    block_reason = detect_block_reason(raw_html, args.url)
    if block_reason:
        print(f"BLOCKED: {block_reason}. Capture rendered HTML in browser and pass --html-file.", file=sys.stderr)
        sys.exit(2)

    meta = extract_meta(raw_html, args.url)
    is_wechat = "mp.weixin.qq.com" in args.url
    dom = parse_dom(raw_html)
    main_node = select_main_node(dom, args.url)
    prune_noise(main_node, is_wechat=is_wechat)

    renderer = MarkdownRenderer(args.url)
    body_md = renderer.render(main_node)
    if len(body_md) < 40:
        print("FAILED: Extracted article body is too short (likely JS-rendered or login-gated). Use --html-file.", file=sys.stderr)
        sys.exit(1)

    title = sanitize_filename(args.title or meta["title"] or "Clipped Article")
    body_md = drop_duplicate_title_heading(body_md, [meta.get("title") or "", title])
    slug = "clip-" + hashlib.sha1(args.url.encode("utf-8")).hexdigest()[:8]

    all_imgs = list(renderer.images)
    cover_idx = None
    body_starts_with_img = body_md.lstrip().startswith("__ACDIAN_IMG_")
    if not args.no_cover and not body_starts_with_img and meta["cover"] and meta["cover"] not in all_imgs:
        cover_idx = len(all_imgs)
        all_imgs.append(meta["cover"])

    saved_imgs, img_hashes, img_dims = download_images(all_imgs, referer=args.url, slug=slug, dry_run=args.dry_run) if all_imgs else ({}, {}, {})

    hash_counts = Counter(
        img_hashes.get(i, "")
        for i in range(len(renderer.images))
        if saved_imgs.get(i) and img_hashes.get(i)
    )
    dropped_fnames = set()
    for i in range(len(renderer.images)):
        fname = saved_imgs.get(i)
        if not fname:
            continue
        w, h, ext, size = img_dims.get(i, (0, 0, "", 0))
        chash = img_hashes.get(i, "")
        is_dup_small = hash_counts.get(chash, 0) >= 2 and (
            (ext == "gif" and size < 80000) or (w > 0 and h > 0 and w <= 500 and h <= 300)
        )
        is_wechat_divider_gif = (
            is_wechat and ext == "gif" and size < 30000 and w > 0 and h > 0 and w <= 400 and h <= 200
        )
        if is_dup_small or is_wechat_divider_gif:
            saved_imgs[i] = None
            dropped_fnames.add(fname)

    if is_wechat and renderer.images:
        last_idx = len(renderer.images) - 1
        last_tok = f"__ACDIAN_IMG_{last_idx}__"
        if body_md.rstrip().endswith(last_tok):
            w, h, ext, _ = img_dims.get(last_idx, (0, 0, "", 0))
            if ext == "gif" and h > 0 and (w / h) >= 3.2:
                drop_fname = saved_imgs.get(last_idx)
                saved_imgs[last_idx] = None
                if drop_fname:
                    dropped_fnames.add(drop_fname)

    if dropped_fnames and not args.dry_run:
        kept_fnames = {v for v in saved_imgs.values() if v}
        for fname in dropped_fnames - kept_fnames:
            (ATTACHMENTS_DIR / fname).unlink(missing_ok=True)

    for i in range(len(renderer.images)):
        token = f"__ACDIAN_IMG_{i}__"
        fname = saved_imgs.get(i)
        body_md = body_md.replace(token, f"![[{fname}]]" if fname else "")

    body_md = re.sub(r"\n{3,}", "\n\n", body_md).strip()

    cover_line = ""
    if cover_idx is not None and saved_imgs.get(cover_idx):
        cover_hash = img_hashes.get(cover_idx, "")
        body_hashes = {img_hashes.get(i, "") for i in range(len(renderer.images)) if saved_imgs.get(i)}
        if not cover_hash or cover_hash not in body_hashes:
            cover_line = f"![[{saved_imgs[cover_idx]}]]\n\n"

    fm = ["---"]
    if meta["author"]:
        safe_author = meta["author"].replace('"', '\\"')
        fm.append(f'author: "{safe_author}"')
    fm.append(f'source: "{args.url}"')
    if meta["published"]:
        fm.append(f'published: {meta["published"]}')
    fm.append(f"clipped: {datetime.date.today().isoformat()}")
    fm.append("---")

    full_md = "\n".join(fm) + "\n\n" + cover_line + body_md + "\n"

    target_dir = VAULT_ROOT / args.folder
    dest = target_dir / f"{title}.md"
    if not args.overwrite and not args.dry_run:
        n = 2
        while dest.exists():
            dest = target_dir / f"{title}-{n}.md"
            n += 1

    if not args.dry_run:
        target_dir.mkdir(parents=True, exist_ok=True)
        dest.write_text(full_md, encoding="utf-8")

    unique_imgs = {v for v in saved_imgs.values() if v}
    result = {
        "saved": str(dest),
        "title": title,
        "author": meta["author"],
        "published": meta["published"],
        "images": len(unique_imgs),
        "chars": len(body_md),
        "dry_run": args.dry_run,
    }
    if args.json:
        print(json.dumps(result, ensure_ascii=False, indent=2))
    else:
        print(f"SAVED: {dest}" + (" (dry-run)" if args.dry_run else ""))
        print(f"TITLE: {title}")
        print(f"AUTHOR: {meta['author']}")
        print(f"IMAGES: {len(unique_imgs)}")
        print(f"CHARS: {len(body_md)}")


if __name__ == "__main__":
    main()
