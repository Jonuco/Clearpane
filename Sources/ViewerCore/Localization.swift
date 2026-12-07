import Foundation

public enum AppLanguage: String, CaseIterable, Sendable {
    case en
    case de
    case fr
    case es
    case pl
    case lt
    case nl
    case ua

    public var code: String {
        switch self {
        case .en: return "EN"
        case .de: return "DE"
        case .fr: return "FR"
        case .es: return "ES"
        case .pl: return "PL"
        case .lt: return "LT"
        case .nl: return "NL"
        case .ua: return "UA"
        }
    }

    public var nativeName: String {
        switch self {
        case .en: return "English"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .es: return "Español"
        case .pl: return "Polski"
        case .lt: return "Lietuvių"
        case .nl: return "Nederlands"
        case .ua: return "Українська"
        }
    }

    public var displayName: String {
        "\(nativeName) (\(code))"
    }

    /// Resolves the best matching supported language from an ordered list of BCP-47 language identifiers.
    /// Falls back to `.en` when no supported language matches.
    public static func resolve(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        for identifier in preferredLanguages {
            if let matched = fromIdentifier(identifier) {
                return matched
            }
        }
        return .en
    }

    public static func fromStoredCode(_ raw: String?) -> AppLanguage? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.isEmpty || trimmed == "system" { return nil }
        if trimmed == "uk" { return .ua }
        return AppLanguage(rawValue: trimmed)
    }

    private static func fromIdentifier(_ identifier: String) -> AppLanguage? {
        let normalized = identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }
        let primary = normalized.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? normalized
        switch primary {
        case "en": return .en
        case "de": return .de
        case "fr": return .fr
        case "es": return .es
        case "pl": return .pl
        case "lt": return .lt
        case "nl": return .nl
        case "uk", "ua": return .ua
        default: return nil
        }
    }
}

public enum L10n {
    public static let defaultsKey = "appLanguage"

    public static var currentLanguage: AppLanguage {
        if let stored = AppLanguage.fromStoredCode(UserDefaults.standard.string(forKey: defaultsKey)) {
            return stored
        }
        return AppLanguage.resolve()
    }

    public enum Key: String, CaseIterable, Sendable {
        // Menu
        case menuAbout
        case menuSettings
        case menuQuit
        case menuFile
        case menuOpenPhoto
        case menuRevealInFinder
        case menuCloseWindow
        case menuEdit
        case menuCopyImage
        case menuView
        case menuZoomIn
        case menuZoomOut
        case menuFitToWindow
        case menuActualSize
        case menuDefaultZoom
        case menuToggleInfoOverlay
        case menuToggleFade
        case menuToggleFullScreen

        // Settings
        case settingsTitle
        case settingsTabGeneral
        case settingsTabOverlay
        case settingsLanguageLabel
        case settingsLanguageSystemFormat
        case settingsLanguageHint
        case settingsPreloadLabel
        case settingsPreloadHint
        case settingsDefaultZoomLabel
        case settingsDefaultZoomHint
        case settingsTransitionLabel
        case settingsTransitionHint
        case transitionNone
        case transitionFade
        case transitionSlideHorizontal
        case transitionSlideVertical
        case settingsAutoHideToolbarLabel
        case settingsAutoHideToolbarHint
        case settingsHDRDisplayLabel
        case settingsHDRDisplayHint
        case settingsOverlayHint
        case settingsOverlayLine1Label
        case settingsOverlayLine2Label
        case settingsOverlayLine3Label
        case settingsOverlayPreviewLabel

        // Overlay Fields
        case overlayFieldNone
        case overlayFieldFileName
        case overlayFieldDimensions
        case overlayFieldFileSize
        case overlayFieldDateTaken
        case overlayFieldCamera
        case overlayFieldLens
        case overlayFieldExposure
        case overlayFieldShutterSpeed
        case overlayFieldAperture
        case overlayFieldISO
        case overlayFieldFocalLength

        // Toolbar & Status
        case statusNoPhotoSelected
        case toolbarOpenPhotoTooltip
        case toolbarRevealInFinderTooltip
        case toolbarPreviousPhotoTooltip
        case toolbarNextPhotoTooltip
        case toolbarInfoOverlayTooltip
        case toolbarFullScreenTooltip
        case toolbarSettingsTooltip
        case openPanelMessage
        case statusReadingFolder
        case statusCannotOpenFolder
        case statusLoadingFileFormat
        case statusCannotDecodeFileFormat
        case statusDetailLoadingSuffixFormat
        case statusPhotoChangedDetailError
        case statusCannotLoadDetailFormat
        case statusCopiedToClipboard

        // Canvas
        case canvasEmptyMessage
        case canvasAccessibilityLabel
        case canvasTooltip

        // Zoom Controls & Minimap
        case zoomOutTooltip
        case zoomInTooltip
        case zoomFitButton
        case zoomFitTooltip
        case minimapTooltip

        // ViewerCore Errors
        case errorUnsupportedFormat
        case errorFileMissing
        case errorFileEmptyOrTooLarge
        case errorCannotCreateBitmap
        case errorCannotAllocateDisplayBitmap
        case errorCannotResizeImage
    }

    public static func string(_ key: Key, language: AppLanguage = currentLanguage) -> String {
        if let value = translations[language]?[key] {
            return value
        }
        return translations[.en]![key]!
    }

    public static func format(_ key: Key, language: AppLanguage = currentLanguage, _ args: CVarArg...) -> String {
        let template = string(key, language: language)
        return String(format: template, arguments: args)
    }

    public static func preloadPhotosCount(_ count: Int, language: AppLanguage = currentLanguage) -> String {
        if count == 0 {
            switch language {
            case .en: return "Off (0)"
            case .de: return "Aus (0)"
            case .fr: return "Désactivé (0)"
            case .es: return "Desactivado (0)"
            case .pl: return "Wyłączone (0)"
            case .lt: return "Išjungta (0)"
            case .nl: return "Uit (0)"
            case .ua: return "Вимкнено (0)"
            }
        }
        switch language {
        case .en:
            return count == 1 ? "1 photo" : "\(count) photos"
        case .de:
            return count == 1 ? "1 Foto" : "\(count) Fotos"
        case .fr:
            return count == 1 ? "1 photo" : "\(count) photos"
        case .es:
            return count == 1 ? "1 foto" : "\(count) fotos"
        case .pl:
            let mod10 = count % 10
            let mod100 = count % 100
            if count == 1 { return "1 zdjęcie" }
            if (2...4).contains(mod10) && !(12...14).contains(mod100) { return "\(count) zdjęcia" }
            return "\(count) zdjęć"
        case .lt:
            let mod10 = count % 10
            let mod100 = count % 100
            if mod10 == 1 && mod100 != 11 { return "\(count) nuotrauka" }
            if (2...9).contains(mod10) && !(12...19).contains(mod100) { return "\(count) nuotraukos" }
            return "\(count) nuotraukų"
        case .nl:
            return count == 1 ? "1 foto" : "\(count) foto's"
        case .ua:
            return "\(count) фото"
        }
    }

    public static func translationTable(for language: AppLanguage) -> [Key: String]? {
        translations[language]
    }

