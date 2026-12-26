#!/usr/bin/env python3
"""Assemble les fichiers de src/ en un seul outil.

    python3 build.py

Produit dans dist/ : le .cmd (le script seul, pour les tests), puis le .exe et son .zip si le compilateur MinGW-w64 est installé.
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
    """Un petit lanceur, avec le script PowerShell dans ses ressources : une signature, ajoutée à la fin du fichier, n'y touche pas."""
    launcher = ROOT / 'launcher'
    body = script[script.index('#>\n') + 3:].replace('\n', '\r\n')
    assert '#LOL-SCRIPT#' not in body and '#LOL-END#' not in body
    version = re.search(r"\$appVersion = '([\d.]+)'", script)[1]
    rc = (launcher / 'app.rc').read_text(encoding='utf-8').replace('@VERSION@', version).replace('@NUMBERS@', ','.join((version.split('.') + ['0'] * 3)[:4]))
    script_file, rc_file, resources = DIST / 'script.txt', DIST / 'app.rc', DIST / 'app.o'
    script_file.write_bytes(f'#LOL-SCRIPT#\r\n{body}\r\n#LOL-END#'.encode())
    rc_file.write_text(rc, encoding='utf-8')
    subprocess.run([WINDRES, '-c', '65001', '-I', str(DIST), '-I', str(launcher), str(rc_file), str(resources)], cwd=launcher, check=True)
    subprocess.run([CC, '-Os', '-s', '-Wall', '-municode', '-mwindows', '-finput-charset=UTF-8', 'launcher.c', str(resources), '-o', str(DIST / f'{NAME}.exe')], cwd=launcher, check=True)
    for f in script_file, rc_file, resources:
        f.unlink()


def main():
    script = assemble()
    DIST.mkdir(exist_ok=True)
    (DIST / f'{NAME}.cmd').write_bytes(script.replace('\n', '\r\n').encode())
    if not shutil.which(CC):
        print('MinGW-w64 absent : seul le .cmd est construit.')
        return
    build_exe(script)
    with zipfile.ZipFile(DIST / f'{NAME}.zip', 'w', zipfile.ZIP_DEFLATED) as z:
        z.write(DIST / f'{NAME}.exe', f'{NAME}.exe')
    print('\n'.join(f'{f.name} ({f.stat().st_size // 1024} Ko)' for f in sorted(DIST.iterdir())))


if __name__ == '__main__':
    main()
