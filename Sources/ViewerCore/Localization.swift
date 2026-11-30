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
        case menuCloseWindow
        case menuView
        case menuZoomIn
        case menuZoomOut
        case menuFitToWindow
        case menuActualSize
        case menuDefaultZoom
        case menuToggleFade
        case menuToggleFullScreen

        // Settings
        case settingsTitle
        case settingsLanguageLabel
        case settingsLanguageSystemFormat
        case settingsLanguageHint
        case settingsPreloadLabel
        case settingsPreloadHint
        case settingsDefaultZoomLabel
        case settingsDefaultZoomHint

        // Toolbar & Status
        case statusNoPhotoSelected
        case toolbarOpenPhotoTooltip
        case toolbarPreviousPhotoTooltip
        case toolbarNextPhotoTooltip
        case toolbarToggleFadeTooltip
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
            .menuCloseWindow: "Close Window",
            .menuView: "View",
            .menuZoomIn: "Zoom In",
            .menuZoomOut: "Zoom Out",
            .menuFitToWindow: "Fit to Window",
            .menuActualSize: "Actual Size (100%)",
            .menuDefaultZoom: "Default Zoom",
            .menuToggleFade: "Toggle Fade",
            .menuToggleFullScreen: "Toggle Full Screen",

            .settingsTitle: "Settings",
            .settingsLanguageLabel: "Language:",
            .settingsLanguageSystemFormat: "System (%@)",
            .settingsLanguageHint: "Choose the interface language, or follow your macOS system language.",
            .settingsPreloadLabel: "Preload photos ahead:",
            .settingsPreloadHint: "Preloads upcoming photos in the folder for faster switching (1–10).",
            .settingsDefaultZoomLabel: "Default zoom level:",
            .settingsDefaultZoomHint: "Target zoom used when clicking a photo to inspect detail.",

            .statusNoPhotoSelected: "No photo selected",
            .toolbarOpenPhotoTooltip: "Open photo (⌘O)",
            .toolbarPreviousPhotoTooltip: "Previous photo (←)",
            .toolbarNextPhotoTooltip: "Next photo (→)",
            .toolbarToggleFadeTooltip: "Toggle fade transition (⌘D)",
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
            .menuCloseWindow: "Fenster schließen",
            .menuView: "Darstellung",
            .menuZoomIn: "Vergrößern",
            .menuZoomOut: "Verkleinern",
            .menuFitToWindow: "An Fenster anpassen",
            .menuActualSize: "Originalgröße (100%)",
            .menuDefaultZoom: "Standardzoom",
            .menuToggleFade: "Überblendung umschalten",
            .menuToggleFullScreen: "Vollbild umschalten",

            .settingsTitle: "Einstellungen",
            .settingsLanguageLabel: "Sprache:",
            .settingsLanguageSystemFormat: "Systemstandard (%@)",
            .settingsLanguageHint: "Wählen Sie die Oberflächensprache oder folgen Sie der macOS-Systemsprache.",
            .settingsPreloadLabel: "Fotos vorab laden:",
            .settingsPreloadHint: "Lädt kommende Fotos im Ordner vorab für schnelleres Wechseln (1–10).",
            .settingsDefaultZoomLabel: "Standard-Zoomstufe:",
            .settingsDefaultZoomHint: "Zielzoom beim Klicken auf ein Foto zur Detailansicht.",

            .statusNoPhotoSelected: "Kein Foto ausgewählt",
            .toolbarOpenPhotoTooltip: "Foto öffnen (⌘O)",
            .toolbarPreviousPhotoTooltip: "Vorheriges Foto (←)",
            .toolbarNextPhotoTooltip: "Nächstes Foto (→)",
            .toolbarToggleFadeTooltip: "Überblendung umschalten (⌘D)",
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
            .menuCloseWindow: "Fermer la fenêtre",
            .menuView: "Présentation",
            .menuZoomIn: "Zoom avant",
            .menuZoomOut: "Zoom arrière",
            .menuFitToWindow: "Adapter à la fenêtre",
            .menuActualSize: "Taille réelle (100%)",
            .menuDefaultZoom: "Zoom par défaut",
            .menuToggleFade: "Activer/désactiver le fondu",
            .menuToggleFullScreen: "Basculer en plein écran",

            .settingsTitle: "Réglages",
            .settingsLanguageLabel: "Langue :",
            .settingsLanguageSystemFormat: "Système (%@)",
            .settingsLanguageHint: "Choisissez la langue de l’interface ou suivez la langue système de macOS.",
            .settingsPreloadLabel: "Précharger les photos :",
            .settingsPreloadHint: "Précharge les photos suivantes du dossier pour une navigation plus rapide (1–10).",
            .settingsDefaultZoomLabel: "Zoom par défaut :",
            .settingsDefaultZoomHint: "Niveau de zoom utilisé en cliquant sur une photo pour inspecter les détails.",

            .statusNoPhotoSelected: "Aucune photo sélectionnée",
            .toolbarOpenPhotoTooltip: "Ouvrir une photo (⌘O)",
            .toolbarPreviousPhotoTooltip: "Photo précédente (←)",
            .toolbarNextPhotoTooltip: "Photo suivante (→)",
            .toolbarToggleFadeTooltip: "Basculer la transition en fondu (⌘D)",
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
            .menuCloseWindow: "Cerrar ventana",
            .menuView: "Visualización",
            .menuZoomIn: "Acercar",
            .menuZoomOut: "Alejar",
            .menuFitToWindow: "Ajustar a la ventana",
            .menuActualSize: "Tamaño real (100%)",
            .menuDefaultZoom: "Zoom predeterminado",
            .menuToggleFade: "Alternar fundido",
            .menuToggleFullScreen: "Pantalla completa",

            .settingsTitle: "Ajustes",
            .settingsLanguageLabel: "Idioma:",
            .settingsLanguageSystemFormat: "Sistema (%@)",
            .settingsLanguageHint: "Elige el idioma de la interfaz o sigue el idioma del sistema macOS.",
            .settingsPreloadLabel: "Precargar fotos:",
            .settingsPreloadHint: "Precarga las siguientes fotos de la carpeta para cambiar más rápido (1–10).",
            .settingsDefaultZoomLabel: "Nivel de zoom:",
            .settingsDefaultZoomHint: "Zoom aplicado al hacer clic en una foto para inspeccionar detalles.",

            .statusNoPhotoSelected: "Ninguna foto seleccionada",
            .toolbarOpenPhotoTooltip: "Abrir foto (⌘O)",
            .toolbarPreviousPhotoTooltip: "Foto anterior (←)",
            .toolbarNextPhotoTooltip: "Foto siguiente (→)",
            .toolbarToggleFadeTooltip: "Alternar transición de fundido (⌘D)",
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
            .menuCloseWindow: "Zamknij okno",
            .menuView: "Widok",
            .menuZoomIn: "Powiększ",
            .menuZoomOut: "Pomniejsz",
            .menuFitToWindow: "Dopasuj do okna",
            .menuActualSize: "Rzeczywisty rozmiar (100%)",
            .menuDefaultZoom: "Domyślne powiększenie",
            .menuToggleFade: "Przełącz przenikanie",
            .menuToggleFullScreen: "Pełny ekran",

            .settingsTitle: "Ustawienia",
            .settingsLanguageLabel: "Język:",
            .settingsLanguageSystemFormat: "Systemowy (%@)",
            .settingsLanguageHint: "Wybierz język interfejsu lub użyj języka systemu macOS.",
            .settingsPreloadLabel: "Wstępne ładowanie zdjęć:",
            .settingsPreloadHint: "Wstępnie ładuje kolejne zdjęcia w folderze dla szybszego przełączania (1–10).",
            .settingsDefaultZoomLabel: "Domyślne powiększenie:",
            .settingsDefaultZoomHint: "Docelowe powiększenie po kliknięciu zdjęcia w celu sprawdzenia szczegółów.",

            .statusNoPhotoSelected: "Nie wybrano zdjęcia",
            .toolbarOpenPhotoTooltip: "Otwórz zdjęcie (⌘O)",
            .toolbarPreviousPhotoTooltip: "Poprzednie zdjęcie (←)",
            .toolbarNextPhotoTooltip: "Następne zdjęcie (→)",
            .toolbarToggleFadeTooltip: "Przełącz efekt przenikania (⌘D)",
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
            .menuCloseWindow: "Uždaryti langą",
            .menuView: "Rodinys",
            .menuZoomIn: "Priartinti",
            .menuZoomOut: "Atitolinti",
            .menuFitToWindow: "Pritaikyti prie lango",
            .menuActualSize: "Tikrasis dydis (100%)",
            .menuDefaultZoom: "Numatytasis priartinimas",
            .menuToggleFade: "Perjungti išblukimą",
            .menuToggleFullScreen: "Visas ekranas",

            .settingsTitle: "Nustatymai",
            .settingsLanguageLabel: "Kalba:",
            .settingsLanguageSystemFormat: "Sistemos (%@)",
            .settingsLanguageHint: "Pasirinkite sąsajos kalbą arba naudokite „macOS“ sistemos kalbą.",
            .settingsPreloadLabel: "Iš anksto įkelti nuotraukas:",
            .settingsPreloadHint: "Iš anksto įkelia kitas aplanko nuotraukas spartesniam perjungimui (1–10).",
            .settingsDefaultZoomLabel: "Numatytasis priartinimas:",
            .settingsDefaultZoomHint: "Priartinimo lygis, naudojamas paspaudus nuotrauką detalių peržiūrai.",

            .statusNoPhotoSelected: "Nuotrauka nepasirinkta",
            .toolbarOpenPhotoTooltip: "Atidaryti nuotrauką (⌘O)",
            .toolbarPreviousPhotoTooltip: "Ankstesnė nuotrauka (←)",
            .toolbarNextPhotoTooltip: "Kita nuotrauka (→)",
            .toolbarToggleFadeTooltip: "Perjungti išblukimo perėjimą (⌘D)",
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
            .menuCloseWindow: "Sluit venster",
            .menuView: "Weergave",
            .menuZoomIn: "Zoom in",
            .menuZoomOut: "Zoom uit",
            .menuFitToWindow: "Pas aan venster aan",
            .menuActualSize: "Werkelijke grootte (100%)",
            .menuDefaultZoom: "Standaardzoom",
            .menuToggleFade: "Schakel vervaging in/uit",
            .menuToggleFullScreen: "Schermvullende weergave",

            .settingsTitle: "Instellingen",
            .settingsLanguageLabel: "Taal:",
            .settingsLanguageSystemFormat: "Systeem (%@)",
            .settingsLanguageHint: "Kies de interfacetaal of volg de systeemtaal van macOS.",
            .settingsPreloadLabel: "Foto's vooraf laden:",
            .settingsPreloadHint: "Laadt volgende foto's in de map vooraf voor sneller wisselen (1–10).",
            .settingsDefaultZoomLabel: "Standaard zoomniveau:",
            .settingsDefaultZoomHint: "Doelzoom bij het klikken op een foto om details te bekijken.",

            .statusNoPhotoSelected: "Geen foto geselecteerd",
            .toolbarOpenPhotoTooltip: "Open foto (⌘O)",
            .toolbarPreviousPhotoTooltip: "Vorige foto (←)",
            .toolbarNextPhotoTooltip: "Volgende foto (→)",
            .toolbarToggleFadeTooltip: "Vervagingsovergang in-/uitschakelen (⌘D)",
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
            .menuCloseWindow: "Закрити вікно",
            .menuView: "Вигляд",
            .menuZoomIn: "Збільшити",
            .menuZoomOut: "Зменшити",
            .menuFitToWindow: "Вписати у вікно",
            .menuActualSize: "Фактичний розмір (100%)",
            .menuDefaultZoom: "Типовий масштаб",
            .menuToggleFade: "Увімкнути/вимкнути згасання",
            .menuToggleFullScreen: "Повноекранний режим",

            .settingsTitle: "Налаштування",
            .settingsLanguageLabel: "Мова:",
            .settingsLanguageSystemFormat: "Системна (%@)",
            .settingsLanguageHint: "Виберіть мову інтерфейсу або використовуйте системну мову macOS.",
            .settingsPreloadLabel: "Попередньо завантажувати фото:",
            .settingsPreloadHint: "Попередньо завантажує наступні фото в папці для швидшого перемикання (1–10).",
            .settingsDefaultZoomLabel: "Типовий масштаб:",
            .settingsDefaultZoomHint: "Масштаб, який застосовується при натисканні на фото для перегляду деталей.",

            .statusNoPhotoSelected: "Фото не вибрано",
            .toolbarOpenPhotoTooltip: "Відкрити фото (⌘O)",
            .toolbarPreviousPhotoTooltip: "Попереднє фото (←)",
            .toolbarNextPhotoTooltip: "Наступне фото (→)",
            .toolbarToggleFadeTooltip: "Перемкнути плавний перехід (⌘D)",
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
