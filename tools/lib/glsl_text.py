import re

COMMENT_RE = re.compile(r"/\*.*?\*/|//[^\n]*", re.S)
INCLUDE_RE = re.compile(r'^\s*#\s*include\s+"([^"]+)"')


def normalize(pre: str) -> list[str]:
    """glslang -E の本文からコメント・空行・#line を除き、行内の空白をそろえる"""
    out = []
    for line in COMMENT_RE.sub("", pre).splitlines():
        line = " ".join(line.split())
        if line and not line.startswith("#line"):
            out.append(line)
    return out
