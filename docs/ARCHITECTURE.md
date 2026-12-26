# Architecture technique — DzairImmo

## 1. Objet et état actuel

Ce document décrit une architecture cible commune au site Web et à l’application
Android. Il s’agit d’une proposition à valider : elle ne crée pas de projet
Supabase, ne configure aucune clé et ne signifie pas que les services décrits
sont déjà intégrés.

À ce jour, l’application est une page statique en HTML, CSS et JavaScript, en
arabe et en RTL. Elle affiche six annonces de démonstration, filtre et compare
les annonces, gère les favoris et conserve les brouillons dans `localStorage`.
Les images de démonstration proviennent d’Unsplash. Capacitor 6 embarque les
ressources Web préparées dans `www`; le dépôt ne contient pas encore de plateforme
Android native suivie. Il n’y a actuellement ni backend, ni base de données
applicative, ni authentification, ni modération effective.

## 2. Architecture cible

```text
                         ┌─────────────────────────┐
                         │ Supabase Auth           │
                         │ identité et sessions    │
                         └────────────┬────────────┘
                                      │ JWT
┌──────────────────────┐              │             ┌───────────────────────┐
│ Navigateur Web       │              ▼             │ Capacitor / Android   │
│ même application Web ├──────► Client de données ◄─┤ même application Web  │
└──────────────────────┘       partagé (JavaScript)  └───────────────────────┘
                                      │
                                      ▼
                         ┌─────────────────────────┐
                         │ Supabase                │
                         │ PostgreSQL + RLS        │
                         │ Storage privé           │
                         └─────────────────────────┘
```

- **Frontend** : conserver HTML, CSS et JavaScript. Séparer progressivement
  l’accès aux données et la logique métier de la présentation, sans imposer de
  framework pour cette migration.
- **Mobile** : Capacitor sert de conteneur à la même application Web. Le Web et
  Android utilisent les mêmes modèles, fonctions d’accès aux données, règles
  RLS et API Supabase; aucun rôle privilégié n’est accordé au client mobile.
- **Backend** : Supabase Auth pour les sessions, PostgreSQL pour les données et
  Supabase Storage pour les images. Les règles RLS sont la frontière de sécurité
  côté données.
- **Opérations privilégiées** : toute action nécessitant la clé `service_role`
  doit rester dans un environnement serveur de confiance (par exemple une
  fonction Edge). Elle ne doit jamais être intégrée au JavaScript, à l’application
  Android ou à une variable distribuée au client.
- **Clés** : aucune clé API n’est demandée, créée ou documentée comme valeur dans
  ce projet. Lors d’une future intégration, seules les informations publiques
  destinées au client pourront être configurées selon les pratiques Supabase;
  elles ne remplacent jamais RLS. Ne jamais exposer de secret serveur.

## 3. Modèle de données PostgreSQL

Toutes les tables applicatives résident dans le schéma `public`, ont un
identifiant stable et des horodatages UTC lorsque cela est utile. Utiliser
`timestamptz`, des contraintes et des clés étrangères plutôt que de dupliquer
les libellés géographiques dans les annonces.

| Table | Colonnes principales | Rôle |
| --- | --- | --- |
| `profiles` | `id uuid` (PK et FK vers `auth.users.id`), `display_name`, `phone`, `role`, `created_at`, `updated_at` | Profil applicatif. `role` vaut `user` ou `admin`, avec `user` par défaut. |
| `wilayas` | `id`, `code` (unique), `name_ar`, `name_fr`, `is_active` | Référentiel des wilayas. Codes et libellés sont gérés par l’administration. |
| `communes` | `id`, `wilaya_id` (FK), `code` (facultatif), `name_ar`, `name_fr`, `is_active` | Communes, rattachées à une wilaya; unicité du nom/code dans ce contexte à définir selon le référentiel officiel retenu. |
| `properties` | `id uuid`, `owner_id` (FK `profiles.id`), `title`, `description`, `deal_type`, `property_type`, `price_dzd`, `area_m2`, `rooms`, `wilaya_id`, `commune_id`, `status`, `moderation_note`, `reviewed_by`, `reviewed_at`, `created_at`, `updated_at`, `published_at` | Annonce, informations de recherche et cycle de modération. |
| `property_images` | `id uuid`, `property_id` (FK), `storage_path` (unique), `position`, `alt_text`, `created_at` | Métadonnées des images conservées dans Storage; jamais les octets dans PostgreSQL. |
| `favorites` | `user_id` (FK `profiles.id`), `property_id` (FK), `created_at`; PK composée `(user_id, property_id)` | Association d’un utilisateur à une annonce en favori. |
| `reports` | `id uuid`, `property_id` (FK), `reporter_id` (FK `profiles.id`), `reason`, `details`, `status`, `moderated_by`, `moderated_at`, `created_at` | Signalements et leur traitement par la modération. |

