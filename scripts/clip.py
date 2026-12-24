#!/usr/bin/env python3
import argparse
import concurrent.futures
import datetime
import hashlib
import html
import os
import pathlib
import re
import subprocess
import sys
import urllib.parse
from html.parser import HTMLParser

VAULT_ROOT = pathlib.Path.home() / "Library/Mobile Documents/iCloud~com~acdian~reader/Documents"
ATTACHMENTS_DIR = VAULT_ROOT / "Attachments"
USER_AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"


def curl_get(url: str, referer: str = "", timeout: int = 20) -> bytes:
    cmd = ["curl", "-fsSL", "--max-time", str(timeout), "-A", USER_AGENT, "-H", "Accept-Language: zh-CN,zh;q=0.9,en;q=0.8"]
    if referer:
        cmd += ["-H", f"Referer: {referer}"]
    cmd.append(url)
    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if res.returncode != 0:
        raise RuntimeError(res.stderr.decode("utf-8", "ignore").strip() or f"curl exit {res.returncode}")
    return res.stdout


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


def extract_element_by_id(raw_html: str, elem_id: str) -> str:
    m = re.search(rf'<([a-zA-Z0-9]+)\b[^>]*\bid=["\']{re.escape(elem_id)}["\'][^>]*>', raw_html, re.I)
    if not m:
        return ""
    tag = m.group(1).lower()
    start = m.end()
    depth = 1
    pos = start
    pattern = re.compile(rf"<(/?){tag}\b[^>]*>", re.I)
    for tok in pattern.finditer(raw_html, start):
        if tok.group(1) == "/":
            depth -= 1
            if depth == 0:
                return raw_html[start:tok.start()]
        else:
            if not tok.group(0).endswith("/>"):
                depth += 1
        pos = tok.end()
    return raw_html[start:pos]


def extract_tag_block(raw_html: str, tag: str) -> str:
    m = re.search(rf"<{tag}\b[^>]*>(.*?)</{tag}>", raw_html, re.I | re.S)
    return m.group(1) if m else ""


def extract_meta(raw_html: str, url: str) -> dict:
    def first_match(patterns):
        for pat in patterns:
            m = re.search(pat, raw_html, re.I | re.S)
            if m:
                val = html.unescape(m.group(1)).strip()
                if val:
                    return val
        return ""

    title = first_match([
        r'<meta\s+property=["\']og:title["\']\s+content=["\']([^"\']+)["\']',
        r'<meta\s+content=["\']([^"\']+)["\']\s+property=["\']og:title["\']',
        r'var\s+msg_title\s*=\s*["\']([^"\']+)["\']',
        r'<title[^>]*>(.*?)</title>',
    ])
    author = first_match([
        r'var\s+nickname\s*=\s*htmlDecode\(["\']([^"\']+)["\']\)',
        r'<meta\s+name=["\']author["\']\s+content=["\']([^"\']+)["\']',
        r'<meta\s+property=["\']og:article:author["\']\s+content=["\']([^"\']+)["\']',
        r'<a[^>]*id=["\']js_name["\'][^>]*>(.*?)</a>',
    ])
    author = re.sub(r"<[^>]+>", "", author).strip()
    cover = first_match([
        r'<meta\s+property=["\']og:image["\']\s+content=["\']([^"\']+)["\']',
        r'<meta\s+content=["\']([^"\']+)["\']\s+property=["\']og:image["\']',
        r'var\s+msg_cdn_url\s*=\s*["\']([^"\']+)["\']',
    ])
    published = ""
    ct = re.search(r'var\s+ct\s*=\s*["\'](\d{10})["\']', raw_html)
    if ct:
        published = datetime.date.fromtimestamp(int(ct.group(1))).isoformat()
    else:
        pub = first_match([
            r'<meta\s+property=["\']article:published_time["\']\s+content=["\'](\d{4}-\d{2}-\d{2})',
        ])
        if pub:
            published = pub
    return {"title": title, "author": author, "cover": cover, "published": published, "url": url}


