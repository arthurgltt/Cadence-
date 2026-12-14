#!/usr/bin/env python3
"""Métadonnées App Intents Cadence (v23) + injection dans l'IPA.

Sans `Metadata.appintents/extract.actionsdata` dans le bundle,
Siri, Raccourcis et Spotlight ne découvrent aucun App Intent
(constat v19 sur l'iPhone de l'utilisateur). Xcode génère ce fichier
via `appintentsmetadataprocessor`, absent du SDK Darwin slim
d'xtool. Le format est du JSON ; ce script le génère à la main,
fidèle aux exemples publics vérifiés le 2026-12-14 :

- CookingSupport.framework, iOS 18.4 bêta (actions, paramètres
  entité, entités, requêtes, valueType primitive/entity/array) ;
- Myne Widgets, build iOS réel (action sans paramètre,
  availabilityAnnotations, visibilityMetadata, outputFlags) ;
- Superwhisper iOS, IPA App Store décodée (autoShortcuts :
  actionIdentifier, phraseTemplates en chaînes avec
  ${applicationName}, shortTitle chaîne, systemImageName ;
  autoShortcutProviderMangledName = "Module.Provider") ;
- notes techniques intents-mcp (clés racine, supportedModes
  1 = arrière-plan / 2 = premier plan, typeIdentifier
  primitive : 0 String, 1 Bool, 8 Date ; version.json).

v21, corrections d'après les fichiers réels relus en public
(notes techniques intents-mcp, 1 269 actions de macOS 27 ;
recherche jot-mobile sur iOS 26.3) :
- `categoryName` vit dans `descriptionMetadata`, pas à la
  racine de l'action (v20 le plaçait au mauvais niveau) ;
- `sideEffect` est présent sur toutes les actions réelles
  (`null` ou un objet) : émis à `null` ;
- le résumé de paramètres existe sous
  `parameterSummary.formatString` (observé sur iOS 26.3) :
  émis pour chaque action, miroir des `parameterSummary`
  Swift. Sa forme complète reste non confirmée ; si le
  système le rejette, c'est le premier champ à retirer.

Principe : noyau propre et valide plutôt que champs devinés.
Le script valide sa propre cohérence (phrases -> paramètres,
raccourcis -> actions, entités/requêtes/énumérations
référencées) avant d'écrire quoi que ce soit, et injecte
dans une copie temporaire vérifiée avant de remplacer l'IPA :
un échec ne corrompt jamais l'archive d'origine.

Usage :
    inject-appintents.py [chemin/Cadence.ipa]

Écrit les métadonnées dans Resources/AppIntentsMetadata/
(app + widget), puis les injecte dans l'IPA :
    Payload/Cadence.app/Metadata.appintents/…
    Payload/Cadence.app/PlugIns/CadenceWidget.appex/Metadata.appintents/…
L'ajout de fichiers ne touche ni le binaire ni ses
entitlements signés ; SideStore re-signe et régénère
CodeResources à l'installation.
"""

import json
import os
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
METADATA_DIR = os.path.join(ROOT, "Resources", "AppIntentsMetadata")

# version.json voisin, forme de l'exemple Notes (iOS 27) :
# {"toolsVersion": "27A200c", "version": "3.0"}.
VERSION_JSON = {"toolsVersion": "27A200c", "version": "3.0"}
GENERATOR = {"name": "xcode-tools", "version": "27A200c"}

AVAILABILITY = {
    "LNPlatformNameWildcard": {"introducedVersion": "*"},
    "LNPlatformNameIOS": {"introducedVersion": "26.0"},
}


def mangled(module: str, type_name: str) -> str:
    """Nom manglé Swift d'un type valeur : <len>Module<len>TypeV."""
    return f"{len(module)}{module}{len(type_name)}{type_name}V"


def localized(key: str) -> dict:
    return {"key": key, "alternatives": []}


