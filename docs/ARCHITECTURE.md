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
                         │ Storage public/privé     │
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
- **Authentification MVP** : email et mot de passe avec Supabase Auth. Google
  Sign-In est reporté à la phase 2; son activation nécessitera aussi la
  configuration et les tests des liens de retour profonds sur Android.
- **Images MVP** : les images d’annonces approuvées sont servies depuis un
  bucket public dédié, avec un maximum de 5 images de 5 Mo chacune, en JPEG,
  PNG ou WebP. Les formats réels et la taille doivent être contrôlés côté
  serveur. Les images de brouillons et d’annonces en attente restent dans un
  bucket privé temporaire jusqu’à l’approbation; une opération de confiance les
  copie alors dans le bucket public. Le bucket public rend les images
  approuvées accessibles sans authentification : ne jamais y placer de
  documents privés ou d’images non validées.
- **Modération MVP** : toute annonce soumise au backend reçoit le statut
  `pending` (« en attente ») par défaut et reste invisible dans le catalogue
  public jusqu’à son approbation par un administrateur. Les brouillons non
  soumis peuvent rester locaux au client.
- **Recherche MVP** : normaliser les caractères arabes avant comparaison et
  proposer des filtres par wilaya, commune, type de bien et intervalle de prix.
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
| `properties` | `id uuid`, `owner_id` (FK `profiles.id`), `title`, `description`, `deal_type`, `property_type`, `price_dzd`, `area_m2`, `rooms`, `wilaya_id`, `commune_id`, `search_text`, `status` (défaut `pending`), `moderation_note`, `reviewed_by`, `reviewed_at`, `created_at`, `updated_at`, `published_at` | Annonce, champs de recherche normalisés et cycle de modération. |
| `property_images` | `id uuid`, `property_id` (FK), `storage_path` (unique), `position`, `alt_text`, `created_at` | Métadonnées des images stockées dans les buckets Supabase; jamais les octets dans PostgreSQL. |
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
  `properties(wilaya_id, commune_id)`,
  `properties(property_type, price_dzd)`, ainsi que les FK de
  `property_images` et `reports`. `search_text` est maintenu à partir du titre,
  de la description et des libellés géographiques normalisés. Un index de
  recherche textuelle/trigramme ne sera retenu qu’après validation de la
  normalisation arabe et mesure des requêtes réelles.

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

Cycle MVP : une annonce locale non soumise peut rester un brouillon côté client;
sa création/soumission au backend produit une annonce `pending` par défaut.
Après examen, l’administrateur la passe à `approved` ou `rejected`; une annonce
approuvée peut ensuite devenir `archived` ou `suspended`. Toute modification
significative d’une annonce publiée la remet en `pending`. Une annonce rejetée
conserve le motif interne et peut être corrigée puis soumise à nouveau, toujours
en attente de validation.

1. L’utilisateur soumet les champs et photos; le backend crée l’annonce avec
   `status = 'pending'`, sans accepter de statut fourni par le client.
2. Les images restent dans le bucket privé temporaire; l’annonce et ses images
   n’apparaissent pas dans les lectures publiques.
3. Un administrateur examine les champs et images et choisit approuver, rejeter
   ou suspendre. Conserver l’auteur et la date de la décision.
4. Lors de l’approbation, une opération de confiance copie les images validées
   dans le bucket public, met à jour leurs chemins et publie l’annonce. Si la
   copie échoue, l’annonce ne doit pas être rendue visible.
5. Seules les annonces `approved` sont visibles dans le catalogue public; les
   images ainsi publiées sont accessibles publiquement par conception.
6. Un signalement crée un élément de file de modération; il ne supprime ni ne
   masque automatiquement l’annonce. Un seuil de suspension éventuel doit être
   décidé et audité séparément.
7. Les décisions administratives devraient être réalisées par des fonctions
   contrôlées (RPC/fonction Edge) ou des opérations RLS strictement réservées
   aux administrateurs. Le client ne peut pas écrire lui-même `reviewed_by`,
   `reviewed_at` ou forcer un statut d’approbation.

La limite MVP est de 5 images par annonce, 5 Mo par image, en JPEG, PNG ou WebP.
Quand une annonce repasse en attente après une modification, ses nouveaux médias
restent privés jusqu’à la prochaine approbation. Les anciennes images publiques
doivent être retirées du bucket public; leur URL peut toutefois rester
accessible temporairement depuis un cache externe. Une image publiée ne doit
donc jamais contenir d’information privée.
Le traitement anti-abus, la politique de conservation des signalements et les
délais de modération restent à définir avant la mise en production.

