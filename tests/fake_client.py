"""Faux client LoL : les mêmes adresses que le vrai, avec deux comptes inventés, A et B.

    python3 tests/fake_client.py DOSSIER [DOSSIER_LOCKFILE]

DOSSIER/control.json décide de ce qui se passe :
  account   "A", "B" ou null (personne de connecté)
  phase     phase de jeu, "None" par défaut
  slots     nombre de pages de runes possibles
  locked    les pages de runes ne sont pas encore débloquées
  ignore    réglages que le client accepte sans les appliquer
  refuse    refuse l'écriture des raccourcis
  slow      secondes d'attente à chaque écriture
DOSSIER/state.json dit après chaque écriture si A est intact et si B est revenu à son état de départ.
"""
import base64
import copy
import json
import ssl
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

WORK = Path(sys.argv[1])
LOCKFILE = Path(sys.argv[2] if len(sys.argv) > 2 else WORK) / 'lockfile'
TOKEN = 's3cr-t_X'


def hotkeys(letters, **others):
    spells = ['evtCastSpell1', 'evtCastSpell2', 'evtCastSpell3', 'evtCastSpell4', 'evtCastAvatarSpell1', 'evtCastAvatarSpell2']
    keys = {name: f'[{key}],[<Unbound>]' for name, key in zip(spells, letters)}
    keys.update({f'evt{i}': f'[{i}]' for i in range(140)})
    return {'GameEvents': {**keys, **others}}


def rune_page(number, name, style, shift=0, editable=True):
    return {'id': number, 'name': name, 'primaryStyleId': style, 'subStyleId': 8100,
            'selectedPerkIds': [8005 + shift, 9111, 9104, 8014, 8139, 8135, 5005, 5008, 5001],
            'isEditable': editable, 'isDeletable': editable, 'isTemporary': False, 'current': False}


def item_set(uid, title, champion, *items):
    block = {'type': 'Départ', 'items': [{'id': i, 'count': 1} for i in items], 'hideIfSummonerSpell': '', 'showIfSummonerSpell': ''}
    return {'uid': uid, 'title': title, 'mode': 'any', 'map': 'any', 'type': 'custom', 'sortrank': 0, 'startedFrom': 'blank',
            'associatedChampions': [champion], 'associatedMaps': [11], 'blocks': [block], 'preferredItemSlots': []}


GAME_A = {
    'General': {'GameMouseSpeed': 9, 'CursorScale': 0.22, 'CameraMode': 2, 'OffsetEdgepanSpeed': 0.5, 'EnableAudio': True, 'Theme': 'é'},
    'HUD': {'MinimapScale': 0.30000001192092896, 'FlipMiniMap': False, 'MapScrollSpeed': 0.5, 'GlobalScale': 0.0, **{f'Show{i}': True for i in range(60)}},
    'Volume': {f'v{i}': 0.75 for i in range(24)},
}
GAME_B = copy.deepcopy(GAME_A)
GAME_B['General']['GameMouseSpeed'] = 5
GAME_B['HUD'].update(MinimapScale=1.0, FlipMiniMap=True, GlobalScale=0.4, Show3=False)
GAME_B['Volume'].update(v1=0.1, v2=0.2, v3=0)
PRESETS = [rune_page(50 + i, f'Préréglage {i}', 8000, editable=False) for i in range(3)]

ACCOUNTS = {
    'A': {'me': {'gameName': 'Élodie', 'tagLine': 'EUW', 'puuid': 'A', 'profileIconId': 1, 'summonerId': 10}, 'game': GAME_A,
          'keys': hotkeys('azerdf', evtChampionOnly='[`]', evtPushToTalk='', evtPushToTalkTeam='', evtShowCharacterMenu='[c]'),
          'voice': {'autoJoin': True, 'pushToTalkKey': '', 'pushToTalkTeamKey': ''}, 'slots': 10,
          'runes': PRESETS + [rune_page(1, 'Jinx "ADC"', 8000), rune_page(2, 'Thresh été', 8400, 1), rune_page(3, 'Ahri mid', 8200, 2), rune_page(4, 'Lee Sin jgl', 8000, 3)],
          'sets': [item_set('u1', 'Jinx crit', 222, '1055', '3006'), item_set('u2', 'Thresh tank', 412, '3190')]},
    'B': {'me': {'gameName': 'Smurf du dimanche', 'tagLine': '0001', 'puuid': 'B', 'profileIconId': 2, 'summonerId': 11}, 'game': GAME_B,
          'keys': hotkeys('qwerfd', evt4='[p]', evtOnlyB='[b]', evtChampionOnly='[<Unbound>]', evtPushToTalk='[c]', evtPushToTalkTeam='[0]', evtShowCharacterMenu='[j]'),
          'voice': {'autoJoin': True, 'pushToTalkKey': '[c]', 'pushToTalkTeamKey': '[0]'}, 'slots': 4,
          'runes': PRESETS + [rune_page(11, 'Vieille page', 8000, 7), rune_page(12, 'Ahri mid', 8200, 2)],
          'sets': [item_set('u9', 'Set perso de B', 1, '1055')]},
}


def snapshot(account):
    """L'état d'un compte. L'ordre et les numéros des pages de runes ne comptent pas."""
    return json.dumps([account['game'], account['keys'], account['voice'], sorted(p['name'] for p in account['runes']), [s['title'] for s in account['sets']]], sort_keys=True)