def primitive(type_identifier: int) -> dict:
    # 0 String, 1 Bool, 2 Int, 8 Date (mapping public vérifié).
    return {"primitive": {"wrapper": {"typeIdentifier": type_identifier}}}


def entity_type(type_name: str) -> dict:
    return {"entity": {"wrapper": {"typeName": type_name}}}


def parameter(
    name: str,
    title: str,
    value_type: dict,
    *,
    description: str = "",
    optional: bool = False,
    capabilities: int = 0,
    dynamic_options: int = 0,
    query_identifier: str | None = None,
) -> dict:
    param = {
        "name": name,
        "title": localized(title),
        "parameterDescription": localized(description),
        "isOptional": optional,
        "isInput": False,
        "valueType": value_type,
        "resolvableInputTypes": [],
        "typeSpecificMetadata": [],
        "dynamicOptionsSupport": dynamic_options,
        "capabilities": capabilities,
        "inputConnectionBehavior": 0,
    }
    if query_identifier:
        param["queryIdentifier"] = query_identifier
    return param


def action(
    module: str,
    identifier: str,
    title: str,
    description: str,
    *,
    category: str,
    parameters: list,
    open_app: bool,
    summary: str,
    discoverable: bool = True,
    output_type: dict | None = None,
    keywords: list | None = None,
) -> dict:
    entry = {
        "identifier": identifier,
        "fullyQualifiedTypeName": f"{module}.{identifier}",
        "mangledTypeName": mangled(module, identifier),
        "mangledTypeNameV2": mangled(module, identifier),
        "mangledTypeNameByBundleIdentifier": {},
        "mangledTypeNameByBundleIdentifierV2": {},
        "title": localized(title),
        "descriptionMetadata": {
            "descriptionText": localized(description),
            "searchKeywords": keywords or [],
            "categoryName": category,
        },
        "parameterSummary": {"formatString": summary},
        "sideEffect": None,
        "parameters": parameters,
        "isDiscoverable": discoverable,
        "visibilityMetadata": {
            "isDiscoverable": discoverable,
            "assistantOnly": False,
        },
        "openAppWhenRun": open_app,
        # 1 = arrière-plan, 2 = premier plan (notes publiques).
        "supportedModes": 2 if open_app else 1,
        "systemProtocols": [],
        "systemProtocolMetadata": [],
        "systemProtocolMetadataV2": [],
        "typeSpecificMetadata": [],
        "assistantDefinedSchemas": [],
        "assistantDefinedSchemaTraits": [],
        "requiredCapabilities": [],
        "effectiveBundleIdentifiers": [],
        "availabilityAnnotations": AVAILABILITY,
        "authenticationPolicy": 0,
        "isAuthPolExplicit": False,
        "presentationStyle": 0,
        "outputFlags": 0,
    }
    if output_type is not None:
        entry["outputType"] = output_type
    return entry


