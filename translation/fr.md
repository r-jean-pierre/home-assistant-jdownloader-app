# App JDownloader 2 pour Home Assistant

[Présentation du dépôt](../README.md) · [English guide](en.md)

![Bureau JDownloader 2 dans Home Assistant via Ingress](../docs/images/jdownloader-home-assistant.webp)

## Installer depuis le Store Home Assistant

1. Dans Home Assistant, ouvre **Paramètres → Applications → Installer une application → Dépôts**.
2. Ajoute `https://github.com/r-jean-pierre/home-assistant-jdownloader-app`.
3. Sélectionne **JDownloader 2**, puis clique sur **Installer** et **Démarrer**.
4. Depuis la page de l’App, clique sur **Ouvrir l’interface Web**. Active **Afficher dans la barre latérale** pour y accéder plus vite.

Home Assistant ouvre le bureau via Ingress. Le Store utilise une image précompilée pour ton architecture depuis GitHub Container Registry.

## Choisir la destination des téléchargements

| Emplacement | Chemin |
| --- | --- |
| Destination par défaut dans JDownloader | `/output/jdownloader` |
| Dossier correspondant dans Home Assistant | `/share/jdownloader` |
| Réglages et historique persistants de l’App | `/config` |

Pour une nouvelle installation, la destination par défaut est `/output/jdownloader`. Chaque paquet peut utiliser une autre destination. Vérifie ses réglages si un téléchargement arrive ailleurs.

Sans montage réseau configuré sur `/share/jdownloader`, les téléchargements envoyés vers `/output/jdownloader` utilisent le stockage local de Home Assistant. Lorsqu’un montage SMB ou NFS y est configuré, ces téléchargements utilisent le serveur tant que le partage est monté et disponible. Une interruption réseau peut provoquer des erreurs de téléchargement sans que JDownloader bascule vers le stockage local.

### Utiliser un partage SMB

1. Dans Home Assistant, ouvre **Paramètres → Système → Stockage → Ajouter un stockage réseau**.
2. Saisis `jdownloader` comme **Nom**, choisis **Partage** comme **Utilisation**, puis **Samba/Windows (CIFS)**.
3. Dans **Serveur**, indique le nom d’hôte ou l’adresse IP du serveur SMB. Dans **Partage distant**, indique le nom du partage exporté par le serveur. Utilise un compte autorisé à écrire sur ce partage.
4. Si tous les téléchargements doivent rester sur le réseau, active **Exiger un stockage SMB ou NFS** dans la configuration de l’App avant de la démarrer.
5. Démarre l’App, ajoute un petit fichier de test et vérifie que sa destination de paquet se trouve sous `/output/jdownloader`. Télécharge-le, puis vérifie sa présence et sa taille sur le serveur SMB lorsqu’il est marqué **Terminé** dans JDownloader.

Les [instructions sur les droits CIFS](../jdownloader/DOCS.md#cifs-write-permissions) détaillent les permissions utilisées par cette version.

L’App valide ses options avant de créer le dossier de téléchargement et refuse les options mal formées ou une valeur non booléenne pour **Exiger un stockage SMB ou NFS**. Lorsque l’option est activée, elle vérifie le système de fichiers au démarrage et s’arrête sans créer de dossier local si le montage SMB ou NFS est absent ou invalide. L’App ne surveille pas la disponibilité du stockage pendant les téléchargements. Arrête l’App avant de retirer ou modifier un montage réseau, puis redémarre-la lorsque le montage est prêt.

Pour limiter le tas Java, ajoute une seule valeur `-Xmx`, par exemple `-Xmx512m`, au fichier persistant `/config/JDownloader2.vmoptions`, puis redémarre l’App. Les autres composants de l’App utilisent aussi de la mémoire.

## Configuration et mises à jour

L’App du Store garde ses réglages et son historique dans son propre volume `/config`. Avant une mise à jour de l’App, une migration ou l’import d’une configuration existante, sauvegarde l’App. Si le prototype local `local_jdownloader` est installé, l’App du Store démarre avec une configuration distincte. Arrête l’ancienne instance avant d’importer les réglages ou de lancer la même file de téléchargements dans l’App du Store.

### Sauvegardes et restauration

Une sauvegarde terminée de l’App conserve sa configuration persistante, notamment les réglages et l’historique JDownloader sous `/config`, mais exclut les téléchargements sous `/output/jdownloader`.

- **Stockage local :** les fichiers du partage local `/share` peuvent être inclus séparément dans une sauvegarde des dossiers partagés.
- **Stockage SMB/NFS :** les sauvegardes des dossiers partagés excluent les fichiers des montages SMB/NFS gérés par Home Assistant. Sauvegarde ces fichiers séparément sur le serveur de fichiers.

Une sauvegarde à froid arrête temporairement une App en cours d’exécution. Supervisor tente ensuite de la redémarrer, mais un téléchargement actif ne reprendra pas nécessairement. Après une restauration, si tu utilises un stockage réseau, vérifie qu’il est disponible et que chaque paquet utilise la bonne destination avant de reprendre les téléchargements. La liste et l’historique restaurés peuvent ne pas correspondre aux fichiers présents sur le stockage local ou le serveur réseau.

Les sauvegardes peuvent contenir des réglages sensibles et des informations de compte. Protège les fichiers de sauvegarde et conserve la clé de récupération Home Assistant en lieu sûr.

## Dépannage

- **L’installation affiche `401 Unauthorized`.** Vérifie que le package conteneur `home-assistant-jdownloader-app` dans GitHub Packages est public et porte le tag d’image correspondant à la version de l’App.
- **Le bureau ne s’ouvre pas.** Vérifie que l’App tourne, puis clique sur **Ouvrir l’interface Web** depuis Home Assistant. Consulte le journal de l’App si la page ne charge toujours pas.
- **Le journal affiche `ERROR: Unable to create download directory at ...`.** Vérifie la disponibilité du stockage et les droits d’écriture. Si un fichier ordinaire occupe la destination, examine-le et sauvegarde-le avant toute modification.
- **Un téléchargement terminé est absent du serveur SMB.** Vérifie l’état du stockage réseau dans Home Assistant, la destination du paquet dans JDownloader et les droits d’écriture côté serveur.
- **Un téléchargement demande un captcha.** Tu peux lier un compte dans les réglages MyJDownloader de JDownloader pour utiliser le [service MyJDownloader](https://my.jdownloader.org/).

Consulte la [politique de sécurité](../SECURITY.md) pour signaler une vulnérabilité et les [notices des logiciels tiers](../NOTICE.md) pour les composants de l’image.
