import SwiftUI
import WorkoutCore

/// The app entry point and composition root: the only place real implementations are
/// created and wired together.
@main struct EpochLiftsApp: App {
    @State private var viewModel = EpochLiftsApp.makeWorkoutViewModel()
    @State private var exerciseCatalogue: ExerciseCatalogueViewModel
    @State private var templateList: TemplateListViewModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let exerciseCatalogue = Self.makeExerciseCatalogueViewModel()
        _exerciseCatalogue = State(initialValue: exerciseCatalogue)
        _templateList = State(initialValue: Self.makeTemplateListViewModel(
            currentVersion: { exerciseCatalogue.currentVersion(of: $0) }
        ))
    }

    var body: some Scene {
        WindowGroup {
            WorkoutListView(
                viewModel: viewModel,
                exerciseCatalogue: exerciseCatalogue,
                templateList: templateList
            )
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                viewModel.endForgottenWorkout()
            }
        }
    }

    /// The folder that holds `workouts.json`, `exercises.json` and `templates.json` on the
    /// device: Application Support, which the Files app never shows (ADR-008). Changing it
    /// would hide existing history, custom exercises and templates.
    static let defaultStorageFolder: URL = .applicationSupportDirectory

    /// Builds the workout ViewModel with file storage, manual rep counting and notification rest
    /// alerts (ADR-008, ADR-009, ADR-018).
    ///
    /// - Parameter storageFolder: The folder that holds `workouts.json`. Tests pass a
    ///   temporary folder. Changing the folder or the file name would hide existing history.
    static func makeWorkoutViewModel(
        storageFolder: URL = EpochLiftsApp.defaultStorageFolder
    ) -> WorkoutViewModel {
        let storage = FileWorkoutStorage(fileURL: storageFolder.appending(path: "workouts.json"))
        return WorkoutViewModel(
            storage: storage,
            repCounter: ManualRepCounter(),
            restAlert: NotificationRestAlert()
        )
    }

    /// Builds the exercise catalogue ViewModel with file storage (ADR-019).
    ///
    /// - Parameter storageFolder: The folder that holds `exercises.json`. Tests pass a
    ///   temporary folder. Changing the folder or the file name would hide existing custom
    ///   exercises.
    static func makeExerciseCatalogueViewModel(
        storageFolder: URL = EpochLiftsApp.defaultStorageFolder
    ) -> ExerciseCatalogueViewModel {
        let storage = FileExerciseStorage(fileURL: storageFolder.appending(path: "exercises.json"))
        return ExerciseCatalogueViewModel(storage: storage)
    }

    /// Builds the template list ViewModel with file storage (ADR-020).
    ///
    /// - Parameters:
    ///   - storageFolder: The folder that holds `templates.json`. Tests pass a temporary folder.
    ///     Changing the folder or the file name would hide existing templates.
    ///   - currentVersion: Returns the catalogue's current copy of an exercise.
    static func makeTemplateListViewModel(
        storageFolder: URL = EpochLiftsApp.defaultStorageFolder,
        currentVersion: @escaping (ExerciseType) -> ExerciseType
    ) -> TemplateListViewModel {
        let storage = FileTemplateStorage(fileURL: storageFolder.appending(path: "templates.json"))
        return TemplateListViewModel(storage: storage, currentVersion: currentVersion)
    }
}