START = {name: snapshot(account) for name, account in ACCOUNTS.items()}
next_page = 100


def write_state():
    (WORK / 'state.json').write_text(json.dumps({
        'intactA': snapshot(ACCOUNTS['A']) == START['A'], 'intactB': snapshot(ACCOUNTS['B']) == START['B'],
        'keysB': ACCOUNTS['B']['keys']['GameEvents'], 'setsB': [s['title'] for s in ACCOUNTS['B']['sets']],
        'runesB': [p['name'] for p in ACCOUNTS['B']['runes'] if p['isEditable']]}), encoding='utf-8')


def restore_voice(account):
    """Comme le vrai client, un peu après chaque écriture : le chat vocal remet ses touches et les retire aux autres raccourcis."""
    keys = account['keys']['GameEvents']
    for name, mine in ('evtPushToTalk', 'pushToTalkKey'), ('evtPushToTalkTeam', 'pushToTalkTeamKey'):
        value = account['voice'][mine]
        if '<Unbound>' in value:
            value = ''
        if value == keys[name].replace('[<Unbound>]', ''):
            continue
        for other in keys:
            if value and keys[other] == value:
                keys[other] = '[<Unbound>]'
        keys[name] = value
    write_state()


class Client(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *args):
        pass

    def reply(self, data=None, code=200):
        body = b'' if code == 204 else json.dumps(data, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def handle_call(self):
        global next_page
        body = self.rfile.read(int(self.headers.get('Content-Length') or 0))
        control = json.loads((WORK / 'control.json').read_text(encoding='utf-8-sig'))
        path, verb = self.path, self.command
        if self.headers.get('Authorization') != 'Basic ' + base64.b64encode(f'riot:{TOKEN}'.encode()).decode():
            return self.reply({}, 401)
        if not control.get('account'):
            return self.reply({'message': 'not logged in'}, 404)
        account = ACCOUNTS[control['account']]

        if path.endswith('/current-summoner'):
            return self.reply(account['me'])
        if path.endswith('/gameflow-phase'):
            return self.reply(control.get('phase', 'None'))
        if path.endswith('/ready') or path.endswith('/save'):
            return self.reply(True)

        if path.startswith('/lol-premade-voice/v1/gameClientUpdated'):
            return self.reply(code=204)  # vu sur de vrais comptes : ça ne suffit pas à changer la touche gardée par le chat vocal
        if path == '/lol-settings/v2/account/LCUPreferences/lol-premade-voice':
            if verb == 'PATCH':
                account['voice'] = {k: account['voice'][k] if k in control.get('ignore', []) else v for k, v in json.loads(body)['data'].items()}
                write_state()
            return self.reply({'data': account['voice'], 'schemaVersion': 1})

        if path.startswith('/lol-perks/v1/'):
            own = [p for p in account['runes'] if p['isEditable']]
            slots = control.get('slots', account['slots'])
            if path.endswith('/inventory'):
                return self.reply({'ownedPageCount': slots, 'customPageCount': len(own), 'isCustomPageCreationUnlocked': not control.get('locked')})
            if verb == 'GET':
                return self.reply(account['runes'])
            if verb == 'DELETE':
                account['runes'] = [p for p in account['runes'] if p['id'] != int(path.split('/')[-1])]
                write_state()
                return self.reply(code=204)
            if len(own) >= slots:
                return self.reply({'message': 'Max pages reached'}, 400)
            next_page += 1
            account['runes'].append({**rune_page(next_page, '', 0), **json.loads(body)})
            write_state()
            return self.reply(account['runes'][-1])

        if path.startswith('/lol-item-sets/'):
            assert f"/{account['me']['summonerId']}/" in path
            if verb == 'PUT':
                account['sets'] = json.loads(body)['itemSets']
                write_state()
                return self.reply(code=204)
            return self.reply({'accountId': 1, 'itemSets': account['sets'], 'timestamp': 1})

        kind = {'game-settings': 'game', 'input-settings': 'keys'}.get(path.split('/')[-1])
        if not kind:
            return self.reply({'message': 'unknown'}, 404)
        if verb == 'PATCH':
            time.sleep(control.get('slow', 0))
            if control.get('refuse') and kind == 'keys':
                return self.reply({'message': 'bad'}, 400)
            for section, values in json.loads(body).items():
                account[kind].setdefault(section, {}).update({k: v for k, v in values.items() if k not in control.get('ignore', [])})
            if kind == 'keys':
                threading.Timer(0.3, restore_voice, [account]).start()
            write_state()
        self.reply(account[kind])

    do_GET = do_PATCH = do_POST = do_PUT = do_DELETE = handle_call


WORK.mkdir(parents=True, exist_ok=True)
LOCKFILE.parent.mkdir(parents=True, exist_ok=True)
subprocess.run(['openssl', 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', 'key.pem', '-out', 'cert.pem', '-days', '2', '-subj', '/CN=localhost'],
               cwd=WORK, check=True, capture_output=True)
if not (WORK / 'control.json').exists():
    (WORK / 'control.json').write_text('{"account": null}')
write_state()
server = ThreadingHTTPServer(('127.0.0.1', 0), Client)
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(WORK / 'cert.pem', WORK / 'key.pem')
server.socket = tls.wrap_socket(server.socket, server_side=True)
LOCKFILE.write_text(f'LeagueClient:1:{server.server_port}:{TOKEN}:https')
server.serve_forever()