def app_metadata() -> dict:
    module = "Cadence"
    actions = {
        "CaptureNoteIntent": action(
            module,
            "CaptureNoteIntent",
            "Capturer dans Cadence",
            "Déchargez une pensée en vrac : Cadence la trie sur "
            "l'appareil en tâches, rendez-vous, idées et listes et notes datés.",
            category="Capture",
            parameters=[
                parameter(
                    "text",
                    "Note en vrac",
                    primitive(0),
                    description="Ce que Cadence doit organiser, par "
                    "exemple « réviser l'histoire pour jeudi et "
                    "appeler le dentiste demain ».",
                )
            ],
            open_app=False,
            summary="Capturer ${text} dans Cadence",
            output_type=primitive(0),
            keywords=["note", "capture", "tâche", "organiser", "rappel"],
        ),
        "NextDeadlineIntent": action(
            module,
            "NextDeadlineIntent",
            "Prochaine échéance",
            "La prochaine tâche ou le prochain rendez-vous daté "
            "dans Cadence.",
            category="Consultation",
            parameters=[],
            open_app=False,
            summary="Prochaine échéance dans Cadence",
            output_type=primitive(0),
            keywords=["échéance", "prochain", "rendez-vous"],
        ),
        "TodaySummaryIntent": action(
            module,
            "TodaySummaryIntent",
            "Résumé du jour",
            "Le brief du jour de Cadence.",
            category="Consultation",
            parameters=[],
            open_app=False,
            summary="Résumé du jour dans Cadence",
            output_type=primitive(0),
            keywords=["résumé", "jour", "brief", "aujourd'hui"],
        ),
        "CompleteTaskIntent": action(
            module,
            "CompleteTaskIntent",
            "Terminer une tâche",
            "Marque une tâche Cadence comme terminée ; elle vit "
            "ensuite dans Notes, section Terminées.",
            category="Tâches",
            parameters=[
                parameter(
                    "task",
                    "Tâche",
                    entity_type("CadenceTaskEntity"),
                    description="La tâche à terminer.",
                    capabilities=8,
                    dynamic_options=1,
                    query_identifier="CadenceTaskQuery",
                )
            ],
            open_app=False,
            summary="Terminer ${task} dans Cadence",
            keywords=["terminer", "cocher", "fait"],
        ),
        "OpenCadenceIntent": action(
            module,
            "OpenCadenceIntent",
            "Ouvrir Cadence",
            "Ouvre Cadence sur la page Jour ou sur la page Notes.",
            category="Navigation",
            parameters=[
                parameter(
                    "destination",
                    "Page",
                    {
                        "linkEnumeration": {
                            "wrapper": {"typeName": "CadenceDestination"}
                        }
                    },
                    description="La page à ouvrir.",
                    optional=True,
                )
            ],
            open_app=True,
            summary="Ouvrir ${destination} dans Cadence",
            keywords=["ouvrir", "écrire", "notes"],
        ),
        "OpenCaptureIntent": action(
            module,
            "OpenCaptureIntent",
            "Écrire dans Cadence",
            "Ouvre Cadence directement sur la page Écrire, curseur actif.",
            category="Capture",
            parameters=[],
            open_app=True,
            summary="Écrire dans Cadence",
            keywords=["écrire", "capture", "nouvelle", "note"],
        ),
    }

    entities = {
        "CadenceTaskEntity": {
            "typeName": "CadenceTaskEntity",
            "fullyQualifiedTypeName": "Cadence.CadenceTaskEntity",
            "mangledTypeName": mangled(module, "CadenceTaskEntity"),
            "mangledTypeNameByBundleIdentifier": {},
            "displayTypeName": localized("Tâche Cadence"),
            "defaultQueryIdentifier": "Cadence.CadenceTaskQuery",
            "transient": False,
            "properties": [
                {
                    "identifier": "title",
                    "title": localized("Titre"),
                    "valueType": primitive(0),
                    "isOptional": False,
                    "capabilities": 0,
                },
                {
                    "identifier": "kindLabel",
                    "title": localized("Nature"),
                    "valueType": primitive(0),
                    "isOptional": False,
                    "capabilities": 0,
                },
                {
                    "identifier": "date",
                    "title": localized("Échéance"),
                    "valueType": primitive(8),
                    "isOptional": True,
                    "capabilities": 0,
                },
                {
                    "identifier": "isDone",
                    "title": localized("Terminée"),
                    "valueType": primitive(1),
                    "isOptional": False,
                    "capabilities": 0,
                },
            ],
            "visibilityMetadata": {
                "isDiscoverable": True,
                "assistantOnly": False,
            },
            "availabilityAnnotations": AVAILABILITY,
            "requiredCapabilities": [],
            "systemProtocolMetadata": [],
            "systemProtocolMetadataV2": [],
            "assistantDefinedSchemas": [],
            "effectiveBundleIdentifiers": [],
        }
    }

    queries = {
        "CadenceTaskQuery": {
            "identifier": "CadenceTaskQuery",
            "queryType": "CadenceTaskQuery",
            "fullyQualifiedIdentifier": "Cadence.CadenceTaskQuery",
            "mangledTypeName": mangled(module, "CadenceTaskQuery"),
            "mangledTypeNameByBundleIdentifier": {},
            "entityType": "CadenceTaskEntity",
            "parameters": [],
            "sortingOptions": [],
            # EntityStringQuery + suggestions (exemple public : 6).
            "capabilities": 6,
            "defaultQueryForEntity": True,
            "visibilityMetadata": {
                "isDiscoverable": True,
                "assistantOnly": False,
            },
            "availabilityAnnotations": AVAILABILITY,
            "effectiveBundleIdentifiers": [],
        }
    }

    enums = [
        {
            "identifier": "CadenceDestination",
            "fullyQualifiedTypeName": "Cadence.CadenceDestination",
            "mangledTypeName": mangled(module, "CadenceDestination"),
            "mangledTypeNameByBundleIdentifier": {},
            "displayTypeName": localized("Page Cadence"),
            "cases": [
                {
                    "identifier": "write",
                    "displayRepresentation": {
                        "title": localized("Jour")
                    },
                },
                {
                    "identifier": "notes",
                    "displayRepresentation": {
                        "title": localized("Notes")
                    },
                },
            ],
            "visibilityMetadata": {
                "isDiscoverable": True,
                "assistantOnly": False,
            },
            "availabilityAnnotations": AVAILABILITY,
            "effectiveBundleIdentifiers": [],
            "assistantDefinedSchemas": [],
            "requiredCapabilities": [],
            "systemProtocolMetadata": [],
            "systemProtocolMetadataV2": [],
        }
    ]

    # Phrases françaises, miroir exact de CadenceShortcuts
    # (Intents.swift) : ${applicationName} et ${paramètre}.
    auto_shortcuts = [
        {
            "actionIdentifier": "CaptureNoteIntent",
            "phraseTemplates": [
                "Note ${text} dans ${applicationName}",
                "Capture ${text} dans ${applicationName}",
                "Dans ${applicationName}, note ${text}",
                "Ajoute ${text} à ${applicationName}",
            ],
            "shortTitle": "Capturer",
            "systemImageName": "square.and.pencil",
        },
        {
            "actionIdentifier": "NextDeadlineIntent",
            "phraseTemplates": [
                "Quelle est ma prochaine échéance dans ${applicationName}",
                "Prochaine échéance ${applicationName}",
                "Qu'est-ce qui arrive dans ${applicationName}",
            ],
            "shortTitle": "Prochaine échéance",
            "systemImageName": "calendar.badge.clock",
        },
        {
            "actionIdentifier": "TodaySummaryIntent",
            "phraseTemplates": [
                "Résumé du jour ${applicationName}",
                "Qu'ai-je à faire aujourd'hui dans ${applicationName}",
                "Mon brief ${applicationName}",
            ],
            "shortTitle": "Résumé du jour",
            "systemImageName": "sun.max.fill",
        },
        {
            "actionIdentifier": "CompleteTaskIntent",
            "phraseTemplates": [
                "Termine ${task} dans ${applicationName}",
                "Dans ${applicationName}, termine ${task}",
                "Marque ${task} comme terminée dans ${applicationName}",
            ],
            "shortTitle": "Terminer une tâche",
            "systemImageName": "checkmark.circle.fill",
        },
        {
            "actionIdentifier": "OpenCaptureIntent",
            "phraseTemplates": [
                "Écrire dans ${applicationName}",
                "Nouvelle note ${applicationName}",
                "Nouvelle capture ${applicationName}",
            ],
            "shortTitle": "Écrire",
            "systemImageName": "square.and.pencil",
        },
        {
            "actionIdentifier": "OpenCadenceIntent",
            "phraseTemplates": [
                "Ouvre ${applicationName}",
                "Ouvre ${destination} dans ${applicationName}",
            ],
            "shortTitle": "Ouvrir Cadence",
            "systemImageName": "house.fill",
        },
    ]

    return {
        "version": 1,
        "generator": GENERATOR,
        "actions": actions,
        "entities": entities,
        "queries": queries,
        "enums": enums,
        "autoShortcuts": auto_shortcuts,
        "autoShortcutProviderMangledName": "Cadence.CadenceShortcuts",
        "shortcutTileColor": 14,
        "assistantIntents": [],
        "assistantEntities": [],
        "negativePhrases": [],
        "assistantIntentNegativePhrases": [],
    }


