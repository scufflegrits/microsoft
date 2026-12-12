#!/usr/bin/env python3
"""Check relative links in the repository's Markdown files.

Every target must be a file or folder tracked by Git (an ignored file works
locally but not on GitHub), and every #fragment must match a heading or an
explicit anchor in the target. Web links are not checked. Exit status: 0 if
every link resolves, 1 otherwise.
"""
import pathlib
import posixpath
import re
import subprocess
import sys
from urllib.parse import unquote

FENCE = re.compile(r"^[ >]*(`{3,}|~{3,})(.*)$")
INLINE = re.compile(r"\]\(\s*(<[^>]*>|[^()\s]*(?:\([^()\s]*\)[^()\s]*)*)(?:\s+[\"'][^)]*)?\s*\)")
REFERENCE = re.compile(r"^ {0,3}\[[^\]]+\]:\s*(\S+)")
ANCHOR = re.compile(r"<a\s[^>]*(?:id|name)=[\"']([^\"']+)")


def prose(text):
    """Yield (line number, line) outside fenced code blocks."""
    fence = None
    for number, line in enumerate(text.splitlines(), 1):
        match = FENCE.match(line)
        if fence:
            if match and match[1].startswith(fence) and not match[2].strip():
                fence = None
        elif match:
            fence = match[1]
        else:
            yield number, line


def anchors(text):
    """Return the fragments GitHub makes from the headings, plus <a id>s."""
    found, seen = set(), {}
    for _, line in prose(text):
        found.update(ANCHOR.findall(line))
        match = re.match(r"^ {0,3}#{1,6}\s+(.*?)(?:\s+#+)?\s*$", line)
        if match:
            title = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", match[1])
            slug = re.sub(r"[^\w\- ]", "", title.lower()).replace(" ", "-")
            count = seen.get(slug, 0)
            seen[slug] = count + 1
            found.add(f"{slug}-{count}" if count else slug)
    return found


def main():
    listed = subprocess.run(["git", "ls-files", "-z"], check=True, capture_output=True, text=True)
    tracked = {name for name in listed.stdout.split("\0") if name}
    folders = {str(parent) for name in tracked for parent in pathlib.PurePosixPath(name).parents}
    texts = {name: pathlib.Path(name).read_text(encoding="utf-8")
             for name in sorted(tracked) if name.endswith(".md")}
    known = {name: anchors(text) for name, text in texts.items()}
    checked = broken = 0
    for name, text in texts.items():
        for number, line in prose(text):
            line = re.sub(r"(`+)(?!`).*?(?<!`)\1(?!`)", "code", line)
            for link in INLINE.findall(line) + REFERENCE.findall(line):
                link = link.strip("<>")
                if not link or re.match(r"[a-zA-Z][a-zA-Z0-9+.-]*:|//", link):
                    continue
                checked += 1
                path, _, fragment = unquote(link).partition("#")
                target = posixpath.normpath(posixpath.join(posixpath.dirname(name), path)) if path else name
                problem = None
                if target not in tracked and target not in folders:
                    problem = "no tracked file or folder"
                elif fragment and target in known and fragment not in known[target]:
                    problem = "no such heading"
                if problem:
                    broken += 1
                    print(f"{name}:{number}: {link}: {problem}")
    print(f"{len(texts)} files, {checked} relative links, {broken} broken")
    return 1 if broken or not checked else 0


if __name__ == "__main__":
    sys.exit(main())
