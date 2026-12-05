# SimpleNvGpu — Licence non commerciale / Non-Commercial License

Version 1.0

**Copyright (c) 2026 ItzVyral**
All rights reserved, except as expressly granted below.

➡️ **[ENGLISH VERSION](#english)**

---

## Français (version de référence)

### 0. Définitions
« Le Logiciel » désigne le code source, la documentation, les fichiers de configuration et
tout binaire produit à partir de ce dépôt (projet SimpleNvGpu).
« Mention de copyright » désigne la mention « Copyright (c) 2026 ItzVyral » ainsi que toute
autre mention d'auteur ou d'attribution présente dans le Logiciel.
« Œuvre dérivée » désigne toute modification, adaptation, traduction ou tout travail intégrant
tout ou partie du Logiciel.

### 1. Droits accordés
Toute personne qui obtient une copie du Logiciel est autorisée, gratuitement, à l'utiliser,
le copier, l'étudier, le modifier, le fusionner et le redistribuer, ainsi que ses Œuvres
dérivées, UNIQUEMENT à des fins NON COMMERCIALES et sous réserve des conditions suivantes.

### 2. Interdiction de tout usage commercial
Il est interdit, sans l'accord écrit préalable de ItzVyral :

- a) de vendre le Logiciel ou une Œuvre dérivée, ou d'en faire payer l'accès ;
- b) de l'intégrer, en tout ou partie, dans un produit, un service, un matériel ou une offre
  commerciale ou payante (y compris un abonnement, un service d'installation, de
  configuration ou de support payant) ;
- c) de l'utiliser pour générer, directement ou indirectement, un revenu ou un avantage
  commercial (y compris par la publicité ou la monétisation).

### 3. Mentions de copyright obligatoires
La Mention de copyright « Copyright (c) 2026 ItzVyral », ainsi que la présente licence,
DOIVENT être conservées, intactes et lisibles, dans toutes les copies, redistributions et
Œuvres dérivées du Logiciel, qu'elles soient sous forme de code source ou binaire. Il est
interdit de supprimer, de modifier, de masquer ou de rendre illisible toute Mention de
copyright, en tout ou partie. Les Œuvres dérivées doivent indiquer clairement qu'elles ont
été modifiées.

### 4. Logiciel expérimental
Le Logiciel est un projet de RECHERCHE EXPÉRIMENTAL. Il comprend une extension du noyau
(kext) qui s'exécute avec les privilèges les plus élevés du système et accède directement au
matériel. Il peut provoquer, notamment : des plantages du noyau (kernel panic), une
instabilité du système, une perte de données, l'impossibilité de démarrer, ou des dommages
matériels. Il n'est pas destiné à un usage en production ni sur une machine contenant des
données importantes.

### 5. Fourni « tel quel » — absence de garantie
LE LOGICIEL EST FOURNI « TEL QUEL », SANS GARANTIE D'AUCUNE SORTE, EXPRESSE OU IMPLICITE, Y
COMPRIS, SANS S'Y LIMITER, LES GARANTIES DE QUALITÉ MARCHANDE, D'ADÉQUATION À UN USAGE
PARTICULIER ET D'ABSENCE DE CONTREFAÇON. EN AUCUN CAS L'AUTEUR OU LES TITULAIRES DU COPYRIGHT
NE POURRONT ÊTRE TENUS RESPONSABLES DE TOUT DOMMAGE, RÉCLAMATION OU AUTRE RESPONSABILITÉ, QUE
CE SOIT DANS LE CADRE D'UN CONTRAT, D'UN DÉLIT OU AUTRE, DÉCOULANT DU LOGICIEL, DE SON
UTILISATION OU D'AUTRES INTERACTIONS AVEC LE LOGICIEL. VOUS L'UTILISEZ À VOS PROPRES RISQUES.

### 6. Signalement des bugs et contributions
- a) Tout bug constaté doit être signalé en ouvrant une « Issue » sur le dépôt GitHub
  officiel du projet (https://github.com/ItzVyral/SimpleNvGpu/issues).
- b) Les contributions (Pull Requests) sont les bienvenues. En soumettant une contribution,
  vous acceptez qu'elle soit distribuée sous la présente licence et vous garantissez en
  avoir le droit.

### 7. Absence de support en cas de modification locale
Si le Logiciel (en particulier le kext) ne fonctionne plus après la moindre modification de
son code par l'utilisateur, aucun support ne sera fourni par ItzVyral. Seul le code non
modifié, tel que publié sur le dépôt officiel, peut faire l'objet d'une Issue.

### 8. Composants et marques de tiers
Le Logiciel ne contient pas le firmware NVIDIA, que l'utilisateur doit obtenir lui-même
auprès de sources légitimes et utiliser selon sa propre licence. Les outils et bibliothèques
de tiers cités dans le README restent soumis à leurs propres licences. NVIDIA, GeForce,
Apple, macOS, Metal et les autres marques citées appartiennent à leurs propriétaires
respectifs ; ce projet n'est ni affilié, ni approuvé, ni soutenu par eux.

### 9. Résiliation
Tout manquement aux présentes conditions met fin automatiquement aux droits accordés par
cette licence.

*Cette licence n'est pas une licence « open source » au sens de l'Open Source Initiative, en
raison de la restriction d'usage commercial.*

---

<a id="english"></a>

## English

*Translation provided for convenience; the French version prevails.*

1. Permission is granted, free of charge, to use, copy, study, modify, merge and
   redistribute the Software and derivative works, for NON-COMMERCIAL purposes ONLY,
   subject to the conditions below.
2. Any commercial use is prohibited without prior written permission from ItzVyral,
   including selling the Software, including it in any paid product, service or offer, or
   using it to generate revenue or commercial advantage.
3. The notice "Copyright (c) 2026 ItzVyral" and this license MUST be retained, intact and
   legible, in all copies, redistributions and derivative works, in source or binary form.
   Removing, altering, hiding or obscuring any copyright or attribution notice, in whole or
   in part, is prohibited. Derivative works must clearly state that they were modified.
4. The Software is EXPERIMENTAL research. It includes a kernel extension that may cause
   kernel panics, system instability, data loss, boot failure or hardware damage.
5. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND. IN NO EVENT SHALL THE
   AUTHOR OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY ARISING
   FROM THE SOFTWARE OR ITS USE. USE AT YOUR OWN RISK.
6. Bugs must be reported by opening an Issue on the official GitHub repository.
   Pull Requests are welcome; contributions are distributed under this license.
7. If the Software (in particular the kext) stops working after any modification of its
   code by the user, no support will be provided.
8. NVIDIA firmware is not included. Third-party tools and libraries remain under their own
   licenses. All trademarks belong to their respective owners; this project is not
   affiliated with or endorsed by them.
9. Any breach of these terms automatically terminates the rights granted.
