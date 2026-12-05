# 設定の検索の索引を作る：Dock.swift の PanelContent の中の Toggle・Picker・row・irow・Button・note の文字を、パネルごとに集めて
#   Sources/S3Walk/SearchIndex.swift に書く（make-app.sh がビルドの前に動かす）。使い方：python3 -I tools/gen_search_index.py
import re, os
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = open(os.path.join(root, 'Sources/S3Walk/Dock.swift'), encoding='utf-8').read()
i = src.index('struct PanelContent: View {'); j = src.index('\n}\n', i)
body = src[i:j]
items = []; panel = None
lit = r'"((?:[^"\\]|\\.)*)"'
for line in body.split('\n'):
    m = re.match(r'\s*case \.(\w+):', line)
    if m: panel = m.group(1); continue
    if not panel: continue
    for kind, pat in [('set', r'(?:Toggle|Picker|row|irow)\(\s*' + lit), ('btn', r'Button\(\s*' + lit), ('note', r'note\(\s*' + lit)]:
        for mm in re.finditer(pat, line):
            t = mm.group(1)
            t = re.sub(r'\\\(.*?\)', '', t).replace('\\"', '"').strip()
            if len(t) < 2: continue
            items.append((panel, kind, t))
# 自分の道のパネル（CustomRoute.swift の CustomRoutePanel）も「決まった道」のパネルとして。選ぶ札（Text(...).tag）の文字も入れる（「おまかせ」で探せるように）
src2 = open(os.path.join(root, 'Sources/S3Walk/CustomRoute.swift'), encoding='utf-8').read()
body2 = src2[src2.index('struct CustomRoutePanel: View {'):]
for line in body2.split('\n'):
    for kind, pat in [('set', r'(?:Toggle|Picker)\(\s*' + lit), ('set', r'Text\(\s*' + lit + r'\)\.tag'), ('btn', r'Button\(\s*' + lit), ('note', r'Text\(\s*' + lit + r'\)\s*$'), ('note', r'Text\(\s*' + lit + r'\)\.font\(\.caption\)'), ('set', r'Text\(\s*' + lit + r'\)\.font\(\.caption\.bold')]:
        for mm in re.finditer(pat, line):
            t = re.sub(r'\\\(.*?\)', '', mm.group(1)).replace('\\"', '"').strip()
            if len(t) >= 2: items.append(('path', kind, t))
seen = set(); out = []
for p, k, t in items:
    if (p, t) in seen: continue
    seen.add((p, t)); out.append((p, k, t))
def q(s): return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'
lines = ['// 自動で作る（tools/gen_search_index.py）。手で直さない', '// 設定の検索の索引：(パネル, 種類 set・btn・note, 文字)',
         'let searchIndex: [(PanelID, String, String)] = [']
lines += ['    (.%s, %s, %s),' % (p, q(k), q(t)) for p, k, t in out]
lines += [']', '']
# 中身が同じ時は書かない（書くとファイルが新しくなり、swift build が全部を組み立て直す。本番の組み立てで約 5 分）
dst = os.path.join(root, 'Sources/S3Walk/SearchIndex.swift'); txt = '\n'.join(lines)
old = open(dst, encoding='utf-8').read() if os.path.exists(dst) else None
if old != txt: open(dst, 'w', encoding='utf-8').write(txt)
print('索引', len(out))
