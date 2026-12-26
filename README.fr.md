<p align="center"><img src="docs/icon.png" width="96" alt=""></p>
<h1 align="center">LoL - Settings Transfer</h1>
<p align="center">Copie tes réglages League of Legends d'un compte à un autre, en quatre étapes.<br>Par Yumhira · <a href="README.md">Read in English</a></p>

![Les quatre étapes : compte A, compte B, choix, rapport](docs/screens-fr.png)

## Ce que l'outil copie

- Les touches, lancement rapide compris
- Les réglages de souris, de mini-carte, de caméra et de son
- Les réglages d'interface et de jeu
- Les pages de runes
- Les sets d'objets

Tu choisis ce que tu veux copier. L'outil sauvegarde d'abord le compte B, vérifie chaque réglage à la fin et affiche un rapport de ce qui a marché ou non. Un clic suffit pour annuler le transfert.

## Télécharger

1. Prends `LoL - Settings Transfer.zip` dans la [page Releases](../../releases) et extrais-le.
2. Lance `LoL - Settings Transfer.exe`. Il faut Windows 10 (version 1803) ou plus récent.

Le fichier n'est pas encore signé, Windows peut donc afficher un avertissement : clique sur **Informations complémentaires**, puis **Exécuter quand même**.

Quand une nouvelle version sort, l'outil te prévient au lancement et peut se mettre à jour tout seul.

## Comment l'utiliser

1. Ouvre le client LoL et connecte-toi au **compte A**, celui à copier.
2. Clique sur **Oui, copier ses réglages**.
3. Dans le client, déconnecte-toi, puis connecte-toi au **compte B**. Laisse l'outil ouvert : il passe à la suite tout seul.
4. Désactive ce que tu ne veux pas, puis clique sur **Tout copier**.
5. Lis le rapport, ferme l'outil et lance ta partie.

Les sauvegardes sont dans `Documents\LoL - Settings Transfer`. L'outil existe en anglais, français, espagnol, allemand, italien et portugais. Il démarre en anglais, et la langue se change en haut à droite.

## Ce que l'outil ne peut pas copier

Le client LoL ne donne pas accès à ces réglages, il faut donc les faire dans le jeu :

- mode daltonien
- luminosité, contraste et gamma
- opacité de la mini-carte
- mode, zoom et secousses de caméra
- taille et position du chat et de la boutique
- affichage des FPS

## Bon à savoir

- **Aucun mot de passe.** Tu te connectes dans le client LoL. L'outil ne demande jamais tes identifiants.
- **Tes réglages restent sur ton PC.** L'outil parle au client LoL, sur ta machine. Au lancement, il demande aussi à GitHub sa dernière version, sans rien envoyer sur toi ni sur tes comptes. Ça se désactive dans **Instructions**. Le détail est dans le [README anglais](README.md#privacy).
- **Il ne touche pas au jeu lui-même.** Il lit et écrit les réglages par l'API locale du client, et attend si tu es en partie.
- **Il n'est pas officiel.** Riot Games ne l'a ni vérifié ni approuvé, tu l'utilises donc à tes risques.
- **Il est tout récent.** La version 1.0 a déjà copié les touches et les réglages de jeu entre de vrais comptes. Les pages de runes aussi. Les sets d'objets n'ont été testés qu'avec un faux client LoL pour l'instant. En cas de souci, ouvre une issue et colle le rapport.

## Le compiler toi-même

Il faut Python 3, et MinGW-w64 pour le `.exe`. Sans lui, tu n'as que le `.cmd` : le même outil en un seul script lisible, qui sert aussi aux tests.

```
python3 build.py             # résultat dans dist/
pwsh tests/engine.ps1        # transfert, annulation et rapports, avec un faux client LoL
```

Le détail des dossiers est dans le [README anglais](README.md#build-it-yourself). Pour corriger ou ajouter une traduction, modifie `src/texts.py`.

Le code est sous [licence MIT](LICENSE). Elle ne couvre pas les images de League of Legends, qui appartiennent à Riot Games.

---

LoL - Settings Transfer was created under Riot Games' ["Legal Jibber Jabber"](https://www.riotgames.com/en/legal) policy using assets owned by Riot Games. Riot Games does not endorse or sponsor this project.

LoL - Settings Transfer n'est pas approuvé par Riot Games et ne reflète pas les opinions de Riot Games ni de quiconque participe officiellement à la production ou à la gestion de ses jeux. Riot Games et les éléments associés sont des marques de Riot Games, Inc.
