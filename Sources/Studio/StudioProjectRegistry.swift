//
//  StudioProjectRegistry.swift
//
//  Which Studio windows have a recording loaded, so something outside the
//  window (an agent's edit) can reach the model behind it.
//

import Foundation

@MainActor
final class StudioProjectRegistry {
    static let shared = StudioProjectRegistry()

    private var models: [ObjectIdentifier: WeakModel] = [:]

    private struct WeakModel {
        weak var model: RecordingStudioModel?
    }

    private init() {}

    func register(_ model: RecordingStudioModel) {
        models[ObjectIdentifier(model)] = WeakModel(model: model)
    }

    func unregister(_ model: RecordingStudioModel) {
        models.removeValue(forKey: ObjectIdentifier(model))
    }

    /// The model a Studio window is editing this recording in, if one is open.
    func editorModel(for folder: URL) -> RecordingStudioModel? {
        let path = folder.standardizedFileURL.path
        return models.values.lazy.compactMap(\.model).first {
            $0.isLoaded && $0.folderURL.standardizedFileURL.path == path
        }
    }
}