## 5. Principes RLS

Activer RLS sur **chaque** table exposée dans `public` et écrire les politiques
pour les opérations nécessaires (`SELECT`, `INSERT`, `UPDATE`, `DELETE`), pas
seulement une politique générale. Tester les règles avec des sessions
utilisateur, administrateur et anonyme.

| Ressource | Lecture | Écriture |
| --- | --- | --- |
| `profiles` | Utilisateur : son profil; champs publics minimaux éventuellement exposés via une vue dédiée. Admin : selon besoin. | L’utilisateur crée/met à jour son profil via une liste explicite de colonnes; interdiction de changer `role`. Suppression et élévation de rôle réservées à une procédure de confiance. |
| `wilayas`, `communes` | Référentiels actifs lisibles par tous. | Écriture réservée à l’administrateur. |
| `properties` | Anonyme et utilisateur : annonces `approved` seulement. Propriétaire : ses annonces en attente/rejetées et ses annonces approuvées. Admin : toutes les annonces. | Utilisateur authentifié : créer uniquement avec `owner_id = auth.uid()` et statut `pending` imposé côté base; modifier ses annonces selon leur état, sans pouvoir changer les champs de modération. Les changements significatifs d’une annonce approuvée la remettent en attente. |
| `property_images` | Le bucket privé permet l’accès au propriétaire et à l’administration autorisée. Le bucket public ne contient que des images d’annonces approuvées et ses objets sont lisibles publiquement. | L’utilisateur téléverse dans le bucket privé uniquement pour une annonce possédée. La copie vers le bucket public et la suppression des fichiers temporaires sont réservées à une opération de confiance après approbation. |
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
- Protéger aussi Storage : limiter le bucket privé temporaire au propriétaire
  de l’annonce et à l’administration autorisée. Le bucket public dédié ne
  contient que les images approuvées; un bucket public rend ses objets lisibles
  sans authentification, et une politique RLS ne peut pas rendre privés les
  objets qu’il contient. Utiliser des chemins non devinables
  `properties/<property_id>/<image_uuid>.<ext>`, sans considérer leur
  imprévisibilité comme une autorisation.
- Ne jamais faire confiance à l’extension ou au type MIME fourni par le client.
  Limiter à 5 fichiers par annonce et 5 Mo par fichier; valider taille, format
  et contenu réel côté serveur avant publication. Limiter les formats MVP à
  JPEG, PNG et WebP, empêcher les chemins arbitraires et toute écriture dans le
  dossier d’un autre compte.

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
sur un appareil/émulateur Android; vérifier la persistance des sessions et la
récupération du mot de passe par email pour le MVP. Google Sign-In est reporté à
la phase 2; avant son activation, configurer et tester les redirections Web et
les liens profonds Android.

L’arabe demeure la langue de l’interface; les colonnes `name_ar` constituent les
libellés canoniques. Les noms français des référentiels peuvent aider à la
recherche, sans imposer une direction LTR à la page. Les prix sont stockés en
dinars algériens (DZD), comme valeur numérique sans formatage, et formatés à
l’affichage. La recherche MVP normalise le texte saisi et les valeurs indexées :
suppression des diacritiques et du tatweel, unification `أ`, `إ`, `آ` en `ا` et
de `ى` en `ي`, puis normalisation des espaces. Ne pas fusionner `ة` et `ه`.
Appliquer cette normalisation au titre, à la description, à la wilaya et à la
commune; combiner la recherche textuelle avec des filtres optionnels par
identifiant de wilaya, commune, type de bien et intervalle de prix DZD inclusif.

## 7. Plan de migration

1. **Valider le référentiel et les politiques restantes** : liste géographique
   et source officielle, visibilité des contacts, conservation, délais de
   modération et limites opérationnelles. Revoir les migrations SQL et tests
   RLS avant toute donnée réelle.
2. **Préparer des migrations versionnées** : créer tables, contraintes,
   index, RLS et politiques Storage de manière reproductible; appliquer d’abord
   à un environnement de développement et tester les rôles anonyme, user et
   admin.