def widget_metadata() -> dict:
    """Métadonnées de l'extension : contrôle Écrire et case
    interactive de la liste. Non découvrables dans Raccourcis,
    mais le système les exige pour exécuter ces intents."""
    module = "CadenceWidget"
    actions = {
        "OpenCaptureControlIntent": action(
            module,
            "OpenCaptureControlIntent",
            "Écrire dans Cadence",
            "Ouvre Cadence directement sur la page Écrire.",
            category="Capture",
            parameters=[],
            open_app=True,
            summary="Écrire dans Cadence",
            discoverable=False,
        ),
        "CompleteFromWidgetIntent": action(
            module,
            "CompleteFromWidgetIntent",
            "Terminer depuis le widget",
            "Termine une tâche depuis la liste du widget Cadence.",
            category="Tâches",
            parameters=[
                parameter(
                    "itemID",
                    "Élément",
                    primitive(0),
                    description="Identifiant de la tâche à terminer.",
                )
            ],
            open_app=False,
            summary="Terminer une tâche depuis le widget",
            discoverable=False,
        ),
    }
    return {
        "version": 1,
        "generator": GENERATOR,
        "actions": actions,
        "entities": {},
        "queries": {},
        "enums": [],
        "autoShortcuts": [],
        "shortcutTileColor": 14,
        "assistantIntents": [],
        "assistantEntities": [],
        "negativePhrases": [],
        "assistantIntentNegativePhrases": [],
    }


