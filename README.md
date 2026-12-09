<p align="center">
   <img src="./front/src/favicon.png" width="192px" />
</p>

# MicroCRM (P5 - Expert DevOps - Gérez le cycle de vie de développement logiciel)

MicroCRM est une application de démonstration basique ayant pour être objectif de servir de socle pour le module "P5 - Expert DevOps".

L'application MicroCRM est une implémentation simplifiée d'un ["CRM" (Customer Relationship Management)](https://fr.wikipedia.org/wiki/Gestion_de_la_relation_client). Les fonctionnalités sont limitées à la création, édition et la visualisations des individus liés à des organisations.

![Page d'accueil](./misc/screenshots/screenshot_1.png)
![Édition de la fiche d'un individu](./misc/screenshots/screenshot_2.png)

## Code source

### Organisation

Ce [monorepo](https://en.wikipedia.org/wiki/Monorepo) contient les 2 composantes du projet "MicroCRM":

- La partie serveur (ou "backend"), en Java SpringBoot 3;
- La partie cliente (ou "frontend"), en Angular 17.

Une intégration basique avec Gitlab CI est définie via le fichier [`.gitlab-ci.yml`](./.gitlab-ci.yml).

### Démarrer avec les sources

#### Serveur

##### Dépendances

- [OpenJDK >= 17](https://openjdk.org/)

##### Procédure

1. Se positionner dans le répertoire `back` avec une invite de commande:

   ```shell
   cd back
   ```

2. Construire le JAR:

   ```shell
   # Sur Linux
   ./gradlew build

   # Sur Windows
   gradlew.bat build
   ```

3. Démarrer le service:

   ```shell
   java -jar build/libs/microcrm-0.0.1-SNAPSHOT.jar
   ```

Puis ouvrir l'URL http://localhost:8080 dans votre navigateur.

#### Client

##### Dépendances

- [NPM >= 10.2.4](https://www.npmjs.com/)

##### Procédure

1. Se positionner dans le répertoire `front` avec une invite de commande:

   ```shell
   cd front
   ```

2. (La première fois seulement) Installer les dépendances NodeJS:

   ```shell
   npm install
   ```

3. Démarrer le service de développement:

   ```shell
   npx @angular/cli serve
   ```

Puis ouvrir l'URL http://localhost:4200 dans votre navigateur.

### Exécution des tests

#### Client

**Dépendances**

- Google Chrome ou Chromium

Dans votre terminal:

```shell
cd front
CHROME_BIN=</path/to/google/chrome> npm test
```

#### Serveur

Dans votre terminal:

```shell
cd back
./gradlew test
```

### Images Docker

Chaque application a son `Dockerfile` : `front/Dockerfile` (Angular, servi par Caddy) et
`back/Dockerfile` (API Spring Boot). Les deux images tournent sans les droits root.

#### Lancer toute l'application

Prérequis : Docker (Docker Desktop sur Mac ou Windows). Depuis la racine du dépôt :

```shell
docker compose up --build
```

- l'application est disponible sur http://localhost:8081 ;
- l'API est disponible sur http://localhost:8080.

Pour tout arrêter : `docker compose down`.

Pour une seule image, par exemple l'API :

```shell
docker build -t microcrm-back back/
docker run --rm -p 8080:8080 microcrm-back
```

(Le front de la même façon, depuis `front/`, avec `-p 8081:8080`.)

**Limite** : le front appelle l'API à l'adresse écrite dans `front/src/app/config.ts`
(`http://localhost:8080`). Cela fonctionne sur un poste de travail, pas ailleurs.

#### Du poste de travail à Kubernetes

`docker compose` est l'outil du poste de travail : il pilote une seule machine. Dans le
pipeline, les images sont construites par les jobs `build-front` et `build-back`, puis
poussées au registre GitLab. Dans les environnements, c'est Kubernetes qui les lance, décrit
par des charts Helm (à venir).

Les mêmes `Dockerfile` servent partout : ce qui tourne sur votre poste est construit
exactement comme ce que la CI contrôle.

Chaque rôle de compose a son équivalent dans Kubernetes :

| Rôle | Sur le poste (compose) | Dans un environnement (Kubernetes) |
|---|---|---|
| construire les images | `build:` | le pipeline (`build-front`, `build-back`) |
| se trouver par son nom | le réseau créé par compose | un *Service* et le DNS du cluster |
| ouvrir vers l'extérieur | `ports:` | la gateway |
| attendre qu'un service soit prêt | `depends_on` et `HEALTHCHECK` | les *probes* (readiness, liveness) |
| limiter qui parle à qui | rien par défaut | une *NetworkPolicy* |