### Relations et contraintes

- `auth.users 1 — 0..1 profiles`.
- `profiles 1 — N properties` comme propriétaire; `profiles 1 — N reports` comme
  auteur ou modérateur, selon les colonnes concernées.
- `wilayas 1 — N communes`; `wilayas 1 — N properties`; `communes 1 — N properties`.
  Une contrainte composite ou un contrôle serveur doit garantir que la commune
  sélectionnée appartient à la wilaya de l’annonce.
- `properties 1 — N property_images`, `properties 1 — N favorites` et
  `properties 1 — N reports`.
- `favorites` possède une clé primaire composée empêchant les doublons.
- `price_dzd` est positif; `area_m2` est positif; `rooms` est nul ou positif.
  Les opérations (`sale`, `rent`) et catégories sont des valeurs contrôlées
  (contraintes ou types PostgreSQL). `deal_type` et `property_type` seront
  présentés en arabe côté interface.
- Supprimer un profil ne doit pas effacer silencieusement des annonces ou des
  preuves de modération. Prévoir une désactivation/anonymisation conforme aux
  obligations applicables; réserver `ON DELETE CASCADE` aux associations telles
  que favoris et images dont la politique de rétention a été décidée.
- Indexer les recherches et jointures : `properties(status, published_at)`,
  `properties(wilaya_id, commune_id)`, `properties(deal_type, property_type)`,
  ainsi que les FK de `property_images` et `reports`. Ajouter un index plein
  texte adapté à l’arabe seulement après validation de la configuration
  linguistique PostgreSQL et des besoins de recherche.

### Rôles

- **Utilisateur (`user`)** : rôle attribué par défaut à tout nouveau profil. Il
  peut gérer son profil, créer ses annonces, suivre ses favoris et signaler des
  annonces.
- **Administrateur (`admin`)** : peut consulter et modérer les annonces et
  signalements, maintenir les référentiels géographiques et consulter les
  champs nécessaires à ces tâches.
- Le rôle est une donnée de confiance : le client ne peut ni le choisir à
  l’inscription, ni le changer. Sa création et son élévation sont réservées à
  un processus administratif de confiance. Ne pas baser l’autorisation sur un
  champ de métadonnées modifiable par l’utilisateur.
- Les comptes de service et la clé `service_role` ne sont jamais des rôles
  embarqués dans les applications Web ou Android.

## 4. États et modération des annonces

Cycle recommandé : `draft` → `pending` → `approved` ou `rejected`; une annonce
approuvée peut ensuite devenir `archived` ou `suspended`. Toute modification
significative d’une annonce publiée la remet en `pending`, sauf politique de
modération explicitement différente. Une annonce rejetée conserve le motif
interne et peut être corrigée puis soumise à nouveau.

1. La création par un utilisateur produit un brouillon privé (`draft`).
2. La soumission explicite passe l’annonce à `pending`; elle n’apparaît pas dans
   les recherches publiques.
3. Un administrateur examine les champs et images et choisit approuver, rejeter
   ou suspendre. Conserver l’auteur et la date de la décision.
4. Seules les annonces `approved` sont visibles dans le catalogue public.
5. Un signalement crée un élément de file de modération; il ne supprime ni ne
   masque automatiquement l’annonce. Un seuil de suspension éventuel doit être
   décidé et audité séparément.