def validate(name: str, metadata: dict) -> None:
    """Cohérence interne avant écriture : une phrase qui
    référence un paramètre inexistant, un raccourci vers une
    action absente ou une entité non déclarée doivent faire
    échouer le build ici, pas silencieusement sur l'iPhone."""
    import re

    actions = metadata["actions"]
    entities = metadata["entities"]
    queries = metadata["queries"]
    enums = {entry["identifier"] for entry in metadata["enums"]}
    for identifier, entry in actions.items():
        assert entry["identifier"] == identifier, (name, identifier)
        params = {param["name"] for param in entry["parameters"]}
        summary = entry["parameterSummary"]["formatString"]
        for ref in re.findall(r"\$\{(\w+)\}", summary):
            assert ref in params, (name, identifier, "summary", ref)
        for param in entry["parameters"]:
            value_type = param["valueType"]
            if "entity" in value_type:
                entity = value_type["entity"]["wrapper"]["typeName"]
                assert entity in entities, (name, identifier, entity)
                query = param.get("queryIdentifier")
                assert query in queries, (name, identifier, query)
            if "linkEnumeration" in value_type:
                enum = value_type["linkEnumeration"]["wrapper"]["typeName"]
                assert enum in enums, (name, identifier, enum)
    for entity in entities.values():
        query = entity["defaultQueryIdentifier"].split(".")[-1]
        assert query in queries, (name, "defaultQuery", query)
        assert queries[query]["entityType"] == entity["typeName"]
    for shortcut in metadata["autoShortcuts"]:
        identifier = shortcut["actionIdentifier"]
        assert identifier in actions, (name, "shortcut", identifier)
        params = {p["name"] for p in actions[identifier]["parameters"]}
        for phrase in shortcut["phraseTemplates"]:
            assert "${applicationName}" in phrase, (name, phrase)
            for ref in re.findall(r"\$\{(\w+)\}", phrase):
                assert ref == "applicationName" or ref in params, (
                    name, identifier, phrase, ref,
                )


