# Complicate

Complications Apple Watch pour les données que vos appareils mesurent déjà mais
qu'aucune complication native n'isole : pas, VFC, phases de sommeil, temps
d'écran, batteries iPhone + Watch combinées, stockage, qualité de l'air.

Construit sur **WidgetKit** (watchOS 10+), pas sur ClockKit.

---

## Le principe directeur

Une complication tierce échoue presque toujours de la même façon : elle est
*correcte* mais elle a l'air étrangère. Trop grasse, mal alignée, une teinte qui
ignore le cadran, une jauge sur une donnée sans plage réelle.

Complicate part de la contrainte inverse : **le cadran appartient à Apple, pas à
l'app**. Chaque décision ci-dessous découle de là.

| Décision | Pourquoi |
|---|---|
| `Gauge` système (`.accessoryCircularCapacity`) plutôt qu'un `Circle().trim()` | L'épaisseur d'anneau, la géométrie des extrémités et le comportement en mode `.accented` sont impossibles à reproduire à la main — et un anneau trop fin se voit immédiatement à côté d'Activité. |
| Grille rectangulaire à trois lignes, interligne 1 pt | L'espacement SwiftUI par défaut (8 pt) transforme le bloc en trois lignes sans rapport à cette taille. |
| Aucun `padding` dans la famille `.accessoryCorner` | Le système applique déjà son propre retrait ; en ajouter décale le glyphe hors de l'arc optique. |
| La hiérarchie passe par `.widgetAccentable(_:)`, pas par la couleur | Sur la plupart des cadrans, watchOS aplatit la vue en deux groupes et les recolore. Seul le *groupement* survit. |
| Jamais de zéro inventé | Une donnée absente s'affiche en tiret. Un « 0 » fabriqué est indiscernable d'un vrai zéro. |
| Une jauge exige une plage honnête | `DisplayStyle.resolved(for:)` dégrade automatiquement le style pour les données sans échelle (rappels restants, version d'iOS). |

---

## Architecture

```
Sources/
├── ComplicateKit/          # Domaine — sans SwiftUI
│   ├── Model/              # MetricKind, MetricCatalog, MetricValue, configuration
│   ├── Providers/          # HealthKit, batterie, système, EventKit, Screen Time, environnement
│   ├── Store/              # Snapshot partagé (App Group), registre des complications installées
│   ├── Sync/               # Pont WatchConnectivity
│   ├── Refresh/            # Budget de réveils + ordonnanceur
│   └── Design/             # Palette, typographie, métriques de layout, formateur
├── ComplicateUI/           # Vues par famille + composants
└── ComplicateIntents/      # AppIntent de configuration (éditeur de cadran)

Apps/iOS/                   # App iPhone : autorisations, catalogue, aperçu
Apps/Watch/                 # App watchOS : boucle de rafraîchissement
Extensions/WatchWidgets/    # Les complications
Extensions/ScreenTimeReport/# Extension DeviceActivityReport
```

Les couches partagées sont compilées dans chaque cible plutôt que livrées comme
framework : l'extension de complication charge ainsi un binaire plus petit, sans
framework dynamique à résoudre avant la première entrée de timeline.

### Le flux de données

```
HealthKit ─┐
EventKit  ─┤
Système   ─┼─► MetricRegistry ──► MetricSnapshot ──► TimelineProvider ──► Vue
Réseau    ─┤                     (App Group,
iPhone ────┘                      JSON atomique)
 (WatchConnectivity)
```

**Le fournisseur de timeline ne lit aucune donnée.** Il ne peut pas : il tourne
dans un processus d'extension éphémère, sans accès HealthKit en arrière-plan,
sans localisation, avec une échéance stricte. Tout ce qu'il affiche a été écrit
plus tôt par l'app watch ou poussé depuis l'iPhone.

---

## Le budget de rafraîchissement

C'est la contrainte qui casse le plus souvent ce type d'app, et elle échoue
*silencieusement* : watchOS ne renvoie pas d'erreur, il cesse simplement de vous
réveiller, et la complication se fige en donnant l'impression d'un bug.

Quatre mécanismes, du moins cher au plus cher :

1. **Observateurs HealthKit** (`HKObserverQuery` + livraison en arrière-plan) —
   gratuits. HealthKit réveille l'app quand un échantillon arrive. C'est pour
   cela que le nombre de pas est en général déjà à jour avant tout réveil
   planifié.
2. **Projection de timeline** — gratuite. Un compte à rebours évolue de façon
   prévisible : une seule lecture alimente une douzaine d'entrées correctes
   (`RefreshScheduler.projectionDates`).
3. **Réveil d'arrière-plan planifié** — compté. Un créneau met à jour *toutes*
   les métriques dues, jamais une seule.
4. **Transfert iPhone → Watch** — plafonné à ~50/jour par le système.
   `transferCurrentComplicationUserInfo` est réservé aux changements qui
   modifient réellement l'affichage ; le reste passe par
   `updateApplicationContext`, illimité mais coalescé.

`RefreshBudget` tient un registre glissant et refuse une dépense qu'il ne peut
pas se permettre. `InstalledMetricsRegistry` garantit qu'on ne dépense jamais un
créneau pour une donnée qui n'est sur aucun cadran — le fournisseur de timeline
enregistre chaque configuration qu'on lui demande, et une complication retirée
sort du registre en 36 h.

Les compteurs restants sont visibles dans l'onglet **Accès** de l'app iPhone.

---

## Familles supportées

| Famille | Vue | Note |
|---|---|---|
| `.accessoryCircular` | `CircularComplicationView` | |
| `.accessoryCorner` | `CornerComplicationView` | Le texte courbe passe par `.widgetLabel` ; les données à plage réelle reçoivent une jauge courbe plutôt qu'un texte. |
| `.accessoryRectangular` | `RectangularComplicationView` | Seule famille avec de la place pour un contexte : en-tête, valeur, détail. |
| `.accessoryInline` | `InlineComplicationView` | watchOS impose la police et la couleur ; toute la conception tient dans le choix de la chaîne. |
| Cadran X-Large | `ExtraLargeComplicationView` | |

**Sur le X-Large :** `WidgetFamily.accessoryExtraLarge` n'existe pas. Le cadran
X-Large affiche le widget **circulaire** dans un emplacement bien plus grand.
« Supporter l'extra large » signifie donc détecter la géométrie reçue et
re-composer — pas déclarer une famille de plus. À ~180 pt, le chiffre n'est plus
toute la complication et il y a soudain la place pour le libellé et l'objectif,
exactement ce que font les complications X-Large d'Apple.

---

## Personnalisation

Quatre choix, exposés dans l'éditeur de cadran via `WidgetConfigurationIntent` :
donnée, style, couleur, donnée secondaire — plus deux interrupteurs (libellé,
fond).

Des préréglages combinables, pas un éditeur pixel par pixel. C'est la limite
posée par le cahier des charges, et c'est aussi ce qui garantit que *toute*
combinaison possible reste à sa place sur un cadran Apple Watch.

L'objectif d'une jauge se règle dans l'app iPhone plutôt que dans l'éditeur de
cadran : c'est un nombre, et la saisie numérique sur un écran de 41 mm est une
mauvaise expérience.

Le sélecteur de données est un `AppEntity` avec requête, non un `AppEnum` : cela
permet de grouper par catégorie et surtout de **masquer** les données que le
matériel ne produit pas, pour qu'un porteur de Series 6 ne se voie jamais
proposer la température du poignet avant de récolter un tiret.

---

## Indicateurs

| Catégorie | Données | Source |
|---|---|---|
| Activité | pas, distance, étages, minutes debout, minutes d'exercice | HealthKit |
| Cœur | FC au repos, VFC, zone cardio en cours | HealthKit |
| Sommeil | durée, phases (léger/profond/paradoxal), température du poignet | HealthKit |
| Respiration | fréquence respiratoire, SpO₂ | HealthKit |
| Usage iPhone | temps d'écran, notifications reçues, app la plus utilisée | DeviceActivity |
| Batterie | iPhone + Watch combinées, autonomie estimée | Système + WatchConnectivity |
| Système | stockage iPhone, version OS + mise à jour disponible | Système |
| Productivité | rappels restants, prochain événement + compte à rebours | EventKit |
| Environnement | qualité de l'air (AQI), indice UV | Open-Meteo, WeatherKit |

Quelques points où l'implémentation refuse la facilité :

- **Sommeil** — le temps *au lit* est exclu. Le compter est la façon classique
  dont un tracker flatte son utilisateur.
- **Température du poignet** — affichée en écart par rapport à la médiane des
  30 derniers jours, comme Santé. Une température absolue au poignet ne veut
  rien dire, et l'app attend cinq nuits avant d'afficher quoi que ce soit.
- **Autonomie batterie** — aucune API publique ne la donne. Elle est calculée à
  partir de la pente de décharge observée sur 12 h et affiche un tiret tant que
  l'historique est insuffisant.
- **Zone cardio** — `.noData` hors entraînement. Un numéro de zone au repos est
  du bruit.
- **AQI** — échelle européenne ou américaine selon la région de l'utilisateur.
- **Temps d'écran** — ne se rafraîchit que lorsque l'app iPhone affiche une vue
  `DeviceActivityReport`. C'est une contrainte du bac à sable Screen Time, pas
  un raccourci : l'extension de rapport est le seul processus autorisé à lire
  ces chiffres, et le conteneur App Group est la seule sortie prévue. Un rapport
  de la veille n'est jamais présenté comme celui du jour.

---

## Compiler

```bash
brew install xcodegen
./Scripts/bootstrap.sh
open Complicate.xcodeproj
```

Le `.xcodeproj` n'est pas versionné : `project.yml` décrit la même structure sous
une forme relisible en diff, alors qu'un pbxproj à quatre cibles est le pire
fichier possible pour résoudre un conflit.

Ensuite, dans Xcode : équipe de signature sur les quatre cibles, puis vos propres
identifiants de bundle et d'App Group. **L'App Group doit être identique sur les
quatre cibles** — c'est le seul canal par lequel le snapshot circule ; s'il
diffère, les complications s'affichent vides.

Capacités à activer sur l'App ID : HealthKit (+ livraison en arrière-plan sur la
cible watch), Family Controls, WeatherKit, App Groups. Family Controls et
WeatherKit exigent un compte développeur payant approuvé ; sans eux l'app compile
et tout le reste fonctionne, ces indicateurs affichant simplement « Non
disponible sur cet appareil ».

### Tests

```bash
xcodebuild test -scheme Complicate -destination 'platform=iOS Simulator,name=iPhone 15'
```

Les tests couvrent ce qui casse silencieusement : mise à l'échelle des jauges,
largeur des chaînes formatées (une chaîne d'un glyphe de trop et la complication
se réduit à 75 % et jure à côté des natives), comptabilité du budget de réveils,
et fusion de snapshots hors séquence — les trois producteurs (rafraîchissement
d'arrière-plan, observateurs HealthKit, WatchConnectivity) n'ont aucune garantie
d'ordre.

---

## Confidentialité

Aucune donnée ne quitte les appareils de l'utilisateur. Les seules requêtes
réseau concernent la qualité de l'air (Open-Meteo, coordonnées arrondies à
3 décimales) et l'indice UV (WeatherKit), et uniquement si ces indicateurs sont
placés sur un cadran. HealthKit est en lecture seule — `toShare` est vide, ce qui
raccourcit d'autant la feuille d'autorisation.

Les complications adossées à HealthKit sont marquées `.privacySensitive` et
watchOS les masque poignet baissé, comme la complication Fréquence cardiaque
native.
