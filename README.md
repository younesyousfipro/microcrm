<p align="center">
   <img src="./front/src/favicon.png" width="192px" />
</p>

# MicroCRM

MicroCRM est une implémentation simplifiée d'un
["CRM" (Customer Relationship Management)](https://fr.wikipedia.org/wiki/Gestion_de_la_relation_client) :
création, édition et consultation des individus liés à des organisations. Application de
démonstration fournie par OpenClassrooms, elle sert de support à la chaîne CI/CD d'Orion.

![Page d'accueil](./misc/screenshots/screenshot_1.png)
![Édition de la fiche d'un individu](./misc/screenshots/screenshot_2.png)

| Je veux… | Section |
|---|---|
| lancer l'application sur mon poste | [2. Lancer en local](#2-lancer-lapplication-en-local) |
| lancer les tests | [3. Tests](#3-tests) |
| comprendre ce que fait le pipeline | [5. Pipeline CI/CD](#5-pipeline-cicd) |
| récupérer une version, la déployer, revenir en arrière | [6. Versions et déploiement](#6-versions-et-déploiement) |
| proposer une modification | [8. Contribuer](#8-contribuer) |

## 1. Organisation du dépôt

Ce [monorepo](https://en.wikipedia.org/wiki/Monorepo) contient les deux parties de
l'application et tout ce qui les contrôle et les livre.

| Chemin | Contenu |
|---|---|
| `back/` | API REST en Java Spring Boot 4, son `Dockerfile` |
| `front/` | interface en Angular 22, servie par Caddy, son `Dockerfile` |
| `compose.yaml` | lance toute l'application sur un poste, derrière une seule adresse |
| `helm/microcrm/` | le chart Helm : décrit l'application pour Kubernetes, avec un fichier de valeurs par environnement |
| `misc/local-gateway/` | configuration de la gateway locale utilisée par `compose.yaml` |
| `scripts/run-tests.sh` | lance les tests du front ou du back, avec la couverture |
| `scripts/deploy.sh` | déploie une version dans un environnement |
| `scripts/smoke-test.sh` | vérifie qu'une application lancée répond : page du front, lecture et écriture par l'API |
| `scripts/load-test.js` | test de charge : imite 50 visiteurs en même temps, lancé à la main |
| `.gitlab-ci.yml` | le pipeline CI/CD |
| `sonar-project.properties` | réglages de l'analyse SonarQube |
| `.releaserc.json` | réglages de semantic-release (calcul des versions) |
| `.trivyignore` | failles acceptées temporairement, avec raison et date de fin |
| `docs/` | documentation CI/CD, décisions et leur raison |

## 2. Lancer l'application en local

### Avec Docker (le plus simple)

Prérequis : Docker (Docker Desktop sur Mac ou Windows). Depuis la racine du dépôt :

```shell
docker compose up --build
```

- l'application est disponible sur http://localhost:8081 ;
- l'API est disponible sur http://localhost:8081/api.

Une seule adresse, comme sur Azure : le conteneur `gateway` reçoit toutes les requêtes,
envoie `/api` au back et le reste au front.

Pour vérifier qu'elle répond : `scripts/smoke-test.sh` (section 7).

Pour tout arrêter : `docker compose down`.

### Depuis les sources

**Back** (prérequis : [OpenJDK 17](https://adoptium.net/)) :

```shell
cd back
./gradlew build                                  # gradlew.bat build sous Windows
java -jar build/libs/microcrm-0.0.1-SNAPSHOT.jar
```

L'API répond sur http://localhost:8080/api.

**Front** (prérequis : [Node.js 24](https://nodejs.org/), npm 10 ou plus) :

```shell
cd front
npm install                                      # la premiere fois seulement
npx @angular/cli serve
```

L'application répond sur http://localhost:4200.

Le front appelle l'API sur `/api`, à l'adresse de la page ouverte. `front/proxy.conf.json`
demande au serveur d'Angular d'envoyer ces requêtes au back lancé juste avant, sur le port
8080 : il faut donc que les deux tournent.

## 3. Tests

Une seule commande, la même sur un poste et dans le pipeline :

```shell
scripts/run-tests.sh front      # tests Angular (Karma), prerequis : Node.js, Chrome ou Chromium
scripts/run-tests.sh back       # tests Spring Boot (JUnit), prerequis : JDK 17
```

Les rapports sont rangés dans `test-results/<app>/` et la couverture s'affiche à la fin
(`Line coverage: 60.0%`). Le script est décrit en [section 7](#7-scripts).

Si Chrome n'est pas trouvé : `CHROME_BIN=/chemin/vers/chrome scripts/run-tests.sh front`.

| Partie | Outil | Tests | Ce qu'ils vérifient |
|---|---|---|---|
| front | Karma + Jasmine | 8 | chaque composant et service se crée ; le titre s'affiche |
| back | JUnit + Spring Boot Test | 4 | l'application démarre ; une personne s'enregistre en base ; les données d'exemple ne sont chargées que si la base est vide |

## 4. Images Docker

Chaque application a son `Dockerfile` : `front/Dockerfile` (Angular, servi par Caddy) et
`back/Dockerfile` (API Spring Boot). Les deux images partent d'images officielles et
tournent sans les droits root.

Pour une seule image, par exemple l'API :

```shell
docker build -t microcrm-back back/
docker run --rm -p 8080:8080 microcrm-back
```

(Le front de la même façon, depuis `front/`, avec `-p 8081:8080`. Seul, il affiche les pages
sans données : c'est la gateway qui le relie à l'API.)

### Du poste de travail à Kubernetes

`docker compose` est l'outil du poste de travail : il pilote une seule machine. Dans le
pipeline, les images sont construites par les jobs `build-front` et `build-back`, puis
poussées au registre GitLab. Dans les environnements, c'est Kubernetes qui les lance, décrit
par un chart Helm ([section 6.4](#64-déploiement-dans-un-environnement)).

Les mêmes `Dockerfile` servent partout : ce qui tourne sur votre poste est construit
exactement comme ce que la CI contrôle.

Chaque rôle de compose a son équivalent dans Kubernetes :

| Rôle | Sur le poste (compose) | Dans un environnement (Kubernetes) |
|---|---|---|
| construire les images | `build:` | le pipeline (`build-front`, `build-back`) |
| se trouver par son nom | le réseau créé par compose | un *Service* et le DNS du cluster |
| ouvrir vers l'extérieur, une seule adresse | le conteneur `gateway` | la gateway Azure |
| attendre qu'un service soit prêt | `depends_on` et `HEALTHCHECK` | les *probes* (readiness, liveness) |
| limiter qui parle à qui | rien par défaut | une *NetworkPolicy* |

## 5. Pipeline CI/CD

Le pipeline est décrit dans [`.gitlab-ci.yml`](./.gitlab-ci.yml), découpé en chapitres
commentés. Il répond à une question : **ce code peut-il être livré ?** Si oui, sur
`main`, il le livre (une version, des images étiquetées, des notes de version), puis le
déploie dans `dev`. Le passage en `staging` demande une approbation manuelle.

### 5.1 Quand il se lance

| Événement | Pipeline | Ce qui tourne |
|---|---|---|
| push sur une branche sans merge request | de branche | tous les contrôles, sauf SonarQube (offre gratuite : `main` et merge requests seulement) |
| push sur une branche avec une merge request ouverte | de merge request, un seul | tous les contrôles ; résultats affichés dans la merge request |
| fusion dans `main` | de `main` | tous les contrôles, la release, le déploiement dans `dev` ; `staging` sur approbation |

Un nouveau push annule le pipeline encore en cours sur la même branche : seul le dernier
code compte.

**Où tournent les jobs** : sur le runner d'Orion (VM Azure `orion-np-runner-vm`, tag
`orion-np-runner`), sauf les deux builds, qui tournent sur les runners partagés de GitLab.
Un build a besoin d'un moteur Docker root : il tourne sur une machine jetée après le job,
jamais sur la VM qui porte les accès à l'infra (`docs/decisions.md`, « Runner GitLab »).
**VM éteinte = jobs en attente** (*pending*) : la démarrer avant de pousser.
**Cluster ou gateway éteints = déploiement ou tests en échec** : les démarrer avant de fusionner.

### 5.2 Les étapes

Chaque job n'attend que ce dont il a besoin : le lint et les tests démarrent ensemble,
et un seul passage montre tous les problèmes. Seule exception : chaque build attend les
tests de son application, parce que les builds sont les seuls jobs qui consomment le
quota. La release, elle, attend que **tout** soit vert.

```mermaid
flowchart LR
  push["Push ou merge request"] --> test["test : lint, tests, dependances, secrets"]
  test --> build["build : une image front, une image back"]
  test --> sonar["scan : quality gate SonarQube"]
  build --> trivy["scan : Trivy sur les images"]
  sonar --> rel["release, sur main : version, notes, etiquettes"]
  trivy --> rel
  test --> rel
  rel --> dev["dev : deploiement automatique, smoke test, ZAP"]
  dev --> staging["staging : deploiement sur approbation, smoke test"]
  classDef default fill:#111,stroke:#777,color:#eee
  classDef gate fill:#111,stroke:#e57373,color:#eee
  class sonar,trivy,staging gate
```

| Stage | Job | Ce qu'il fait | Bloque si… |
|---|---|---|---|
| test | `lint-dockerfile` | relit les `Dockerfile` avec Trivy | une seule alerte |
| test | `lint-scripts` | relit les scripts Bash avec ShellCheck | une seule alerte |
| test | `lint-chart` | vérifie le chart Helm avec les valeurs de `dev` puis de `staging` : valeurs manquantes (`helm lint`), réglages inconnus de Kubernetes (kubeconform) | une seule erreur |
| test | `test-front` | tests Angular, rapport de tests et couverture | un test échoue |
| test | `test-back` | tests Spring Boot, rapport de tests et couverture | un test échoue |
| test | `scan-deps-front` | cherche les failles connues des dépendances npm de production | faille HIGH ou CRITICAL corrigeable |
| test | `detect-secrets` | cherche mots de passe, jetons et clés dans **tout l'historique** git (Gitleaks) | un secret trouvé |
| build | `build-front`, `build-back` | après les tests de son application : construit l'image, la pousse au registre GitLab, étiquetée par le SHA court du commit | le build échoue |
| scan | `sonar` | analyse le code et la couverture (SonarQube Cloud), attend la quality gate | gate rouge |
| scan | `scan-image-front`, `scan-image-back` | cherche les failles connues dans l'image du registre (Trivy) | faille HIGH ou CRITICAL corrigeable, système en fin de vie |
| release | `release` | sur `main` : calcule la version, pose le tag `vX.Y.Z`, crée la release GitLab | — |
| release | `tag-images` | sur `main` : ajoute l'étiquette `X.Y.Z` aux images déjà scannées, sans les reconstruire | — |
| dev | `deploy-dev` | sur `main` : déploie la dernière version publiée dans `dev` | la nouvelle version ne répond pas (l'ancienne est remise) |
| dev | `smoke-dev` | appelle `dev` par son adresse publique : page du front, lecture et écriture par l'API | une seule vérification échoue ; `staging` ne peut plus être approuvé |
| dev | `zap-dev` | test dynamique de sécurité (ZAP, scan *baseline*) : parcourt `dev` sans l'attaquer, rapport `zap-report.html` en artefact | le scan ne peut pas tourner ; ses alertes ne bloquent pas |
| staging | `deploy-staging` | sur `main`, après `smoke-dev` et un clic : déploie la même version dans `staging` | la nouvelle version ne répond pas ; sans clic, le pipeline reste vert |
| staging | `smoke-staging` | le même smoke test, sur l'adresse de `staging` | une seule vérification échoue |

**Build once** : l'image versionnée est exactement celle que Trivy a scannée (même
digest). Ce que les Ops déploient est ce qui a été contrôlé.

### 5.3 Configuration

**Dans le dépôt**

| Fichier | Ce qu'on y règle |
|---|---|
| `.gitlab-ci.yml` | les jobs, leurs images (versions exactes), leurs règles de blocage |
| `sonar-project.properties` | projet SonarQube, dossiers analysés, rapports de couverture |
| `.releaserc.json` | quels commits produisent une version, sections des notes |
| `.trivyignore` | failles acceptées, chacune avec une date de fin (`exp:`) |
| `.gitleaksignore` (absent tant qu'inutile) | faux positifs de Gitleaks acceptés |

**Dans GitLab** (projet `microcrm`, rôle Maintainer)

| Réglage | Où | Valeur |
|---|---|---|
| branche protégée | *Settings → Repository → Branch rules* | `main` : fusion par les Maintainers, push direct par personne, force push interdit |
| pipeline obligatoire | *Settings → Merge requests → Merge checks* | « Pipelines must succeed » coché, « Skipped pipelines are considered successful » décoché |
| push par le jeton du job | *Settings → CI/CD → Job token permissions* | « Allow Git push requests to the repository » coché (tag de version) |
| identité de déploiement | *Settings → CI/CD → Variables* | `AZURE_CLIENT_ID` et `AZURE_TENANT_ID`, *Protected* et *Masked* : l'identité Azure `microcrm-np-deploy-id` et son annuaire |
| nettoyage du registre | *Settings → Packages and registries → Cleanup policies* | chaque semaine ; versions `X.Y.Z` gardées ; autres étiquettes supprimées après 30 jours, sauf les 10 dernières |
| alerte d'échec | *Settings → Integrations → Pipeline status emails* | branche par défaut, « Notify only when pipeline status changes » |
| avis de version | cloche du projet → *Custom* | « Release is created », à cocher par chaque membre |

**Aucun secret n'est stocké** : SonarQube, le registre et la release utilisent des
identifiants que GitLab crée pour chaque job et qui disparaissent avec lui. Pour déployer,
GitLab signe un jeton qui atteste « projet `microcrm`, branche `main` » ; Azure le vérifie et
prête au job une identité limitée aux deux namespaces de MicroCRM.

### 5.4 Lire les résultats

| Question | Où regarder |
|---|---|
| ma merge request est-elle fusionnable ? | la merge request : pipeline et quality gate |
| quel test a échoué ? | onglet **Tests** du pipeline |
| quelle couverture ? | colonne **Coverage** des jobs ; détail dans SonarQube Cloud (lien dans le log du job `sonar`) |
| quelles failles, y compris celles acceptées ? | widget **Code Quality** de la merge request |
| pourquoi un job est rouge ? | son log : la dernière erreur dit quelle règle a bloqué |
| quelles versions existent ? | *Deploy → Releases* et *Deploy → Container Registry* |

### 5.5 Modifier le pipeline

Le quota des runners partagés est limité (400 minutes par mois), et la VM du runner
coûte tant qu'elle est allumée : **tout ce qui se vérifie en local l'est avant de
pousser**. Les mêmes outils, aux mêmes versions que le pipeline,
depuis la racine du dépôt :

```shell
# Lint des Dockerfile
docker run --rm -v "$PWD:/src" -w /src aquasec/trivy:0.77.0 \
  config --misconfig-scanners dockerfile --skip-check-update --exit-code 1 .

# Lint des scripts
docker run --rm -v "$PWD:/src" -w /src koalaman/shellcheck-alpine:v0.12.0 \
  sh -c 'shellcheck scripts/*.sh'

# Chart Helm (helm installe sur le poste) ; idem avec values-staging.yaml.
# kubeconform, qui controle le resultat, ne tourne que dans le pipeline.
helm lint helm/microcrm --strict -f helm/microcrm/values-dev.yaml --set image.tag=lint

# Secrets dans l'historique
docker run --rm -v "$PWD:/src:ro" ghcr.io/gitleaks/gitleaks:v8.30.1 \
  git --redact --verbose /src

# Tests
scripts/run-tests.sh front && scripts/run-tests.sh back
```

La syntaxe du `.gitlab-ci.yml` se vérifie dans GitLab sans lancer de pipeline : *Build →
Pipeline editor → Validate*. Un code de sortie autre que 0 veut dire « échec » ; c'est le
log qui dit lequel.

## 6. Versions et déploiement

### 6.1 Comment naît une version

À chaque fusion dans `main`, une fois tous les contrôles verts, semantic-release lit les
messages de commit depuis la dernière version ([Conventional Commits](https://www.conventionalcommits.org/fr/)) :

| Commit depuis la dernière version | Exemple | Version |
|---|---|---|
| `fix:` ou `build:` | `fix(front): keep the search filter after saving` | 1.0.0 → **1.0.1** |
| `feat:` | `feat(back): add person phone number` | 1.0.1 → **1.1.0** |
| `!` après le type, ou `BREAKING CHANGE:` | `feat(back)!: rename the /persons endpoint` | 1.1.0 → **2.0.0** |
| seulement `docs:`, `ci:`, `test:`, `chore:`, `refactor:` | `ci: cache gradle downloads` | pas de version |

Une version, c'est :
- un tag `vX.Y.Z` sur le commit fusionné ;
- une release GitLab avec ses notes (*Deploy → Releases*) ;
- deux images étiquetées `X.Y.Z` dans le registre.

Les numéros de `package.json` et `build.gradle` ne sont pas mis à jour : le tag et
l'étiquette d'image font foi.

### 6.2 Récupérer une version

Les images sont nommées `registry.gitlab.com/younesyousfipro-group/orion/microcrm/<app>:<étiquette>`,
avec `<app>` = `front` ou `back`, et `<étiquette>` = une version (`1.0.0`, gardée pour
toujours) ou un SHA court de commit (`45abd15`, gardé 30 jours).

```shell
docker run --rm -p 8080:8080 registry.gitlab.com/younesyousfipro-group/orion/microcrm/back:1.0.0
docker run --rm -p 8081:8080 registry.gitlab.com/younesyousfipro-group/orion/microcrm/front:1.0.0
```

Jamais d'étiquette `latest` : une étiquette qui bouge ne dit plus ce qui tourne.

### 6.3 Revenir en arrière

Revenir en arrière, c'est **redéployer la version précédente** : ses images n'ont pas
bougé et ne sont jamais effacées. Exemple : `1.3.0` pose problème dans `staging`, on remet
la `1.2.0` :

```shell
scripts/deploy.sh staging 1.2.0 orion-np-aks
```

Puis on corrige par un nouveau commit `fix:` qui produira `1.3.1` ; on ne supprime ni tag ni
release. Si une version ne démarre pas, il n'y a rien à faire : Helm remet l'ancienne seul.

### 6.4 Déploiement dans un environnement

Kubernetes lance l'application, décrite par un seul chart Helm, `helm/microcrm/`. Le front
et le back sont déployés ensemble, dans la même version. `dev` et `staging` sont deux
namespaces du même cluster ; ce qui les distingue tient dans leur fichier de valeurs.

| | `dev` | `staging` |
|---|---|---|
| Fichier | `values-dev.yaml` | `values-staging.yaml` |
| Copies du front | 1 | 2 à 4, selon la charge |
| Copies du back | 1 | 1 : ses données sont dans sa mémoire |
| Adresse privée du front | `10.10.0.200` | `10.10.0.210` |
| Adresse privée du back | `10.10.0.201` | `10.10.0.211` |

La gateway Azure est hors du cluster : elle joint le front et le back par ces adresses fixes,
attribuées par Azure. En changer une oblige à la changer aussi dans `platform-infra`
(`platform/appgw.tf`).

Le front de `staging` répond aussi à Let's Encrypt, qui vérifie que l'adresse est à nous avant
de donner le certificat HTTPS (`front/Caddyfile`). Le réglage `acmeThumbprint` identifie notre
compte Let's Encrypt : il est public, et ne change que si on change de compte.

**Ce que le chart garantit**

| Question | Réponse |
|---|---|
| Une nouvelle version démarre mal ? | l'ancienne reste en service tant que la nouvelle ne répond pas |
| Un Pod tombe ? | Kubernetes le recrée ; le back revient avec ses données de départ |
| Un Pod consomme trop de mémoire ? | il est relancé, les autres gardent leur part |
| Un Pod est piraté ? | aucun droit système, application non modifiable |
| `dev` appelle `staging` ? | refusé : un Pod n'accepte que son namespace et la gateway |

**Par le pipeline** (le cas normal) : `dev` est mis à jour après chaque fusion dans `main`.
Pour `staging`, cliquer sur `deploy-staging` dans le pipeline de `main`, une fois `smoke-dev` vert.
Un smoke test rouge ne remet pas l'ancienne version : revenir en arrière à la main (section 6.3).
*Operate → Environments* montre ce qui tourne où, et l'historique.

Une fusion sans nouvelle version (`docs:`, `ci:`…) redéploie la version en place : Helm ne
touche à aucun Pod.

**À la main** (urgence, retour en arrière) : `scripts/deploy.sh ENVIRONNEMENT VERSION CLUSTER`,
une fois connecté au cluster. L'accès (tunnel et compte Azure) est décrit dans le README de
`platform-infra`, « Se connecter au cluster ».

**Essayer le chart sur son poste** (prérequis : Docker, [Minikube](https://minikube.sigs.k8s.io/),
Helm 4, `kubectl`) :

```shell
# Un cluster local. Cilium applique les regles reseau, comme sur Azure.
minikube start -p microcrm --kubernetes-version=v1.36.4 --cni=cilium --cpus=4 --memory=5g
minikube addons enable metrics-server -p microcrm      # mesure le CPU, pour le nombre de copies

# Le namespace (sur Azure, il est livre par l'equipe plateforme)
kubectl --context microcrm create namespace microcrm-dev

# Deployer la 1.2.0 dans dev, par la meme commande que le pipeline
scripts/deploy.sh dev 1.2.0 microcrm

# Ouvrir un acces a l'API et au front (chacun occupe un terminal)
kubectl --context microcrm -n microcrm-dev port-forward svc/back 8080:80
kubectl --context microcrm -n microcrm-dev port-forward svc/front 8081:80

# Verifier que tout repond
API_URL=http://localhost:8080/api scripts/smoke-test.sh

# Tout supprimer
minikube delete -p microcrm
```

Sur Minikube, `kubectl get svc` affiche `<pending>` à la place de l'adresse privée : c'est Azure
qui la donne. Les commandes ci-dessus passent par `port-forward` et n'en ont pas besoin.

Le cluster est nommé dans chaque commande pour ne jamais viser celui d'Azure par erreur.

## 7. Scripts

### `scripts/run-tests.sh`

| | |
|---|---|
| **But** | lancer les tests du front ou du back avec la couverture, par la même commande sur un poste et dans le pipeline : « ça passe chez moi » veut dire « ça passe dans le pipeline » |
| **Usage** | `scripts/run-tests.sh front` ou `scripts/run-tests.sh back`, depuis n'importe quel dossier |
| **Paramètre** | `front` ou `back`, obligatoire ; `CHROME_BIN` (variable d'environnement, front) : chemin du navigateur si Chrome n'est pas trouvé |
| **Prérequis** | front : Node.js, npm, Chrome ou Chromium ; back : Java 17 |
| **Sortie** | dans `test-results/<app>/` : les rapports de tests (XML JUnit) et de couverture (front : `lcov.info` ; back : `jacocoTestReport.csv` et `.xml`) ; à l'écran : `Line coverage: X%`, lu par GitLab |
| **Codes de sortie** | `0` tous les tests passent ; `2` le script lui-même n'a pas pu tourner (outil absent, rapport manquant) ; autre : des tests ont échoué (code de npm ou de Gradle) |

**Fonctionnement**
1. Vérifie le paramètre, se place dans le dossier de l'application, efface les anciens
   rapports.
2. Front : installe les dépendances si `node_modules` manque (`npm ci`), puis lance Karma
   une fois, dans un Chrome sans fenêtre. Back : lance `./gradlew clean test`, qui produit
   aussi la couverture (JaCoCo).
3. Rassemble les rapports dans `test-results/<app>/`, **même si des tests ont échoué** :
   c'est là qu'on a besoin de savoir lesquels.
4. Calcule et affiche la couverture des lignes, puis rend le code de sortie des tests.

Le script est vérifié par ShellCheck à chaque pipeline (job `lint-scripts`).

### `scripts/deploy.sh`

| | |
|---|---|
| **But** | déployer une version dans un environnement, par la même commande dans le pipeline et sur un poste |
| **Usage** | `scripts/deploy.sh dev 1.2.0 orion-np-aks` |
| **Paramètres** | tous obligatoires, dans cet ordre : l'environnement (`dev` ou `staging`), la version, le nom du cluster (`kubectl config get-contexts -o name`) |
| **Prérequis** | Helm 4 ; être connecté au cluster ; le namespace `microcrm-<environnement>` existe |
| **Sortie** | `MicroCRM 1.2.0 runs in dev` |
| **Codes de sortie** | `0` la version tourne et répond ; `2` le script n'a pas pu tourner (paramètre faux, outil absent) ; autre : le déploiement a échoué, Helm a remis la version précédente |

**Fonctionnement**
1. Vérifie les paramètres. L'environnement choisit à la fois le namespace et le fichier de
   valeurs : impossible d'envoyer les réglages de `dev` dans `staging`.
2. Lance `helm upgrade`, qui installe ou met à jour, puis attend jusqu'à 5 minutes que les
   nouveaux Pods répondent. Sinon, il remet la version précédente.

Le script est vérifié par ShellCheck à chaque pipeline (job `lint-scripts`).

### `scripts/smoke-test.sh`

| | |
|---|---|
| **But** | vérifier qu'une application **lancée** répond, comme le ferait une personne en cliquant : les tests unitaires vérifient le code morceau par morceau, celui-ci vérifie l'ensemble une fois démarré. Lancé avant et après une montée de version, puis après chaque déploiement |
| **Usage** | `scripts/smoke-test.sh`, une fois l'application démarrée (`docker compose up --build`) |
| **Paramètres** | variables d'environnement, toutes facultatives : `API_URL` (défaut `http://localhost:8081/api`), `FRONT_URL` (défaut `http://localhost:8081`), `WAIT_SECONDS` (attente du démarrage, défaut 90) |
| **Prérequis** | `curl` |
| **Sortie** | une ligne `ok` par vérification, puis `Smoke test passed.` ; sinon `FAIL:` et la vérification en cause |
| **Codes de sortie** | `0` tout répond ; `1` une vérification a échoué ; `2` le script n'a pas pu tourner (outil absent, application qui ne démarre pas) |

**Fonctionnement**
1. Attend que l'API et le front répondent (Spring Boot met quelques secondes à démarrer).
2. Front : la page d'accueil arrive, avec l'élément `<app-root>` d'Angular.
3. API, lecture : la liste des organisations contient celle chargée au démarrage, la
   recherche par email trouve John Doe.
4. API, écriture : crée une organisation, la relit, la supprime et vérifie qu'elle a
   disparu. **Le script ne laisse aucune trace.**

Le script est vérifié par ShellCheck à chaque pipeline (job `lint-scripts`).

### `scripts/load-test.js`

| | |
|---|---|
| **But** | savoir si l'application reste rapide quand beaucoup de personnes l'utilisent, et voir Kubernetes ajouter des copies du front |
| **Usage** | `docker run --rm -i grafana/k6:2.4.0 run -e BASE_URL=https://orion-np.francecentral.cloudapp.azure.com - < scripts/load-test.js` ; essai court : ajouter `--vus 5 --duration 30s` après `run` |
| **Paramètre** | `BASE_URL`, obligatoire : l'adresse de l'environnement qui reçoit la charge, sans `/` à la fin |
| **Prérequis** | Docker |
| **Sortie** | à l'écran : nombre de requêtes, échecs, temps de réponse ; `0` si les seuils écrits dans le script sont respectés, `99` sinon |
| **Trace** | aucune donnée modifiée, le script ne fait que lire ; ses requêtes restent 30 jours dans les logs, sous le nom `Grafana k6` |

### `scripts/dora.py`

| | |
|---|---|
| **But** | mesurer la livraison avec les quatre métriques DORA : livre-t-on vite, et sans casser l'application ? |
| **Usage** | `scripts/dora.py` affiche les métriques ; `scripts/dora.py --kibana` écrit les requêtes à coller dans Kibana |
| **Prérequis** | Python 3.9 ou plus récent ; aucun jeton, le script lit les pipelines publics de GitLab |
| **Trace** | aucune : il ne fait que lire |

**Ce qui est compté**, sur `staging` :

| Métrique | Calcul |
|---|---|
| Deployment frequency | nouvelles versions par jour, depuis la première. Redéployer la même version ne compte pas |
| Lead time | du merge de la version à la fin de son déploiement, approbation comprise (médiane) |
| Change failure rate | part des versions dont le `smoke-staging` est rouge |
| Time to restore (MTTR) | du `smoke-staging` rouge au suivant qui passe au vert (médiane) |

**Mettre Kibana à jour** : `scripts/dora.py --kibana | pbcopy`, coller dans *Dev Tools*, puis lancer les trois requêtes
**une par une**, dans l'ordre (`DELETE`, `PUT`, `POST`). Les données sont remplacées, jamais ajoutées en double. Le dashboard *MicroCRM - Delivery (DORA)* vient de `platform-infra`.

**Limites** : une panne qui ne suit pas un déploiement n'est pas vue, ni un retour arrière lancé à la main hors du pipeline. Sans jeton,
GitLab limite le nombre de requêtes par adresse IP : après plusieurs lancements rapprochés, le script demande d'attendre.

### Pas d'autre script, et pourquoi

| Besoin | Réponse |
|---|---|
| notification des résultats | fonction native de GitLab (section 5.3) : aucun code ni secret à maintenir |
| versions et étiquettes d'images | semantic-release et `crane`, dans le pipeline (section 6.1) |
| sauvegarde | rien à sauvegarder aujourd'hui : la base HyperSQL est en mémoire, effacée à chaque redémarrage. Le script viendra avec les premières données persistantes |

## 8. Contribuer

1. **Créer une branche courte** depuis `main`, nommée d'après ce qu'elle apporte :
   `feat/person-phone`, `fix/search-filter`, `ci/release`.
2. **Commiter en Conventional Commits**, en anglais : `type(scope): description`. Types :
   `feat` `fix` `build` `docs` `ci` `test` `chore` `refactor` ; scope `front` ou `back` si
   utile. Le message décide de la version (section 6.1) : un `fix:` mal nommé `chore:` ne
   sera jamais livré.
   **Un changement du chart Helm qui modifie ce qui tourne** (mémoire, copies, routes) se
   commite en `feat:` ou `fix:`. Le déploiement prend l'image de la dernière version, mais le
   chart de `main` : en `chore:`, le changement partirait sans nouveau numéro de version.
3. **Vérifier en local** ce qui peut l'être (section 5.5), puis pousser avec
   `git push -o ci.skip` : ouvrir la merge request lance le pipeline, inutile d'en payer un
   second. Seulement **avant** de l'ouvrir : ensuite, un dernier commit sans pipeline la
   bloquerait. Jamais sur `main`.
4. **Ouvrir une merge request vers `main`.** Elle n'est fusionnable que si son pipeline
   est vert : tests, quality gate SonarQube (couverture d'au moins 80 % sur le code
   nouveau), aucune faille grave corrigeable, aucun secret.
5. **Faire relire** par une autre personne, si possible de l'autre équipe (Dev ↔ Ops).
6. **Fusionner.** Le pipeline de `main` produit la version s'il y a lieu.

**Si un contrôle bloque**

| Cas | Que faire |
|---|---|
| test rouge, quality gate rouge | corriger le code ou ajouter les tests manquants |
| faille dans une dépendance ou une image | monter la version de la bibliothèque ou de l'image de base. Si c'est impossible tout de suite : l'ajouter à `.trivyignore` avec sa raison et une date de fin (`exp:AAAA-MM-JJ`), décision écrite dans `docs/decisions.md` |
| secret détecté | **révoquer le secret d'abord** (il est déjà public si la branche est poussée), puis le retirer. Faux positif : l'ajouter à `.gitleaksignore` avec sa raison |
| alerte de lint | corriger ; une exception justifiée s'écrit dans le fichier contrôlé, à côté de la ligne |

## 9. Documentation

| Document | Contenu |
|---|---|
| [`docs/documentation-cicd.md`](./docs/documentation-cicd.md) | stratégie de tests, sécurité, releases et rollback |
| [`docs/decisions.md`](./docs/decisions.md) | chaque choix technique, les options écartées et pourquoi |
| [`docs/veille-audit-recommandations.md`](./docs/veille-audit-recommandations.md) | audit de la CI d'origine et recommandations |
| [`docs/plan-normalisation-ci.md`](./docs/plan-normalisation-ci.md) | normes de l'équipe et plan de mise en œuvre |