6. Les décisions administratives devraient être réalisées par des fonctions
   contrôlées (RPC/fonction Edge) ou des opérations RLS strictement réservées
   aux administrateurs. Le client ne peut pas écrire lui-même `reviewed_by`,
   `reviewed_at` ou forcer un statut d’approbation.

Les limites d’images (formats réels, nombre, dimensions, poids), le traitement
anti-abus, la politique de conservation des signalements et les délais de
modération sont à fixer avant la mise en production.

## 5. Principes RLS

Activer RLS sur **chaque** table exposée dans `public` et écrire les politiques
pour les opérations nécessaires (`SELECT`, `INSERT`, `UPDATE`, `DELETE`), pas
seulement une politique générale. Tester les règles avec des sessions
utilisateur, administrateur et anonyme.

| Ressource | Lecture | Écriture |
| --- | --- | --- |
| `profiles` | Utilisateur : son profil; champs publics minimaux éventuellement exposés via une vue dédiée. Admin : selon besoin. | L’utilisateur crée/met à jour son profil via une liste explicite de colonnes; interdiction de changer `role`. Suppression et élévation de rôle réservées à une procédure de confiance. |
| `wilayas`, `communes` | Référentiels actifs lisibles par tous. | Écriture réservée à l’administrateur. |
| `properties` | Anonyme et utilisateur : annonces `approved` seulement. Propriétaire : toutes ses annonces. Admin : toutes les annonces. | Utilisateur authentifié : créer avec `owner_id = auth.uid()` et statut initial imposé `draft`; modifier/supprimer ses brouillons. La soumission et la modération sont contrôlées séparément. |
| `property_images` | Images liées à une annonce approuvée, ou à une annonce dont le lecteur est propriétaire; admin selon besoin. | Ajouter/supprimer uniquement les images d’une annonce possédée, selon les états permis; vérifier la propriété du parent. |
| `favorites` | L’utilisateur ne lit que ses propres favoris; admin uniquement si nécessaire et justifié. | `user_id = auth.uid()` à l’insertion; mise à jour/suppression uniquement par le propriétaire de la ligne. |
| `reports` | Le déclarant voit ses signalements; admin voit la file de modération. | Création authentifiée avec `reporter_id = auth.uid()` et annonce existante; utilisateur ne peut pas modifier statut ou décision. Modération réservée à l’admin. |

Précautions de mise en œuvre :

- Vérifier l’identité avec `auth.uid()` et l’autorisation administrateur à partir
  d’une source non modifiable par l’utilisateur. Si une fonction SQL `SECURITY
  DEFINER` est retenue, fixer son `search_path`, limiter son exécution et éviter
  la récursion des politiques RLS.
- Les politiques `UPDATE` doivent comporter les contrôles `USING` et `WITH
  CHECK` afin qu’un propriétaire ne puisse pas réattribuer une annonce, changer
  son état privilégié ou contourner les contrôles de localisation.
- Éviter d’exposer téléphone, notes internes de modération, identité du
  déclarant et autres données personnelles dans une vue publique. Une vue ne
  contourne pas à elle seule RLS; vérifier son mode de sécurité et les droits
  effectifs.
- Protéger aussi Storage : bucket privé recommandé; chemin stable par annonce,
  par exemple `properties/<property_id>/<image_uuid>.<ext>`. L’upload exige une
  session et la propriété de l’annonce; la lecture publique n’est permise que
  pour les images d’annonces approuvées. Les brouillons restent accessibles à
  leur propriétaire et à l’administration autorisée. Utiliser des URL signées
  temporaires si l’accès public direct n’est pas souhaité.
- Ne jamais faire confiance à l’extension ou au type MIME fourni par le client.
  Valider taille, format et contenu côté serveur avant publication; empêcher
  les chemins arbitraires et toute écriture dans le dossier d’un autre compte.

## 6. Architecture partagée Web et Android

Maintenir une seule base de code Web préparée pour Capacitor. À mesure que
l’intégration backend est validée, isoler les responsabilités dans des modules
sans changer l’interface arabe ou le sens RTL :

```text
src/
  app/                 démarrage et état d’interface
  data/                client Supabase et dépôts (annonces, profils, etc.)
  features/            recherche, détails, favoris, publication, modération
  i18n/                libellés et formats arabes/RTL
  platform/            capacités natives optionnelles derrière Capacitor
```