class ArticleMarkdownConverter(HTMLParser):
    SKIP_TAGS = {"script", "style", "noscript", "svg", "nav", "footer", "aside", "iframe", "button", "form"}
    BLOCK_TAGS = {"p", "div", "section", "article", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "ul", "ol", "li", "hr", "figure", "figcaption", "table", "tr"}

    def __init__(self, base_url: str):
        super().__init__(convert_charrefs=True)
        self.base_url = base_url
        self.skip_depth = 0
        self.out = []
        self.images = []
        self.in_pre = False
        self.in_code = False
        self.in_blockquote = 0
        self.list_stack = []
        self.bold_depth = 0
        self.link_stack = []
        self.heading_level = 0
        self.buf = []

    def _flush_buf(self):
        if not self.buf:
            return
        text = "".join(self.buf)
        self.buf = []
        if not self.in_pre:
            text = re.sub(r"[ \t\r\n]+", " ", text)
        self.out.append(text)

    def _ensure_break(self, count: int = 2):
        self._flush_buf()
        joined = "".join(self.out[-4:])
        trailing = len(joined) - len(joined.rstrip("\n"))
        if trailing < count:
            self.out.append("\n" * (count - trailing))

    def _prefix(self) -> str:
        if self.in_blockquote > 0:
            return "> " * self.in_blockquote
        return ""

    def handle_starttag(self, tag, attrs):
        tag = tag.lower()
        attr = dict(attrs)
        if tag in self.SKIP_TAGS:
            self.skip_depth += 1
            return
        if self.skip_depth > 0:
            return

        if tag == "img":
            src = (attr.get("data-src") or attr.get("src") or "").strip()
            if src and not src.startswith("data:"):
                full = urllib.parse.urljoin(self.base_url, src)
                token = f"__ACDIAN_IMG_{len(self.images)}__"
                self.images.append(full)
                self._ensure_break(2)
                self.out.append(f"{self._prefix()}{token}\n\n")
            return

        if tag == "br":
            self._flush_buf()
            self.out.append("\n" + self._prefix())
            return

        if tag == "hr":
            self._ensure_break(2)
            self.out.append("---\n\n")
            return

        if tag in ("h1", "h2", "h3", "h4", "h5", "h6"):
            self._ensure_break(2)
            lvl = max(2, min(4, int(tag[1])))
            self.heading_level = lvl
            self.out.append("#" * lvl + " ")
            return

        if tag == "blockquote":
            self._ensure_break(2)
            self.in_blockquote += 1
            self.out.append(self._prefix())
            return

        if tag == "pre":
            self._ensure_break(2)
            self.in_pre = True
            self.out.append("```\n")
            return

        if tag == "code" and not self.in_pre:
            self.in_code = True
            self.buf.append("`")
            return

        if tag in ("strong", "b"):
            self.bold_depth += 1
            if self.bold_depth == 1 and not self.heading_level:
                self.buf.append("**")
            return

        if tag == "a":
            href = (attr.get("href") or "").strip()
            if href and href.startswith(("http://", "https://")):
                self.link_stack.append(href)
                self.buf.append("[")
            else:
                self.link_stack.append("")
            return

        if tag == "ul":
            self._ensure_break(2 if not self.list_stack else 1)
            self.list_stack.append(("ul", 0))
            return

        if tag == "ol":
            self._ensure_break(2 if not self.list_stack else 1)
            self.list_stack.append(("ol", 0))
            return

        if tag == "li":
            self._ensure_break(1)
            indent = "  " * max(0, len(self.list_stack) - 1)
            if self.list_stack:
                kind, idx = self.list_stack[-1]
                idx += 1
                self.list_stack[-1] = (kind, idx)
                marker = f"{idx}. " if kind == "ol" else "- "
            else:
                marker = "- "
            self.out.append(self._prefix() + indent + marker)
            return

        if tag in ("p", "figcaption"):
            self._ensure_break(2 if not self.list_stack else 1)
            if self.in_blockquote > 0:
                self.out.append(self._prefix())
            return

    def handle_endtag(self, tag):
        tag = tag.lower()
        if tag in self.SKIP_TAGS:
            self.skip_depth = max(0, self.skip_depth - 1)
            return
        if self.skip_depth > 0:
            return

        if tag in ("h1", "h2", "h3", "h4", "h5", "h6"):
            self._flush_buf()
            self.heading_level = 0
            self._ensure_break(2)
            return

        if tag == "blockquote":
            self._flush_buf()
            self.in_blockquote = max(0, self.in_blockquote - 1)
            self._ensure_break(2)
            return

        if tag == "pre":
            self._flush_buf()
            self.in_pre = False
            if not (self.out and self.out[-1].endswith("\n")):
                self.out.append("\n")
            self.out.append("```\n\n")
            return

        if tag == "code" and not self.in_pre:
            self.in_code = False
            self.buf.append("`")
            return

        if tag in ("strong", "b"):
            if self.bold_depth == 1 and not self.heading_level:
                self.buf.append("**")
            self.bold_depth = max(0, self.bold_depth - 1)
            return

        if tag == "a":
            href = self.link_stack.pop() if self.link_stack else ""
            if href:
                self.buf.append(f"]({href})")
            return

        if tag in ("ul", "ol"):
            if self.list_stack:
                self.list_stack.pop()
            self._ensure_break(2)
            return

        if tag in ("p", "figcaption", "li"):
            self._ensure_break(2 if tag != "li" else 1)
            return

    def handle_data(self, data):
        if self.skip_depth > 0:
            return
        if self.in_pre:
            self.buf.append(data)
        else:
            cleaned = data.replace("\u00a0", " ").replace("\u200b", "").replace("\ufeff", "")
            if cleaned:
                self.buf.append(cleaned)

    def markdown(self) -> str:
        self._flush_buf()
        text = "".join(self.out)
        lines = []
        for raw in text.splitlines():
            line = raw.rstrip()
            if line in (">", "> ", "**", "****"):
                continue
            line = re.sub(r"\*\*\s+\*\*", " ", line)
            line = re.sub(r"\*\*\*\*", "", line)
            line = re.sub(r"^\s*#{2,4}\s*$", "", line)
            lines.append(line)
        merged = "\n".join(lines)
        merged = re.sub(r"\n{3,}", "\n\n", merged).strip()
        return merged


