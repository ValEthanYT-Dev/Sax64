# Sax64 AUv3

Sampler 64 pads (instrument AUv3 `aumu` / `sx64` / `Lcal`) pour GarageBand iPad.

## Arborescence

```
Sax64/
├── project.yml                 XcodeGen (app + extension)
├── Shared/                     compilé dans les deux cibles
│   ├── Sax64Config.swift       modèle, dispositions de notes, identifiants
│   ├── AppGroupStorage.swift
│   ├── DocumentPicker.swift
│   └── Theme.swift
├── App/                        app hôte
│   ├── Sax64App.swift, ContentView.swift, LibraryViewModel.swift, HelpView.swift
│   ├── Info.plist
│   └── Sax64.entitlements
├── AUv3/                       extension .appex
│   ├── AudioUnitFactory.swift
│   ├── Sax64AudioUnit.swift
│   ├── DSP/                    DSPKernel.{hpp,cpp}, DSPKernelAdapter.{h,mm}
│   ├── UI/                     Sax64View, PadGridView, AUViewModel
│   ├── Sax64AUv3-Bridging-Header.h
│   ├── Info.plist              AudioComponents
│   └── Sax64AUv3.entitlements
├── Tests/dsp_test.cpp          tests du moteur (sans Xcode)
└── .github/workflows/build.yml
```

## Installation (Mac avec Xcode requis)

1. `brew install xcodegen`
2. Dans le dossier : `xcodegen generate`, puis ouvrir `Sax64.xcodeproj`.
3. Pour les deux cibles, onglet Signing & Capabilities : choisir votre Team.
4. Si la signature refuse les identifiants, remplacer `com.local.sax64` partout
   (project.yml, les deux .entitlements, `Sax64Identifiers.appGroup`), puis regénérer.
5. Brancher l'iPad Air 3, activer le mode développeur (iPadOS 16+), lancer la cible **Sax64**.

Avec un Apple ID gratuit, l'app expire au bout de 7 jours.

## Utilisation

1. Ouvrir l'app Sax64 une fois.
2. GarageBand : Externe > Extensions Audio Unit > Sax64 AUv3.
3. Toucher un pad pour le sélectionner, puis « Import WAV » : plusieurs fichiers
   remplissent les pads libres dans l'ordre des noms ; un seul remplace le pad.
4. Launchpad Mini MK3 en mode Drums. Disposition par défaut : Drum Rack 36-99.
   Autre disposition ou pad isolé : menu « Disposition des notes » ou « MIDI Learn ».

## Comportements

- One-Shot : joue jusqu'au bout. Gate : joue tant que le pad est tenu.
  Loop : un appui démarre, le suivant arrête.
- Choke (groupes 1 à 8) : un pad coupe les autres pads du même groupe.
- Octave +1 : les notes reçues 12 demi-tons plus haut déclenchent les mêmes pads.
- Limites : 30 s par sample, 220 Mo décodés au total, 128 voix.
- L'export JSON contient les réglages et les noms de fichiers, pas l'audio.
- Les LED du Launchpad ne sont pas pilotées.

## Sans Mac (Windows)

1. Créer un dépôt GitHub dont la racine est le contenu de ce dossier (avec `.github`).
2. Onglet Actions > build > Run workflow, puis télécharger `Sax64-unsigned-ipa`.
3. Installer l'IPA sur l'iPad avec Sideloadly, en conservant l'extension.

Une signature sans l'App Group prévu peut empêcher le partage app / instrument.
Dans ce cas, importer les WAV directement depuis la vue de l'instrument.
Cette voie n'a pas été testée.