def write_metadata() -> dict:
    """Écrit les fichiers source versionnés, retourne les chemins."""
    written = {}
    for name, metadata in (("app", app_metadata()), ("widget", widget_metadata())):
        validate(name, metadata)
        directory = os.path.join(METADATA_DIR, name, "Metadata.appintents")
        os.makedirs(directory, exist_ok=True)
        # Une ligne JSON UTF-8, comme le fichier généré par Xcode.
        actions_path = os.path.join(directory, "extract.actionsdata")
        with open(actions_path, "w", encoding="utf-8") as handle:
            json.dump(metadata, handle, ensure_ascii=False, separators=(",", ":"))
            handle.write("\n")
        version_path = os.path.join(directory, "version.json")
        with open(version_path, "w", encoding="utf-8") as handle:
            json.dump(VERSION_JSON, handle, ensure_ascii=False)
            handle.write("\n")
        written[name] = directory
    return written


def inject(ipa_path: str, metadata_dirs: dict) -> None:
    """Ajoute Metadata.appintents dans l'app et l'extension.

    Travaille sur une copie temporaire vérifiée, puis remplace
    l'IPA d'un seul geste : un échec en cours de route laisse
    l'archive d'origine intacte."""
    import shutil

    targets = {
        "app": "Payload/Cadence.app/Metadata.appintents",
        "widget": "Payload/Cadence.app/PlugIns/CadenceWidget.appex"
        "/Metadata.appintents",
    }
    with zipfile.ZipFile(ipa_path) as archive:
        names = archive.namelist()
    assert any(name.endswith("CadenceWidget.appex/Info.plist") for name in names), (
        "extension widget absente de l'IPA : injection refusée"
    )
    with tempfile.TemporaryDirectory() as staging:
        for name, target in targets.items():
            destination = os.path.join(staging, target)
            os.makedirs(destination, exist_ok=True)
            for filename in ("extract.actionsdata", "version.json"):
                with open(
                    os.path.join(metadata_dirs[name], filename), "rb"
                ) as source, open(
                    os.path.join(destination, filename), "wb"
                ) as sink:
                    sink.write(source.read())
        working = os.path.join(staging, "Cadence.ipa")
        shutil.copyfile(ipa_path, working)
        # zip met à jour l'archive en place, autres entrées intactes.
        subprocess.run(
            ["zip", "-q", "-r", working, "Payload"],
            cwd=staging,
            check=True,
        )
        verify(working)
        os.replace(working, ipa_path)


def verify(ipa_path: str) -> None:
    with zipfile.ZipFile(ipa_path) as archive:
        names = archive.namelist()
        assert len(names) == len(set(names)), "entrées dupliquées dans l'IPA"
        for required in (
            "Payload/Cadence.app/Metadata.appintents/extract.actionsdata",
            "Payload/Cadence.app/Metadata.appintents/version.json",
            "Payload/Cadence.app/PlugIns/CadenceWidget.appex"
            "/Metadata.appintents/extract.actionsdata",
            "Payload/Cadence.app/PlugIns/CadenceWidget.appex"
            "/Metadata.appintents/version.json",
        ):
            assert required in names, f"manquant dans l'IPA : {required}"
            payload = archive.read(required)
            parsed = json.loads(payload.decode("utf-8"))
            if required.endswith("extract.actionsdata"):
                actions = sorted(parsed["actions"].keys())
                print(f"  {required}\n    actions : {', '.join(actions)}")
                phrases = sum(
                    len(s["phraseTemplates"])
                    for s in parsed.get("autoShortcuts", [])
                )
                print(f"    phrases Siri : {phrases}")
            else:
                print(f"  {required} : {parsed}")


def main() -> int:
    ipa_path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        ROOT, "xtool", "Cadence.ipa"
    )
    metadata_dirs = write_metadata()
    print(f"Métadonnées écrites dans {METADATA_DIR}")
    if not os.path.exists(ipa_path):
        print(f"IPA introuvable, injection sautée : {ipa_path}")
        return 1
    inject(ipa_path, metadata_dirs)
    print(f"Injecté et vérifié dans {ipa_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