def download_images(urls: list, referer: str, slug: str) -> dict:
    ATTACHMENTS_DIR.mkdir(parents=True, exist_ok=True)
    results = {}

    def fetch_one(idx_url):
        idx, img_url = idx_url
        try:
            data = curl_get(img_url, referer=referer, timeout=20)
            ext = detect_image_ext(data, img_url)
            if ext != "svg" and len(data) < 1500:
                return idx, None
            digest = hashlib.sha1(img_url.encode("utf-8")).hexdigest()[:8]
            fname = f"{slug}-{idx:02d}-{digest}.{ext}"
            dest = ATTACHMENTS_DIR / fname
            if not dest.exists():
                dest.write_bytes(data)
            return idx, fname
        except Exception:
            return idx, None

    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        for idx, fname in pool.map(fetch_one, enumerate(urls, start=1)):
            results[idx - 1] = fname
    return results


def main():
    parser = argparse.ArgumentParser(description="Clip a web or WeChat article into ACdian with embedded images.")
    parser.add_argument("url", help="Article URL to clip")
    parser.add_argument("--folder", default="wandering-wondering", help="Target folder inside ACdian vault")
    parser.add_argument("--title", default="", help="Optional custom note title")
    parser.add_argument("--no-cover", action="store_true", help="Do not embed cover image")
    parser.add_argument("--overwrite", action="store_true", help="Overwrite existing note with the same title")
    parser.add_argument("--html-file", default="", help="Read pre-fetched HTML from file path (or '-' for stdin) instead of fetching URL")
    args = parser.parse_args()

    if args.html_file == "-":
        raw_html = sys.stdin.read()
    elif args.html_file:
        raw_html = pathlib.Path(args.html_file).read_text(encoding="utf-8", errors="ignore")
    else:
        raw_html = curl_get(args.url).decode("utf-8", "ignore")
    meta = extract_meta(raw_html, args.url)

    is_wechat = "mp.weixin.qq.com" in args.url
    if is_wechat:
        body_html = extract_element_by_id(raw_html, "js_content")
    else:
        body_html = extract_tag_block(raw_html, "article") or extract_tag_block(raw_html, "main") or extract_tag_block(raw_html, "body") or raw_html

    if not body_html.strip():
        print("Failed to extract article body.", file=sys.stderr)
        sys.exit(1)

    conv = ArticleMarkdownConverter(args.url)
    conv.feed(body_html)
    body_md = conv.markdown()

    title = sanitize_filename(args.title or meta["title"] or "Clipped Article")
    slug = "clip-" + hashlib.sha1(args.url.encode("utf-8")).hexdigest()[:8]

    all_imgs = list(conv.images)
    cover_idx = None
    body_starts_with_img = body_md.lstrip().startswith("__ACDIAN_IMG_")
    if not args.no_cover and not body_starts_with_img and meta["cover"] and meta["cover"] not in all_imgs:
        cover_idx = len(all_imgs)
        all_imgs.append(meta["cover"])

    saved_imgs = download_images(all_imgs, referer=args.url, slug=slug) if all_imgs else {}

    for i in range(len(conv.images)):
        token = f"__ACDIAN_IMG_{i}__"
        fname = saved_imgs.get(i)
        body_md = body_md.replace(token, f"![[{fname}]]" if fname else "")

    body_md = re.sub(r"\n{3,}", "\n\n", body_md).strip()

    cover_line = ""
    if cover_idx is not None and saved_imgs.get(cover_idx):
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
    target_dir.mkdir(parents=True, exist_ok=True)
    dest = target_dir / f"{title}.md"
    if not args.overwrite:
        n = 2
        while dest.exists():
            dest = target_dir / f"{title}-{n}.md"
            n += 1
    dest.write_text(full_md, encoding="utf-8")

    img_saved_count = sum(1 for v in saved_imgs.values() if v)
    print(f"SAVED: {dest}")
    print(f"TITLE: {title}")
    print(f"AUTHOR: {meta['author']}")
    print(f"IMAGES: {img_saved_count}")
    print(f"CHARS: {len(body_md)}")


if __name__ == "__main__":
    main()