Cette arborescence est une cible de refactorisation, pas la structure actuelle.
Garder les appels de plateforme optionnels et les mêmes cas d’usage dans le
navigateur et Android. Les différences natives (liens profonds, sélection de
fichiers, bouton Retour, permissions) sont isolées dans `platform/` et ne
contournent jamais les permissions du backend. Tester les parcours sur Web et
sur un appareil/émulateur Android; vérifier la persistance des sessions et le
retour après authentification avant d’activer un fournisseur OAuth.

L’arabe demeure la langue de l’interface; les colonnes `name_ar` constituent les
libellés canoniques. Les noms français des référentiels peuvent aider à la
recherche, sans imposer une direction LTR à la page. Les prix sont stockés en
dinars algériens (DZD), comme valeur numérique sans formatage, et formatés à
l’affichage.

## 7. Plan de migration

1. **Valider le modèle et les politiques** : conventions de catégories, liste
   géographique et source officielle, statuts, règles d’approbation, données
   publiques et conservation. Revoir les migrations SQL et tests RLS avant
   toute donnée réelle.
2. **Préparer des migrations versionnées** : créer tables, contraintes,
   index, RLS et politiques Storage de manière reproductible; appliquer d’abord
   à un environnement de développement et tester les rôles anonyme, user et
   admin.
3. **Initialiser Auth et profils** : créer automatiquement un profil `user`
   minimal à la création du compte; tester absence d’élévation de rôle et
   séparation des utilisateurs.
4. **Brancher l’accès aux données progressivement** : commencer par le
   catalogue approuvé et les référentiels, puis détails/recherche, favoris,
   brouillons et publication. Conserver les fonctions d’interface existantes
   jusqu’à validation de chaque parcours Web et Android.
5. **Traiter les six annonces de démonstration** : elles sont explicitement
   fictives. Les conserver comme fixtures de développement hors des données de
   production (seed de développement uniquement), ou les exclure. Ne pas les
   convertir en annonces réelles ni leur attribuer un propriétaire réel. Leurs
   images Unsplash sont des visuels de démonstration, pas des photos de biens à
   migrer.
6. **Gérer les brouillons locaux existants avec consentement** : proposer, après
   authentification, une migration utilisateur déclenchée explicitement.
   Valider de nouveau chaque champ et chaque photo, envoyer les images au
   stockage privé et créer les annonces en `draft` ou `pending` selon le choix
   confirmé. Ne migrer aucune donnée vers un compte choisi implicitement.
7. **Gérer favoris et erreurs de migration** : convertir uniquement les
   identifiants qui correspondent à des annonces accessibles; ne pas importer
   de favoris liés aux six fixtures en production. Rendre la migration
   idempotente, afficher son résultat et conserver localement les éléments
   échoués jusqu’à confirmation ou suppression par l’utilisateur. Ne pas
   effacer les données locales avant confirmation serveur.
8. **Vérifier avant mise en service** : tests de contraintes et RLS, flux de
   modération, contrôle Storage, tests XSS sur données persistées, tests Web et
   Android, sauvegarde/restauration et procédure de retour arrière.

## 8. Décisions restant à valider

- Source et licence du référentiel complet des wilayas/communes, et gestion des
  variantes arabes/françaises.
- Champs de profil réellement nécessaires, visibilité des contacts et
  éventuelle vérification téléphonique.
- Statuts finaux, temps de réponse de modération, motifs de rejet et procédure
  d’appel/signalement abusif.
- Limites d’upload, formats, redimensionnement, durée de conservation des
  brouillons et stratégie de suppression/anonymisation.
- Recherche arabe attendue (normalisation des variantes de lettres,
  translittération éventuelle, classement et filtres).
- Authentification retenue et exigences de lien profond pour Android.
- Choix public/privé final de Storage et règles de délivrance des images
  approuvées.

Les points ci-dessus doivent être validés avant d’intégrer Supabase ou des
données utilisateur réelles. Aucun schéma distant ni secret n’est requis pour
cette proposition.
