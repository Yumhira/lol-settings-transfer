#!/usr/bin/env python3
"""Assemble les fichiers de src/ en un seul outil.

    python3 build.py

Produit dans dist/ : le .cmd, et le .exe plus le .zip si le compilateur MinGW-w64 est installé.
"""
import base64
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SRC, DIST = ROOT / 'src', ROOT / 'dist'
NAME = 'LoL - Settings Transfer'
CC, WINDRES = 'x86_64-w64-mingw32-gcc', 'x86_64-w64-mingw32-windres'

sys.path.insert(0, str(SRC))
import texts  # noqa: E402


def read(name):
    return (SRC / name).read_text(encoding='utf-8')


def assemble():
    texts.check()
    code = read('engine.ps1') + '@@TEXTS@@' + read('display.ps1') + "$xaml = @'\n" + read('window.xaml') + "'@\n\n" + read('window.ps1')

    # Tout texte affiché doit venir de texts.py, sinon il ne serait pas traduit.
    problems = []
    for line in code.split('\n'):
        bare = re.sub(r'(^|\s)#.*', '', re.sub(r'<!--.*?-->', '', line))
        if re.search(r'[éèêàçùôîœ«»]', bare):
            problems.append(f'texte non traduit : {bare.strip()[:120]}')
    ids = set(re.findall(r"'([a-z]+\.[a-z0-9]+)'", code)) | set(re.findall(r"[ML] '([a-z]+)'", code))
    problems += [f'texte inconnu : {i}' for i in sorted(ids) if i not in texts.S and not i.endswith(('.jpg', '.json', '.exe'))]
    if problems:
        sys.exit('\n'.join(problems))
    icon = base64.b64encode((SRC / 'no-account.jpg').read_bytes()).decode()
    return code.replace('@@TEXTS@@', texts.ps()).replace('@@NO_ACCOUNT@@', icon)


def build_exe(script):
    """Un petit lanceur, avec le script PowerShell ajouté à la fin."""
    launcher, temp = ROOT / 'launcher', DIST / 'launcher.exe'
    resources = DIST / 'app.o'
    subprocess.run([WINDRES, '-c', '65001', 'app.rc', str(resources)], cwd=launcher, check=True)
    subprocess.run([CC, '-Os', '-s', '-Wall', '-municode', '-mwindows', '-finput-charset=UTF-8', 'launcher.c', str(resources), '-o', str(temp)], cwd=launcher, check=True)
    body = script[script.index('#>\n') + 3:].replace('\n', '\r\n')
    (DIST / f'{NAME}.exe').write_bytes(temp.read_bytes() + ('\n#LOL-SCRIPT#\r\n' + body).encode())
    temp.unlink()
    resources.unlink()


def main():
    script = assemble()
    DIST.mkdir(exist_ok=True)
    (DIST / f'{NAME}.cmd').write_bytes(script.replace('\n', '\r\n').encode())
    if not shutil.which(CC):
        print('MinGW-w64 absent : seul le .cmd est construit.')
        return
    build_exe(script)
    with zipfile.ZipFile(DIST / f'{NAME}.zip', 'w', zipfile.ZIP_DEFLATED) as z:
        for ext in 'exe', 'cmd':
            z.write(DIST / f'{NAME}.{ext}', f'{NAME}.{ext}')
    print('\n'.join(f'{f.name} ({f.stat().st_size // 1024} Ko)' for f in sorted(DIST.iterdir())))


if __name__ == '__main__':
    main()