3. **Initialiser Auth et profils** : activer email/mot de passe pour le MVP,
   définir confirmation email et récupération de mot de passe, et créer
   automatiquement un profil `user` minimal à la création du compte. Tester
   absence d’élévation de rôle et séparation des utilisateurs. Reporter Google
   Sign-In à la phase 2.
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
   bucket privé temporaire et créer les annonces en `pending`. Ne migrer aucune
   donnée vers un compte choisi implicitement.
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
  politique de confirmation email et de récupération de compte.
- Délais de modération, motifs de rejet et procédure d’appel/signalement abusif.
- Redimensionnement des images, conservation des brouillons et stratégie de
  suppression/anonymisation.
- Recherche translittérée éventuelle et classement des résultats; la
  normalisation et les filtres du MVP sont fixés ci-dessus.
- Fournisseur Google Sign-In, redirections et liens profonds Android pour la
  phase 2.
- Durée de conservation des signalements et procédure de traitement des abus.

Les points ci-dessus doivent être validés avant d’intégrer Supabase ou des
données utilisateur réelles. Aucun schéma distant ni secret n’est requis pour
cette proposition.

## 9. Proposition d’ordre des migrations SQL

Les migrations sont versionnées, atomiques autant que possible, reproductibles
sur un projet local Supabase et accompagnées de tests. Les quatre décisions
MVP ci-dessus sont des contraintes de conception; aucune migration n’est
exécutée par ce document.

1. **`001_core_schema.sql`** — Activer les extensions PostgreSQL strictement
   nécessaires; créer les types contrôlés pour le rôle, l’opération, la
   catégorie et le statut; créer `profiles`, `wilayas`, `communes`,
   `properties`, `property_images`, `favorites` et `reports`; ajouter FK,
   `CHECK`, unicités, index de jointure et la valeur par défaut
   `properties.status = 'pending'`. Ajouter un trigger de création de profil
   minimal (`role = 'user'`) lié à `auth.users`, sans lire de rôle depuis des
   métadonnées modifiables par le client.
2. **`002_search_normalization.sql`** — Créer une fonction de normalisation
   arabe déterministe et testée; ajouter le champ `search_text` et un trigger
   qui le maintient à partir des champs recherchables et noms géographiques.
   Créer les index de filtres (wilaya, commune, type, prix, statut). Ajouter un
   index pour la recherche de texte seulement après avoir vérifié son
   comportement et ses performances sur des exemples arabes.
3. **`003_rls_policies.sql`** — Activer et forcer RLS sur chaque table publique;
   créer les politiques minimales par table et opération pour anon, user et
   admin; empêcher explicitement l’écriture client des champs de rôle et de
   modération. Inclure des tests négatifs de contournement (réattribution
   d’annonce, auto-approbation et accès croisé entre utilisateurs).
4. **`004_geography_seed.sql`** — Charger le référentiel des wilayas/communes
   vérifié et licencié, avec clés stables et commande idempotente. Ne pas
   utiliser les six annonces de démonstration comme données de production.
5. **`005_storage_policies.sql`** — Déclarer le bucket temporaire privé et le
   bucket public des images approuvées avec une limite de 5 Mo et les types
   autorisés; appliquer les contrôles de chemin/propriété aux uploads privés.
   Réserver la copie du privé vers le public à l’opération serveur de
   modération; imposer le maximum de 5 images par annonce dans une opération
   atomique côté serveur, car une simple contrainte de ligne ne suffit pas.
   Prévoir le retrait des objets publics quand une annonce repasse en attente.
   Les politiques SQL de `storage.objects` ne rendent pas privé un bucket
   public; tester explicitement l’accès anonyme attendu aux images approuvées
   et l’absence de nouveaux médias en attente dans ce bucket.
6. **`006_moderation_workflow.sql`** — Ajouter les fonctions transactionnelles
   contrôlées de soumission, approbation, rejet et suspension, les changements
   d’état autorisés, l’audit et le passage en attente après modification
   significative. Coordonner l’approbation avec la copie Storage de façon à ne
   jamais publier une annonce dont les images publiques ne sont pas prêtes.

Avant production, appliquer les migrations sur un environnement isolé, exécuter
les tests RLS et Storage pour les trois niveaux d’accès (anonyme, utilisateur,
administrateur), vérifier les migrations aller/retour lorsque possible et
confirmer une sauvegarde/restauration. Les clés et secrets seront configurés
hors du dépôt et ne font pas partie de ces migrations.
