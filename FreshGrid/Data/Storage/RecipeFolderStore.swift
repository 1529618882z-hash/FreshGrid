import Foundation

struct RecipeFolderStore: Sendable {
    static let defaultLibraryTitle = "我的统一菜谱库"

    private static let libraryTitleKey = "freshgrid.recipe.libraryTitle"
    private static let folderNamesKey = "freshgrid.recipe.folderNames"

    private static let cleanupKey = "freshgrid.recipe.seedRecipesClearedAtMs"

    var seedRecipesClearedAtMs: Int64? {
        (UserDefaults.standard.object(forKey: Self.cleanupKey) as? NSNumber)?.int64Value
    }

    func rememberSeedCleanup(_ stamp: Int64) {
        if stamp > (seedRecipesClearedAtMs ?? 0) {
            UserDefaults.standard.set(stamp, forKey: Self.cleanupKey)
        }
    }

    func loadLibraryTitle() -> String {
        let saved = UserDefaults.standard.string(forKey: Self.libraryTitleKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (saved?.isEmpty == false) ? saved! : Self.defaultLibraryTitle
    }

    func saveLibraryTitle(_ rawTitle: String) -> String {
        let cleaned = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let final = cleaned.isEmpty ? Self.defaultLibraryTitle : String(cleaned.prefix(24))
        UserDefaults.standard.set(final, forKey: Self.libraryTitleKey)
        return final
    }

    func loadFolders() -> [String] {
        let raw = UserDefaults.standard.stringArray(forKey: Self.folderNamesKey) ?? []
        var seen = Set<String>()
        var result: [String] = []
        for item in raw {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    func saveFolders(_ folders: [String]) {
        var seen = Set<String>()
        var cleaned: [String] = []
        for item in folders {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && seen.insert(trimmed).inserted {
                cleaned.append(String(trimmed.prefix(20)))
            }
        }
        UserDefaults.standard.set(cleaned, forKey: Self.folderNamesKey)
    }

    /// Merges persisted user folders with any non-empty folder names found on synced Recipe rows.
    func mergedFolders(with recipes: [RecipeSnapshot]) -> [String] {
        var folders = loadFolders()
        var seen = Set(folders)
        var changed = false
        for recipe in recipes {
            let name = recipe.folderName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty && seen.insert(name).inserted {
                folders.append(name)
                changed = true
            }
        }
        if changed {
            saveFolders(folders)
        }
        return folders
    }

    @discardableResult
    func addFolder(_ rawName: String) -> [String] {
        let cleaned = String(rawName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        var folders = loadFolders()
        guard !cleaned.isEmpty else { return folders }
        if !folders.contains(cleaned) {
            folders.append(cleaned)
            saveFolders(folders)
        }
        return folders
    }

    @discardableResult
    func renameFolder(from oldName: String, to newRawName: String) -> (folders: [String], resolvedName: String?) {
        let cleaned = String(newRawName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        var folders = loadFolders()
        guard !cleaned.isEmpty, cleaned != oldName else { return (folders, nil) }
        folders = folders.map { $0 == oldName ? cleaned : $0 }
        saveFolders(folders)
        return (loadFolders(), cleaned)
    }

    @discardableResult
    func deleteFolder(_ name: String) -> [String] {
        var folders = loadFolders()
        folders.removeAll { $0 == name }
        saveFolders(folders)
        return folders
    }
}
