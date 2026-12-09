"""Proves the D-140 split of game/gameplay.gd was cut and paste only.

Every top-level block of the original one-file gameplay.gd (a func, var, const, signal or enum, with the comment
lines directly above it) must appear byte-identical, exactly once, across game/parts/*.gd and the new
game/gameplay.gd, and nothing else may have been added but `extends` lines, `##` headers, blank lines and
`# ----` section lines. It also looks for an upward call: a part using something only a part above it defines
(Godot would refuse to compile that; this says where).

Run from the project folder:  python tools/split_check.py [git ref of the one-file gameplay.gd, default 666f3ba]
A dev tool: not loaded by the game.
"""
import glob
import os
import re
import subprocess
import sys

DECL = re.compile(r'^(?:static func|func|var|const|signal|enum)\s+([A-Za-z_]\w*)')


def parse(text):
    """Top-level blocks [(name, text)] and the loose lines that belong to none (headers, separators, blanks)."""
    lines = text.split('\n')
    n = len(lines)

    def is_top(line):
        return line != '' and not line[0].isspace() and line[0] not in ']})'

    def next_code(i):
        while i < n and (lines[i].strip() == '' or lines[i].startswith('#')):
            i += 1
        return i

    blocks, loose, pending = [], [], []
    i = 0
    while i < n:
        line = lines[i]
        m = DECL.match(line)
        if m:
            start = i
            i += 1
            while i < n:
                li = lines[i]
                if li.strip() == '' or not is_top(li):
                    i += 1
                    continue
                if li.startswith('#'):
                    j = next_code(i)
                    if j < n and not is_top(lines[j]) and lines[j] != '':
                        i = j  # a comment at column 0 inside a function body
                        continue
                break
            body = lines[start:i]
            tail = 0
            while body and (body[-1].strip() == '' or body[-1].startswith('#')):
                body.pop()
                tail += 1
            i -= tail
            blocks.append((m.group(1), '\n'.join(pending + body)))
            pending = []
            continue
        if line.startswith('#') and not line.startswith('# ---'):
            pending.append(line)  # a comment: it belongs to the declaration right under it, if any
        else:
            if line.strip() == '' or line.startswith('# ---'):
                loose.extend(pending)
                pending = []
            loose.append(line)
        i += 1
    loose.extend(pending)
    return blocks, loose


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    ref = sys.argv[1] if len(sys.argv) > 1 else '666f3ba'
    original = subprocess.check_output(['git', '-C', root, 'show', ref + ':game/gameplay.gd']).decode()
    orig_blocks, _ = parse(original)
    files = sorted(glob.glob(os.path.join(root, 'game', 'parts', '*.gd'))) + [os.path.join(root, 'game', 'gameplay.gd')]
    found = {}  # block text -> [file]
    where = {}  # name -> part index
    problems = []
    for idx, path in enumerate(files):
        text = open(path, encoding='utf-8').read()
        blocks, loose = parse(text)
        for name, body in blocks:
            found.setdefault(body, []).append(os.path.basename(path))
            where[name] = idx
        for line in loose:
            if line.strip() and not (line.startswith('##') or line.startswith('# ---') or line.startswith('extends ')):
                problems.append('%s: a loose line that is not a header: %r' % (os.path.basename(path), line))
    orig_texts = set()
    for name, body in orig_blocks:
        orig_texts.add(body)
        hits = found.get(body, [])
        if len(hits) != 1:
            problems.append('%s: found %d times %s' % (name, len(hits), hits))
    for body, hits in found.items():
        if body not in orig_texts:
            problems.append('new or changed block in %s: %s' % (hits, body.split('\n')[0][:90]))
    # Upward use: a name used in a part but defined only in a part above it (strings and comments left out)
    defined = {name: where[name] for name, _ in orig_blocks if name in where}
    for name, body in orig_blocks:
        if name not in where:
            continue
        code = '\n'.join(re.sub(r'"(?:[^"\\]|\\.)*"', '""', l).split('#')[0] for l in body.split('\n'))
        for tok in set(re.findall(r'(?<![.\w])([A-Za-z_]\w*)\s*\(', code)) | set(re.findall(r'(?<![.\w])([A-Z][A-Z_0-9]+)\b', code)):
            if tok in defined and defined[tok] > where[name]:
                problems.append('upward: %s (%s) uses %s (%s)' % (name, os.path.basename(files[where[name]]),
                                                               tok, os.path.basename(files[defined[tok]])))
    print('split_check: %d blocks in the original, %d files' % (len(orig_blocks), len(files)))
    for p in problems:
        print('  ' + p)
    print('CLEAN' if not problems else '%d problem(s)' % len(problems))
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