    private static let translations: [AppLanguage: [Key: String]] = [
        .en: [
            .menuAbout: "About Clearpane",
            .menuSettings: "Settings…",
            .menuQuit: "Quit Clearpane",
            .menuFile: "File",
            .menuOpenPhoto: "Open Photo…",
            .menuRevealInFinder: "Reveal in Finder",
            .menuCloseWindow: "Close Window",
            .menuEdit: "Edit",
            .menuCopyImage: "Copy Image",
            .menuView: "View",
            .menuZoomIn: "Zoom In",
            .menuZoomOut: "Zoom Out",
            .menuFitToWindow: "Fit to Window",
            .menuActualSize: "Actual Size (100%)",
            .menuDefaultZoom: "Default Zoom",
            .menuToggleInfoOverlay: "Info Overlay",
            .menuToggleFade: "Toggle Fade",
            .menuToggleFullScreen: "Toggle Full Screen",

            .settingsTitle: "Settings",
            .settingsTabGeneral: "General",
            .settingsTabOverlay: "Info Overlay",
            .settingsLanguageLabel: "Language:",
            .settingsLanguageSystemFormat: "System (%@)",
            .settingsLanguageHint: "Choose the interface language, or follow your macOS system language.",
            .settingsPreloadLabel: "Preload photos ahead:",
            .settingsPreloadHint: "Preloads upcoming photos in the folder for faster switching (0–10).",
            .settingsDefaultZoomLabel: "Default zoom level:",
            .settingsDefaultZoomHint: "Target zoom used when clicking a photo to inspect detail.",
            .settingsTransitionLabel: "Photo transition:",
            .settingsTransitionHint: "Animation effect used when switching between photos in a folder.",
            .transitionNone: "None",
            .transitionFade: "Fade",
            .transitionSlideHorizontal: "Slide Left / Right",
            .transitionSlideVertical: "Slide Up / Down",
            .settingsAutoHideToolbarLabel: "Auto-hide toolbar in full screen",
            .settingsAutoHideToolbarHint: "In full screen, reveals the bottom toolbar on mouse movement and hides it automatically.",
            .settingsHDRDisplayLabel: "Display HDR photos in extended dynamic range",
            .settingsHDRDisplayHint: "Uses full brightness on HDR displays. When disabled, HDR photos are tone-mapped to SDR.",
            .settingsOverlayHint: "Choose up to 3 items to display in the top-left corner (toggle with I).",
            .settingsOverlayLine1Label: "Line 1:",
            .settingsOverlayLine2Label: "Line 2:",
            .settingsOverlayLine3Label: "Line 3:",
            .settingsOverlayPreviewLabel: "Preview:",

            .overlayFieldNone: "None (Hidden)",
            .overlayFieldFileName: "File Name",
            .overlayFieldDimensions: "Image Dimensions",
            .overlayFieldFileSize: "File Size",
            .overlayFieldDateTaken: "Date Taken",
            .overlayFieldCamera: "Camera Model",
            .overlayFieldLens: "Lens Model",
            .overlayFieldExposure: "Exposure Summary",
            .overlayFieldShutterSpeed: "Shutter Speed",
            .overlayFieldAperture: "Aperture",
            .overlayFieldISO: "ISO Sensitivity",
            .overlayFieldFocalLength: "Focal Length",

            .statusNoPhotoSelected: "No photo selected",
            .toolbarOpenPhotoTooltip: "Open photo (⌘O)",
            .toolbarRevealInFinderTooltip: "Reveal in Finder (⇧⌘R)",
            .toolbarPreviousPhotoTooltip: "Previous photo (←)",
            .toolbarNextPhotoTooltip: "Next photo (→)",
            .toolbarInfoOverlayTooltip: "Toggle info overlay (I)",
            .toolbarFullScreenTooltip: "Full screen (⌃⌘F / double click)",
            .toolbarSettingsTooltip: "Settings (⌘,)",
            .openPanelMessage: "Choose a photo. All supported photos in its folder will be available.",
            .statusReadingFolder: "Reading folder…",
            .statusCannotOpenFolder: "Cannot open folder",
            .statusLoadingFileFormat: "Loading %@…",
            .statusCannotDecodeFileFormat: "Cannot decode %@",
            .statusDetailLoadingSuffixFormat: "%d%% — loading detail…",
            .statusPhotoChangedDetailError: "Photo changed — reopen it to inspect detail",
            .statusCannotLoadDetailFormat: "Cannot load detail: %@",
            .statusCopiedToClipboard: "Copied image to clipboard",

            .canvasEmptyMessage: "Open a photo to explore its folder\nJPEG · PNG · WebP · AVIF",
            .canvasAccessibilityLabel: "Photo viewer",
            .canvasTooltip: "Click: 100% / fit · Drag when zoomed: pan · Esc: fit · Double click: full screen",

            .zoomOutTooltip: "Zoom Out (⌘-)",
            .zoomInTooltip: "Zoom In (⌘+)",
            .zoomFitButton: "Fit",
            .zoomFitTooltip: "Fit to Window (⌘0 / Esc)",
            .minimapTooltip: "Drag to pan zoomed image",

            .errorUnsupportedFormat: "Unsupported format. Choose JPEG, PNG, WebP, AVIF, BMP, or TGA.",
            .errorFileMissing: "The selected file no longer exists.",
            .errorFileEmptyOrTooLarge: "File is empty or exceeds 128 MiB.",
            .errorCannotCreateBitmap: "Cannot create the image bitmap.",
            .errorCannotAllocateDisplayBitmap: "Cannot allocate the display bitmap.",
            .errorCannotResizeImage: "Cannot resize the image."
        ],
        .de: [
            .menuAbout: "Über Clearpane",
            .menuSettings: "Einstellungen…",
            .menuQuit: "Clearpane beenden",
            .menuFile: "Ablage",
            .menuOpenPhoto: "Foto öffnen…",
            .menuRevealInFinder: "Im Finder zeigen",
            .menuCloseWindow: "Fenster schließen",
            .menuEdit: "Bearbeiten",
            .menuCopyImage: "Bild kopieren",
            .menuView: "Darstellung",
            .menuZoomIn: "Vergrößern",
            .menuZoomOut: "Verkleinern",
            .menuFitToWindow: "An Fenster anpassen",
            .menuActualSize: "Originalgröße (100%)",
            .menuDefaultZoom: "Standardzoom",
            .menuToggleInfoOverlay: "Info-Einblendung",
            .menuToggleFade: "Überblendung umschalten",
            .menuToggleFullScreen: "Vollbild umschalten",

            .settingsTitle: "Einstellungen",
            .settingsTabGeneral: "Allgemein",
            .settingsTabOverlay: "Info-Einblendung",
            .settingsLanguageLabel: "Sprache:",
            .settingsLanguageSystemFormat: "Systemstandard (%@)",
            .settingsLanguageHint: "Wählen Sie die Oberflächensprache oder folgen Sie der macOS-Systemsprache.",
            .settingsPreloadLabel: "Fotos vorab laden:",
            .settingsPreloadHint: "Lädt kommende Fotos im Ordner vorab für schnelleres Wechseln (0–10).",
            .settingsDefaultZoomLabel: "Standard-Zoomstufe:",
            .settingsDefaultZoomHint: "Zielzoom beim Klicken auf ein Foto zur Detailansicht.",
            .settingsTransitionLabel: "Fotoübergang:",
            .settingsTransitionHint: "Animationseffekt beim Wechseln zwischen Fotos im Ordner.",
            .transitionNone: "Keine",
            .transitionFade: "Überblendung",
            .transitionSlideHorizontal: "Seitlich schieben",
            .transitionSlideVertical: "Vertikal schieben",
            .settingsAutoHideToolbarLabel: "Symbolleiste im Vollbild ausblenden",
            .settingsAutoHideToolbarHint: "Zeigt die untere Leiste im Vollbild bei Mausbewegung und blendet sie automatisch aus.",
            .settingsHDRDisplayLabel: "HDR-Fotos im erweiterten Dynamikumfang anzeigen",
            .settingsHDRDisplayHint: "Nutzt die volle Helligkeit auf HDR-Displays. Deaktiviert erfolgt Tone-Mapping auf SDR.",
            .settingsOverlayHint: "Wählen Sie bis zu 3 Angaben für die Ecke oben links (umschalten mit I).",
            .settingsOverlayLine1Label: "Zeile 1:",
            .settingsOverlayLine2Label: "Zeile 2:",
            .settingsOverlayLine3Label: "Zeile 3:",
            .settingsOverlayPreviewLabel: "Vorschau:",

            .overlayFieldNone: "Keine (Ausgeblendet)",
            .overlayFieldFileName: "Dateiname",
            .overlayFieldDimensions: "Bildabmessungen",
            .overlayFieldFileSize: "Dateigröße",
            .overlayFieldDateTaken: "Aufnahmedatum",
            .overlayFieldCamera: "Kameramodell",
            .overlayFieldLens: "Objektivmodell",
            .overlayFieldExposure: "Belichtungsdaten",
            .overlayFieldShutterSpeed: "Verschlusszeit",
            .overlayFieldAperture: "Blende",
            .overlayFieldISO: "ISO-Empfindlichkeit",
            .overlayFieldFocalLength: "Brennweite",

            .statusNoPhotoSelected: "Kein Foto ausgewählt",
            .toolbarOpenPhotoTooltip: "Foto öffnen (⌘O)",
            .toolbarRevealInFinderTooltip: "Im Finder zeigen (⇧⌘R)",
            .toolbarPreviousPhotoTooltip: "Vorheriges Foto (←)",
            .toolbarNextPhotoTooltip: "Nächstes Foto (→)",
            .toolbarInfoOverlayTooltip: "Info-Einblendung umschalten (I)",
            .toolbarFullScreenTooltip: "Vollbild (⌃⌘F / Doppelklick)",
            .toolbarSettingsTooltip: "Einstellungen (⌘,)",
            .openPanelMessage: "Wählen Sie ein Foto aus. Alle unterstützten Fotos im Ordner werden verfügbar.",
            .statusReadingFolder: "Ordner wird gelesen…",
            .statusCannotOpenFolder: "Ordner kann nicht geöffnet werden",
            .statusLoadingFileFormat: "%@ wird geladen…",
            .statusCannotDecodeFileFormat: "%@ kann nicht dekodiert werden",
            .statusDetailLoadingSuffixFormat: "%d%% — Detail wird geladen…",
            .statusPhotoChangedDetailError: "Foto geändert — zur Detailansicht erneut öffnen",
            .statusCannotLoadDetailFormat: "Detail kann nicht geladen werden: %@",
            .statusCopiedToClipboard: "Bild in die Zwischenablage kopiert",

            .canvasEmptyMessage: "Öffnen Sie ein Foto, um den Ordner zu erkunden\nJPEG · PNG · WebP · AVIF",
            .canvasAccessibilityLabel: "Fotobetrachter",
            .canvasTooltip: "Klick: 100% / Anpassen · Ziehen im Zoom: Schwenken · Esc: Anpassen · Doppelklick: Vollbild",

            .zoomOutTooltip: "Verkleinern (⌘-)",
            .zoomInTooltip: "Vergrößern (⌘+)",
            .zoomFitButton: "Anpassen",
            .zoomFitTooltip: "An Fenster anpassen (⌘0 / Esc)",
            .minimapTooltip: "Ziehen zum Schwenken des gezoomten Bildes",

            .errorUnsupportedFormat: "Nicht unterstütztes Format. Wählen Sie JPEG, PNG, WebP, AVIF, BMP oder TGA.",
            .errorFileMissing: "Die ausgewählte Datei existiert nicht mehr.",
            .errorFileEmptyOrTooLarge: "Datei ist leer oder überschreitet 128 MiB.",
            .errorCannotCreateBitmap: "Bild-Bitmap kann nicht erstellt werden.",
            .errorCannotAllocateDisplayBitmap: "Anzeige-Bitmap kann nicht zugewiesen werden.",
            .errorCannotResizeImage: "Bildgröße kann nicht geändert werden."
        ],
        .fr: [
            .menuAbout: "À propos de Clearpane",
            .menuSettings: "Réglages…",
            .menuQuit: "Quitter Clearpane",
            .menuFile: "Fichier",
            .menuOpenPhoto: "Ouvrir une photo…",
            .menuRevealInFinder: "Afficher dans le Finder",
            .menuCloseWindow: "Fermer la fenêtre",
            .menuEdit: "Édition",
            .menuCopyImage: "Copier l’image",
            .menuView: "Présentation",
            .menuZoomIn: "Zoom avant",
            .menuZoomOut: "Zoom arrière",
            .menuFitToWindow: "Adapter à la fenêtre",
            .menuActualSize: "Taille réelle (100%)",
            .menuDefaultZoom: "Zoom par défaut",
            .menuToggleInfoOverlay: "Incrustation d’infos",
            .menuToggleFade: "Activer/désactiver le fondu",
            .menuToggleFullScreen: "Basculer en plein écran",

            .settingsTitle: "Réglages",
            .settingsTabGeneral: "Général",
            .settingsTabOverlay: "Incrustation",
            .settingsLanguageLabel: "Langue :",
            .settingsLanguageSystemFormat: "Système (%@)",
            .settingsLanguageHint: "Choisissez la langue de l’interface ou suivez la langue système de macOS.",
            .settingsPreloadLabel: "Précharger les photos :",
            .settingsPreloadHint: "Précharge les photos suivantes du dossier pour une navigation plus rapide (0–10).",
            .settingsDefaultZoomLabel: "Zoom par défaut :",
            .settingsDefaultZoomHint: "Niveau de zoom utilisé en cliquant sur une photo pour inspecter les détails.",
            .settingsTransitionLabel: "Transition photo :",
            .settingsTransitionHint: "Effet d’animation utilisé lors du changement de photo dans un dossier.",
            .transitionNone: "Aucune",
            .transitionFade: "Fondu",
            .transitionSlideHorizontal: "Glisser horizontalement",
            .transitionSlideVertical: "Glisser verticalement",
            .settingsAutoHideToolbarLabel: "Masquer la barre en plein écran",
            .settingsAutoHideToolbarHint: "En plein écran, affiche la barre inférieure au mouvement de la souris et la masque automatiquement.",
            .settingsHDRDisplayLabel: "Afficher les photos HDR en plage dynamique étendue",
            .settingsHDRDisplayHint: "Exploite toute la luminosité des écrans HDR. Désactivé, les photos HDR sont converties en SDR.",
            .settingsOverlayHint: "Choisissez jusqu’à 3 éléments à afficher en haut à gauche (touche I).",
            .settingsOverlayLine1Label: "Ligne 1 :",
            .settingsOverlayLine2Label: "Ligne 2 :",
            .settingsOverlayLine3Label: "Ligne 3 :",
            .settingsOverlayPreviewLabel: "Aperçu :",

            .overlayFieldNone: "Aucun (Masqué)",
            .overlayFieldFileName: "Nom du fichier",
            .overlayFieldDimensions: "Dimensions de l’image",
            .overlayFieldFileSize: "Taille du fichier",
            .overlayFieldDateTaken: "Date de prise",
            .overlayFieldCamera: "Modèle d’appareil",
            .overlayFieldLens: "Modèle d’objectif",
            .overlayFieldExposure: "Résumé d’exposition",
            .overlayFieldShutterSpeed: "Vitesse d’obturation",
            .overlayFieldAperture: "Ouverture",
            .overlayFieldISO: "Sensibilité ISO",
            .overlayFieldFocalLength: "Focale",

            .statusNoPhotoSelected: "Aucune photo sélectionnée",
            .toolbarOpenPhotoTooltip: "Ouvrir une photo (⌘O)",
            .toolbarRevealInFinderTooltip: "Afficher dans le Finder (⇧⌘R)",
            .toolbarPreviousPhotoTooltip: "Photo précédente (←)",
            .toolbarNextPhotoTooltip: "Photo suivante (→)",
            .toolbarInfoOverlayTooltip: "Afficher/masquer les infos (I)",
            .toolbarFullScreenTooltip: "Plein écran (⌃⌘F / double-clic)",
            .toolbarSettingsTooltip: "Réglages (⌘,)",
            .openPanelMessage: "Choisissez une photo. Toutes les photos compatibles du dossier seront disponibles.",
            .statusReadingFolder: "Lecture du dossier…",
            .statusCannotOpenFolder: "Impossible d’ouvrir le dossier",
            .statusLoadingFileFormat: "Chargement de %@…",
            .statusCannotDecodeFileFormat: "Impossible de décoder %@",
            .statusDetailLoadingSuffixFormat: "%d%% — chargement des détails…",
            .statusPhotoChangedDetailError: "La photo a changé — rouvrez-la pour inspecter les détails",
            .statusCannotLoadDetailFormat: "Impossible de charger les détails : %@",
            .statusCopiedToClipboard: "Image copiée dans le presse-papiers",

            .canvasEmptyMessage: "Ouvrez une photo pour explorer son dossier\nJPEG · PNG · WebP · AVIF",
            .canvasAccessibilityLabel: "Visionneuse de photos",
            .canvasTooltip: "Clic : 100% / ajuster · Glisser si zoomé : déplacer · Échap : ajuster · Double-clic : plein écran",

            .zoomOutTooltip: "Zoom arrière (⌘-)",
            .zoomInTooltip: "Zoom avant (⌘+)",
            .zoomFitButton: "Ajuster",
            .zoomFitTooltip: "Adapter à la fenêtre (⌘0 / Échap)",
            .minimapTooltip: "Glisser pour déplacer l’image zoomée",

            .errorUnsupportedFormat: "Format non pris en charge. Choisissez JPEG, PNG, WebP, AVIF, BMP ou TGA.",
            .errorFileMissing: "Le fichier sélectionné n’existe plus.",
            .errorFileEmptyOrTooLarge: "Le fichier est vide ou dépasse 128 Mio.",
            .errorCannotCreateBitmap: "Impossible de créer le bitmap de l’image.",
            .errorCannotAllocateDisplayBitmap: "Impossible d’allouer le bitmap d’affichage.",
            .errorCannotResizeImage: "Impossible de redimensionner l’image."
        ],
        .es: [
            .menuAbout: "Acerca de Clearpane",
            .menuSettings: "Ajustes…",
            .menuQuit: "Salir de Clearpane",
            .menuFile: "Archivo",
            .menuOpenPhoto: "Abrir foto…",
            .menuRevealInFinder: "Mostrar en el Finder",
            .menuCloseWindow: "Cerrar ventana",
            .menuEdit: "Edición",
            .menuCopyImage: "Copiar imagen",
            .menuView: "Visualización",
            .menuZoomIn: "Acercar",
            .menuZoomOut: "Alejar",
            .menuFitToWindow: "Ajustar a la ventana",
            .menuActualSize: "Tamaño real (100%)",
            .menuDefaultZoom: "Zoom predeterminado",
            .menuToggleInfoOverlay: "Superposición de info",
            .menuToggleFade: "Alternar fundido",
            .menuToggleFullScreen: "Pantalla completa",

            .settingsTitle: "Ajustes",
            .settingsTabGeneral: "Ajustes generales",
            .settingsTabOverlay: "Superposición",
            .settingsLanguageLabel: "Idioma:",
            .settingsLanguageSystemFormat: "Sistema (%@)",
            .settingsLanguageHint: "Elige el idioma de la interfaz o sigue el idioma del sistema macOS.",
            .settingsPreloadLabel: "Precargar fotos:",
            .settingsPreloadHint: "Precarga las siguientes fotos de la carpeta para cambiar más rápido (0–10).",
            .settingsDefaultZoomLabel: "Nivel de zoom:",
            .settingsDefaultZoomHint: "Zoom aplicado al hacer clic en una foto para inspeccionar detalles.",
            .settingsTransitionLabel: "Transición de foto:",
            .settingsTransitionHint: "Efecto de animación al cambiar entre fotos de una carpeta.",
            .transitionNone: "Ninguna",
            .transitionFade: "Fundido",
            .transitionSlideHorizontal: "Deslizar horizontalmente",
            .transitionSlideVertical: "Deslizar verticalmente",
            .settingsAutoHideToolbarLabel: "Ocultar barra en pantalla completa",
            .settingsAutoHideToolbarHint: "En pantalla completa, muestra la barra inferior al mover el ratón y la oculta automáticamente.",
            .settingsHDRDisplayLabel: "Mostrar fotos HDR en rango dinámico extendido",
            .settingsHDRDisplayHint: "Aprovecha el brillo completo en pantallas HDR. Si se desactiva, se aplica mapeo de tonos a SDR.",
            .settingsOverlayHint: "Elige hasta 3 datos para mostrar arriba a la izquierda (alternar con I).",
            .settingsOverlayLine1Label: "Línea 1:",
            .settingsOverlayLine2Label: "Línea 2:",
            .settingsOverlayLine3Label: "Línea 3:",
            .settingsOverlayPreviewLabel: "Vista previa:",

            .overlayFieldNone: "Ninguno (Oculto)",
            .overlayFieldFileName: "Nombre de archivo",
            .overlayFieldDimensions: "Dimensiones",
            .overlayFieldFileSize: "Tamaño de archivo",
            .overlayFieldDateTaken: "Fecha de captura",
            .overlayFieldCamera: "Modelo de cámara",
            .overlayFieldLens: "Modelo de objetivo",
            .overlayFieldExposure: "Resumen de exposición",
            .overlayFieldShutterSpeed: "Velocidad de obturación",
            .overlayFieldAperture: "Apertura",
            .overlayFieldISO: "Sensibilidad ISO",
            .overlayFieldFocalLength: "Distancia focal",

            .statusNoPhotoSelected: "Ninguna foto seleccionada",
            .toolbarOpenPhotoTooltip: "Abrir foto (⌘O)",
            .toolbarRevealInFinderTooltip: "Mostrar en el Finder (⇧⌘R)",
            .toolbarPreviousPhotoTooltip: "Foto anterior (←)",
            .toolbarNextPhotoTooltip: "Foto siguiente (→)",
            .toolbarInfoOverlayTooltip: "Alternar información (I)",
            .toolbarFullScreenTooltip: "Pantalla completa (⌃⌘F / doble clic)",
            .toolbarSettingsTooltip: "Ajustes (⌘,)",
            .openPanelMessage: "Elige una foto. Todas las fotos compatibles de su carpeta estarán disponibles.",
            .statusReadingFolder: "Leyendo carpeta…",
            .statusCannotOpenFolder: "No se puede abrir la carpeta",
            .statusLoadingFileFormat: "Cargando %@…",
            .statusCannotDecodeFileFormat: "No se puede decodificar %@",
            .statusDetailLoadingSuffixFormat: "%d%% — cargando detalle…",
            .statusPhotoChangedDetailError: "La foto cambió — ábrela de nuevo para ver el detalle",
            .statusCannotLoadDetailFormat: "No se puede cargar el detalle: %@",
            .statusCopiedToClipboard: "Imagen copiada al portapapeles",

            .canvasEmptyMessage: "Abre una foto para explorar su carpeta\nJPEG · PNG · WebP · AVIF",
            .canvasAccessibilityLabel: "Visor de fotos",
            .canvasTooltip: "Clic: 100% / ajustar · Arrastrar con zoom: mover · Esc: ajustar · Doble clic: pantalla completa",

            .zoomOutTooltip: "Alejar (⌘-)",
            .zoomInTooltip: "Acercar (⌘+)",
            .zoomFitButton: "Ajustar",
            .zoomFitTooltip: "Ajustar a la ventana (⌘0 / Esc)",
            .minimapTooltip: "Arrastra para mover la imagen ampliada",

            .errorUnsupportedFormat: "Formato no compatible. Elige JPEG, PNG, WebP, AVIF, BMP o TGA.",
            .errorFileMissing: "El archivo seleccionado ya no existe.",
            .errorFileEmptyOrTooLarge: "El archivo está vacío o supera los 128 MiB.",
            .errorCannotCreateBitmap: "No se puede crear el mapa de bits de la imagen.",
            .errorCannotAllocateDisplayBitmap: "No se puede asignar el mapa de bits de visualización.",
            .errorCannotResizeImage: "No se puede cambiar el tamaño de la imagen."
        ],
        .pl: [
            .menuAbout: "O programie Clearpane",
            .menuSettings: "Ustawienia…",
            .menuQuit: "Zakończ Clearpane",
            .menuFile: "Plik",
            .menuOpenPhoto: "Otwórz zdjęcie…",
            .menuRevealInFinder: "Pokaż w Finderze",
            .menuCloseWindow: "Zamknij okno",
            .menuEdit: "Edycja",
            .menuCopyImage: "Kopiuj obraz",
            .menuView: "Widok",
            .menuZoomIn: "Powiększ",
            .menuZoomOut: "Pomniejsz",
            .menuFitToWindow: "Dopasuj do okna",
            .menuActualSize: "Rzeczywisty rozmiar (100%)",
            .menuDefaultZoom: "Domyślne powiększenie",
            .menuToggleInfoOverlay: "Nakładka informacji",
            .menuToggleFade: "Przełącz przenikanie",
            .menuToggleFullScreen: "Pełny ekran",

            .settingsTitle: "Ustawienia",
            .settingsTabGeneral: "Ogólne",
            .settingsTabOverlay: "Nakładka info",
            .settingsLanguageLabel: "Język:",
            .settingsLanguageSystemFormat: "Systemowy (%@)",
            .settingsLanguageHint: "Wybierz język interfejsu lub użyj języka systemu macOS.",
            .settingsPreloadLabel: "Wstępne ładowanie zdjęć:",
            .settingsPreloadHint: "Wstępnie ładuje kolejne zdjęcia w folderze dla szybszego przełączania (0–10).",
            .settingsDefaultZoomLabel: "Domyślne powiększenie:",
            .settingsDefaultZoomHint: "Docelowe powiększenie po kliknięciu zdjęcia w celu sprawdzenia szczegółów.",
            .settingsTransitionLabel: "Przejście zdjęć:",
            .settingsTransitionHint: "Efekt animacji używany przy przełączaniu zdjęć w folderze.",
            .transitionNone: "Brak",
            .transitionFade: "Przenikanie",
            .transitionSlideHorizontal: "Przesunięcie poziome",
            .transitionSlideVertical: "Przesunięcie pionowe",
            .settingsAutoHideToolbarLabel: "Ukrywaj pasek na pełnym ekranie",
            .settingsAutoHideToolbarHint: "Na pełnym ekranie pokazuje dolny pasek po ruchu myszą i ukrywa go automatycznie.",
            .settingsHDRDisplayLabel: "Wyświetlaj zdjęcia HDR w rozszerzonym zakresie dynamicznym",
            .settingsHDRDisplayHint: "Wykorzystuje pełną jasność ekranów HDR. Po wyłączeniu zdjęcia HDR są mapowane do SDR.",
            .settingsOverlayHint: "Wybierz maksymalnie 3 pozycje w lewym górnym rogu (przełącz klawiszem I).",
            .settingsOverlayLine1Label: "Wiersz 1:",
            .settingsOverlayLine2Label: "Wiersz 2:",
            .settingsOverlayLine3Label: "Wiersz 3:",
            .settingsOverlayPreviewLabel: "Podgląd:",

            .overlayFieldNone: "Brak (Ukryte)",
            .overlayFieldFileName: "Nazwa pliku",
            .overlayFieldDimensions: "Wymiary obrazu",
            .overlayFieldFileSize: "Rozmiar pliku",
            .overlayFieldDateTaken: "Data wykonania",
            .overlayFieldCamera: "Model aparatu",
            .overlayFieldLens: "Model obiektywu",
            .overlayFieldExposure: "Parametry ekspozycji",
            .overlayFieldShutterSpeed: "Czas otwarcia migawki",
            .overlayFieldAperture: "Przysłona",
            .overlayFieldISO: "Czułość ISO",
            .overlayFieldFocalLength: "Ogniskowa",

            .statusNoPhotoSelected: "Nie wybrano zdjęcia",
            .toolbarOpenPhotoTooltip: "Otwórz zdjęcie (⌘O)",
            .toolbarRevealInFinderTooltip: "Pokaż w Finderze (⇧⌘R)",
            .toolbarPreviousPhotoTooltip: "Poprzednie zdjęcie (←)",
            .toolbarNextPhotoTooltip: "Następne zdjęcie (→)",
            .toolbarInfoOverlayTooltip: "Przełącz nakładkę informacji (I)",
            .toolbarFullScreenTooltip: "Pełny ekran (⌃⌘F / podwójne kliknięcie)",
            .toolbarSettingsTooltip: "Ustawienia (⌘,)",
            .openPanelMessage: "Wybierz zdjęcie. Wszystkie obsługiwane zdjęcia w folderze będą dostępne.",
            .statusReadingFolder: "Wczytywanie folderu…",
            .statusCannotOpenFolder: "Nie można otworzyć folderu",
            .statusLoadingFileFormat: "Wczytywanie %@…",
            .statusCannotDecodeFileFormat: "Nie można zdekodować %@",
            .statusDetailLoadingSuffixFormat: "%d%% — ładowanie szczegółów…",
            .statusPhotoChangedDetailError: "Zdjęcie uległo zmianie — otwórz je ponownie, aby zobaczyć szczegóły",
            .statusCannotLoadDetailFormat: "Nie można wczytać szczegółów: %@",
            .statusCopiedToClipboard: "Skopiowano obraz do schowka",

            .canvasEmptyMessage: "Otwórz zdjęcie, aby przeglądać jego folder\nJPEG · PNG · WebP · AVIF",
            .canvasAccessibilityLabel: "Przeglądarka zdjęć",
            .canvasTooltip: "Klik: 100% / dopasuj · Przeciągnij w powiększeniu: przesuń · Esc: dopasuj · Podwójne kliknięcie: pełny ekran",

            .zoomOutTooltip: "Pomniejsz (⌘-)",
            .zoomInTooltip: "Powiększ (⌘+)",
            .zoomFitButton: "Dopasuj",
            .zoomFitTooltip: "Dopasuj do okna (⌘0 / Esc)",
            .minimapTooltip: "Przeciągnij, aby przesunąć powiększony obraz",

            .errorUnsupportedFormat: "Nieobsługiwany format. Wybierz JPEG, PNG, WebP, AVIF, BMP lub TGA.",
            .errorFileMissing: "Wybrany plik już nie istnieje.",
            .errorFileEmptyOrTooLarge: "Plik jest pusty lub przekracza 128 MiB.",
            .errorCannotCreateBitmap: "Nie można utworzyć mapy bitowej obrazu.",
            .errorCannotAllocateDisplayBitmap: "Nie można przydzielić mapy bitowej ekranu.",
            .errorCannotResizeImage: "Nie można zmienić rozmiaru obrazu."
        ],
        .lt: [
            .menuAbout: "Apie „Clearpane“",
            .menuSettings: "Nustatymai…",
            .menuQuit: "Išjungti „Clearpane“",
            .menuFile: "Failas",
            .menuOpenPhoto: "Atidaryti nuotrauką…",
            .menuRevealInFinder: "Rodyti „Finder“",
            .menuCloseWindow: "Uždaryti langą",
            .menuEdit: "Redaguoti",
            .menuCopyImage: "Kopijuoti nuotrauką",
            .menuView: "Rodinys",
            .menuZoomIn: "Priartinti",
            .menuZoomOut: "Atitolinti",
            .menuFitToWindow: "Pritaikyti prie lango",
            .menuActualSize: "Tikrasis dydis (100%)",
            .menuDefaultZoom: "Numatytasis priartinimas",
            .menuToggleInfoOverlay: "Informacijos sluoksnis",
            .menuToggleFade: "Perjungti išblukimą",
            .menuToggleFullScreen: "Visas ekranas",

            .settingsTitle: "Nustatymai",
            .settingsTabGeneral: "Bendrieji",
            .settingsTabOverlay: "Info sluoksnis",
            .settingsLanguageLabel: "Kalba:",
            .settingsLanguageSystemFormat: "Sistemos (%@)",
            .settingsLanguageHint: "Pasirinkite sąsajos kalbą arba naudokite „macOS“ sistemos kalbą.",
            .settingsPreloadLabel: "Iš anksto įkelti nuotraukas:",
            .settingsPreloadHint: "Iš anksto įkelia kitas aplanko nuotraukas spartesniam perjungimui (0–10).",
            .settingsDefaultZoomLabel: "Numatytasis priartinimas:",
            .settingsDefaultZoomHint: "Priartinimo lygis, naudojamas paspaudus nuotrauką detalių peržiūrai.",
            .settingsTransitionLabel: "Nuotraukų perėjimas:",
            .settingsTransitionHint: "Animacijos efektas perjungiant aplanko nuotraukas.",
            .transitionNone: "Jokio",
            .transitionFade: "Išblukimas",
            .transitionSlideHorizontal: "Slinkimas kairėn / dešinėn",
            .transitionSlideVertical: "Slinkimas aukštyn / žemyn",
            .settingsAutoHideToolbarLabel: "Slėpti įrankių juostą visame ekrane",
            .settingsAutoHideToolbarHint: "Visame ekrane parodo juostą pajudinus pelę ir automatiškai ją paslepia.",
            .settingsHDRDisplayLabel: "Rodyti HDR nuotraukas išplėstame dinaminiame diapazone",
            .settingsHDRDisplayHint: "Išnaudoja visą HDR ekranų ryškumą. Išjungus, HDR nuotraukos pritaikomos SDR ekranui.",
            .settingsOverlayHint: "Pasirinkite iki 3 laukų viršutiniame kairiajame kampe (įjungti su I).",
            .settingsOverlayLine1Label: "1 eilutė:",
            .settingsOverlayLine2Label: "2 eilutė:",
            .settingsOverlayLine3Label: "3 eilutė:",
            .settingsOverlayPreviewLabel: "Peržiūra:",

            .overlayFieldNone: "Nėra (Paslėpta)",
            .overlayFieldFileName: "Failo pavadinimas",
            .overlayFieldDimensions: "Matmenys",
            .overlayFieldFileSize: "Failo dydis",
            .overlayFieldDateTaken: "Fotografavimo data",
            .overlayFieldCamera: "Fotoaparato modelis",
            .overlayFieldLens: "Objektyvo modelis",
            .overlayFieldExposure: "Ekspozicijos suvestinė",
            .overlayFieldShutterSpeed: "Išlaikymas",
            .overlayFieldAperture: "Diafragma",
            .overlayFieldISO: "ISO jautrumas",
            .overlayFieldFocalLength: "Židinio nuotolis",

            .statusNoPhotoSelected: "Nuotrauka nepasirinkta",
            .toolbarOpenPhotoTooltip: "Atidaryti nuotrauką (⌘O)",
            .toolbarRevealInFinderTooltip: "Rodyti „Finder“ (⇧⌘R)",
            .toolbarPreviousPhotoTooltip: "Ankstesnė nuotrauka (←)",
            .toolbarNextPhotoTooltip: "Kita nuotrauka (→)",
            .toolbarInfoOverlayTooltip: "Perjungti informacijos sluoksnį (I)",
            .toolbarFullScreenTooltip: "Visas ekranas (⌃⌘F / dukart spustelėti)",
            .toolbarSettingsTooltip: "Nustatymai (⌘,)",
            .openPanelMessage: "Pasirinkite nuotrauką. Bus pasiekiamos visos palaikomos aplanko nuotraukos.",
            .statusReadingFolder: "Skaitomas aplankas…",
            .statusCannotOpenFolder: "Nepavyko atidaryti aplanko",
            .statusLoadingFileFormat: "Įkeliama %@…",
            .statusCannotDecodeFileFormat: "Nepavyko iškoduoti %@",
            .statusDetailLoadingSuffixFormat: "%d%% — įkeliamos detalės…",
            .statusPhotoChangedDetailError: "Nuotrauka pasikeitė — atidarykite iš naujo detalių peržiūrai",
            .statusCannotLoadDetailFormat: "Nepavyko įkelti detalių: %@",
            .statusCopiedToClipboard: "Nuotrauka nukopijuota į iškarpinę",

            .canvasEmptyMessage: "Atidarykite nuotrauką, kad naršytumėte jos aplanką\nJPEG · PNG · WebP · AVIF",
            .canvasAccessibilityLabel: "Nuotraukų peržiūros programa",
            .canvasTooltip: "Paspaudimas: 100% / pritaikyti · Vilkimas priartinus: slinkti · Esc: pritaikyti · Dukart spustelėti: visas ekranas",

            .zoomOutTooltip: "Atitolinti (⌘-)",
            .zoomInTooltip: "Priartinti (⌘+)",
            .zoomFitButton: "Pritaikyti",
            .zoomFitTooltip: "Pritaikyti prie lango (⌘0 / Esc)",
            .minimapTooltip: "Vilkite, kad slinktumėte priartintą vaizdą",

            .errorUnsupportedFormat: "Nepalaikomas formatas. Pasirinkite JPEG, PNG, WebP, AVIF, BMP arba TGA.",
            .errorFileMissing: "Pasirinktas failas nebeegzistuoja.",
            .errorFileEmptyOrTooLarge: "Failas tuščias arba viršija 128 MiB.",
            .errorCannotCreateBitmap: "Nepavyko sukurti vaizdo rastrinio žemėlapio.",
            .errorCannotAllocateDisplayBitmap: "Nepavyko skirti atvaizdavimo rastrinio žemėlapio.",
            .errorCannotResizeImage: "Nepavyko pakeisti vaizdo dydžio."
        ],
        .nl: [
            .menuAbout: "Over Clearpane",
            .menuSettings: "Instellingen…",
            .menuQuit: "Stop Clearpane",
            .menuFile: "Archief",
            .menuOpenPhoto: "Open foto…",
            .menuRevealInFinder: "Toon in Finder",
            .menuCloseWindow: "Sluit venster",
            .menuEdit: "Wijzig",
            .menuCopyImage: "Kopieer afbeelding",
            .menuView: "Weergave",
            .menuZoomIn: "Zoom in",
            .menuZoomOut: "Zoom uit",
            .menuFitToWindow: "Pas aan venster aan",
            .menuActualSize: "Werkelijke grootte (100%)",
            .menuDefaultZoom: "Standaardzoom",
            .menuToggleInfoOverlay: "Info-overlay",
            .menuToggleFade: "Schakel vervaging in/uit",
            .menuToggleFullScreen: "Schermvullende weergave",

            .settingsTitle: "Instellingen",
            .settingsTabGeneral: "Algemeen",
            .settingsTabOverlay: "Info-overlay",
            .settingsLanguageLabel: "Taal:",
            .settingsLanguageSystemFormat: "Systeem (%@)",
            .settingsLanguageHint: "Kies de interfacetaal of volg de systeemtaal van macOS.",
            .settingsPreloadLabel: "Foto's vooraf laden:",
            .settingsPreloadHint: "Laadt volgende foto's in de map vooraf voor sneller wisselen (0–10).",
            .settingsDefaultZoomLabel: "Standaard zoomniveau:",
            .settingsDefaultZoomHint: "Doelzoom bij het klikken op een foto om details te bekijken.",
            .settingsTransitionLabel: "Foto-overgang:",
            .settingsTransitionHint: "Animatie-effect bij het wisselen tussen foto's in een map.",
            .transitionNone: "Geen",
            .transitionFade: "Vervagen",
            .transitionSlideHorizontal: "Horizontaal schuiven",
            .transitionSlideVertical: "Verticaal schuiven",
            .settingsAutoHideToolbarLabel: "Werkbalk verbergen in volledig scherm",
            .settingsAutoHideToolbarHint: "Toont in volledig scherm de onderste werkbalk bij muisbeweging en verbergt deze automatisch.",
            .settingsHDRDisplayLabel: "HDR-foto's weergeven met uitgebreid dynamisch bereik",
            .settingsHDRDisplayHint: "Gebruikt de volledige helderheid op HDR-schermen. Indien uitgeschakeld wordt HDR naar SDR omgezet.",
            .settingsOverlayHint: "Kies maximaal 3 gegevens voor linksboven (schakelen met I).",
            .settingsOverlayLine1Label: "Regel 1:",
            .settingsOverlayLine2Label: "Regel 2:",
            .settingsOverlayLine3Label: "Regel 3:",
            .settingsOverlayPreviewLabel: "Voorbeeld:",

            .overlayFieldNone: "Geen (Verborgen)",
            .overlayFieldFileName: "Bestandsnaam",
            .overlayFieldDimensions: "Afmetingen",
            .overlayFieldFileSize: "Bestandsgrootte",
            .overlayFieldDateTaken: "Opnamedatum",
            .overlayFieldCamera: "Cameramodel",
            .overlayFieldLens: "Objectiefmodel",
            .overlayFieldExposure: "Belichtingsgegevens",
            .overlayFieldShutterSpeed: "Sluitertijd",
            .overlayFieldAperture: "Diafragma",
            .overlayFieldISO: "ISO-gevoeligheid",
            .overlayFieldFocalLength: "Brandpuntsafstand",

            .statusNoPhotoSelected: "Geen foto geselecteerd",
            .toolbarOpenPhotoTooltip: "Open foto (⌘O)",
            .toolbarRevealInFinderTooltip: "Toon in Finder (⇧⌘R)",
            .toolbarPreviousPhotoTooltip: "Vorige foto (←)",
            .toolbarNextPhotoTooltip: "Volgende foto (→)",
            .toolbarInfoOverlayTooltip: "Info-overlay in-/uitschakelen (I)",
            .toolbarFullScreenTooltip: "Schermvullende weergave (⌃⌘F / dubbelklik)",
            .toolbarSettingsTooltip: "Instellingen (⌘,)",
            .openPanelMessage: "Kies een foto. Alle ondersteunde foto's in de map zijn beschikbaar.",
            .statusReadingFolder: "Map lezen…",
            .statusCannotOpenFolder: "Kan map niet openen",
            .statusLoadingFileFormat: "%@ laden…",
            .statusCannotDecodeFileFormat: "Kan %@ niet decoderen",
            .statusDetailLoadingSuffixFormat: "%d%% — details laden…",
            .statusPhotoChangedDetailError: "Foto gewijzigd — open opnieuw om details te bekijken",
            .statusCannotLoadDetailFormat: "Kan details niet laden: %@",
            .statusCopiedToClipboard: "Afbeelding gekopieerd naar klembord",

            .canvasEmptyMessage: "Open een foto om de map te verkennen\nJPEG · PNG · WebP · AVIF",
            .canvasAccessibilityLabel: "Fotoviewer",
            .canvasTooltip: "Klik: 100% / aanpassen · Slepen bij zoom: pannen · Esc: aanpassen · Dubbelklik: volledig scherm",

            .zoomOutTooltip: "Zoom uit (⌘-)",
            .zoomInTooltip: "Zoom in (⌘+)",
            .zoomFitButton: "Aanpassen",
            .zoomFitTooltip: "Pas aan venster aan (⌘0 / Esc)",
            .minimapTooltip: "Sleep om het ingezoomde beeld te pannen",

            .errorUnsupportedFormat: "Niet-ondersteund formaat. Kies JPEG, PNG, WebP, AVIF, BMP of TGA.",
            .errorFileMissing: "Het geselecteerde bestand bestaat niet meer.",
            .errorFileEmptyOrTooLarge: "Bestand is leeg of groter dan 128 MiB.",
            .errorCannotCreateBitmap: "Kan de afbeeldingsbitmap niet maken.",
            .errorCannotAllocateDisplayBitmap: "Kan de weergavebitmap niet toewijzen.",
            .errorCannotResizeImage: "Kan de afbeeldingsgrootte niet wijzigen."
        ],
        .ua: [
            .menuAbout: "Про Clearpane",
            .menuSettings: "Налаштування…",
            .menuQuit: "Вийти з Clearpane",
            .menuFile: "Файл",
            .menuOpenPhoto: "Відкрити фото…",
            .menuRevealInFinder: "Показати у Finder",
            .menuCloseWindow: "Закрити вікно",
            .menuEdit: "Редагування",
            .menuCopyImage: "Копіювати зображення",
            .menuView: "Вигляд",
            .menuZoomIn: "Збільшити",
            .menuZoomOut: "Зменшити",
            .menuFitToWindow: "Вписати у вікно",
            .menuActualSize: "Фактичний розмір (100%)",
            .menuDefaultZoom: "Типовий масштаб",
            .menuToggleInfoOverlay: "Інформаційна панель",
            .menuToggleFade: "Увімкнути/вимкнути згасання",
            .menuToggleFullScreen: "Повноекранний режим",

            .settingsTitle: "Налаштування",
            .settingsTabGeneral: "Загальні",
            .settingsTabOverlay: "Інфо-панель",
            .settingsLanguageLabel: "Мова:",
            .settingsLanguageSystemFormat: "Системна (%@)",
            .settingsLanguageHint: "Виберіть мову інтерфейсу або використовуйте системну мову macOS.",
            .settingsPreloadLabel: "Попередньо завантажувати фото:",
            .settingsPreloadHint: "Попередньо завантажує наступні фото в папці для швидшого перемикання (0–10).",
            .settingsDefaultZoomLabel: "Типовий масштаб:",
            .settingsDefaultZoomHint: "Масштаб, який застосовується при натисканні на фото для перегляду деталей.",
            .settingsTransitionLabel: "Перехід фото:",
            .settingsTransitionHint: "Ефект анімації під час перемикання між фото в папці.",
            .transitionNone: "Немає",
            .transitionFade: "Згасання",
            .transitionSlideHorizontal: "Зсув ліворуч / праворуч",
            .transitionSlideVertical: "Зсув угору / вниз",
            .settingsAutoHideToolbarLabel: "Ховати панель у повноекранному режимі",
            .settingsAutoHideToolbarHint: "У повноекранному режимі показує нижню панель при русі миші та автоматично ховає її.",
            .settingsHDRDisplayLabel: "Показувати HDR-фото в розширеному динамічному діапазоні",
            .settingsHDRDisplayHint: "Використовує повну яскравість на HDR-дисплеях. Якщо вимкнено, HDR перетворюється у SDR.",
            .settingsOverlayHint: "Виберіть до 3 параметрів для верхнього лівого кута (клавіша I).",
            .settingsOverlayLine1Label: "Рядок 1:",
            .settingsOverlayLine2Label: "Рядок 2:",
            .settingsOverlayLine3Label: "Рядок 3:",
            .settingsOverlayPreviewLabel: "Перегляд:",

            .overlayFieldNone: "Немає (Сховано)",
            .overlayFieldFileName: "Назва файлу",
            .overlayFieldDimensions: "Розміри зображення",
            .overlayFieldFileSize: "Розмір файлу",
            .overlayFieldDateTaken: "Дата зйомки",
            .overlayFieldCamera: "Модель камери",
            .overlayFieldLens: "Модель об’єктива",
            .overlayFieldExposure: "Параметри експозиції",
            .overlayFieldShutterSpeed: "Витримка",
            .overlayFieldAperture: "Діафрагма",
            .overlayFieldISO: "Чутливість ISO",
            .overlayFieldFocalLength: "Фокусна відстань",

            .statusNoPhotoSelected: "Фото не вибрано",
            .toolbarOpenPhotoTooltip: "Відкрити фото (⌘O)",
            .toolbarRevealInFinderTooltip: "Показати у Finder (⇧⌘R)",
            .toolbarPreviousPhotoTooltip: "Попереднє фото (←)",
            .toolbarNextPhotoTooltip: "Наступне фото (→)",
            .toolbarInfoOverlayTooltip: "Перемкнути інфо-панель (I)",
            .toolbarFullScreenTooltip: "Повний екран (⌃⌘F / подвійний клік)",
            .toolbarSettingsTooltip: "Налаштування (⌘,)",
            .openPanelMessage: "Виберіть фото. Усі підтримувані фото в цій папці будуть доступні.",
            .statusReadingFolder: "Читання папки…",
            .statusCannotOpenFolder: "Не вдалося відкрити папку",
            .statusLoadingFileFormat: "Завантаження %@…",
            .statusCannotDecodeFileFormat: "Не вдалося декодувати %@",
            .statusDetailLoadingSuffixFormat: "%d%% — завантаження деталей…",
            .statusPhotoChangedDetailError: "Фото змінилося — відкрийте знову для перегляду деталей",
            .statusCannotLoadDetailFormat: "Не вдалося завантажити деталі: %@",
            .statusCopiedToClipboard: "Зображення скопійовано в буфер обміну",

            .canvasEmptyMessage: "Відкрийте фото, щоб переглянути папку\nJPEG · PNG · WebP · AVIF",
            .canvasAccessibilityLabel: "Переглядач фото",
            .canvasTooltip: "Клік: 100% / вписати · Перетягування при масштабі: панорамування · Esc: вписати · Подвійний клік: повний екран",

            .zoomOutTooltip: "Зменшити (⌘-)",
            .zoomInTooltip: "Збільшити (⌘+)",
            .zoomFitButton: "Вписати",
            .zoomFitTooltip: "Вписати у вікно (⌘0 / Esc)",
            .minimapTooltip: "Перетягніть для панорамування збільшеного зображення",

            .errorUnsupportedFormat: "Непідтримуваний формат. Виберіть JPEG, PNG, WebP, AVIF, BMP або TGA.",
            .errorFileMissing: "Вибраний файл більше не існує.",
            .errorFileEmptyOrTooLarge: "Файл порожній або перевищує 128 МіБ.",
            .errorCannotCreateBitmap: "Не вдалося створити растрове зображення.",
            .errorCannotAllocateDisplayBitmap: "Не вдалося виділити растрове зображення для показу.",
            .errorCannotResizeImage: "Не вдалося змінити розмір зображення."
        ]
    ]
}

public extension OverlayField {
    var localizedTitleKey: L10n.Key {
        switch self {
        case .none: return .overlayFieldNone
        case .fileName: return .overlayFieldFileName
        case .dimensions: return .overlayFieldDimensions
        case .fileSize: return .overlayFieldFileSize
        case .dateTaken: return .overlayFieldDateTaken
        case .camera: return .overlayFieldCamera
        case .lens: return .overlayFieldLens
        case .exposure: return .overlayFieldExposure
        case .shutterSpeed: return .overlayFieldShutterSpeed
        case .aperture: return .overlayFieldAperture
        case .iso: return .overlayFieldISO
        case .focalLength: return .overlayFieldFocalLength
        }
    }
}

public enum PhotoTransition: String, CaseIterable, Sendable {
    case none
    case fade
    case slideHorizontal
    case slideVertical

    public var localizedTitleKey: L10n.Key {
        switch self {
        case .none: return .transitionNone
        case .fade: return .transitionFade
        case .slideHorizontal: return .transitionSlideHorizontal
        case .slideVertical: return .transitionSlideVertical
        }
    }
}
