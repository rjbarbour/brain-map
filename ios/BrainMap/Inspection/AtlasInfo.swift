import SwiftUI

struct AtlasInfoContent {
    let dataset: AtlasDatasetInfo?
    let description: String
    let warning = "For education only. Do not use Brain Map for diagnosis, treatment or surgical planning."
    let versionLabel = BrainMapScene.versionLabel

    init(manifest: AtlasManifest?) {
        dataset = manifest?.dataset
        switch dataset?.name {
        case "NextBrain CC0 Surface", "NextBrain":
            description = "This simplified model uses one hemisphere mirrored across the midline. It omits fine detail and differences between the two sides."
        case nil:
            description = "No atlas is loaded. This procedural preview uses illustrative shapes to represent parts of the brain."
        default:
            description = "This model shows structures from the loaded atlas."
        }
    }
}

struct AtlasInfo: View {
    @Environment(\.dismiss) private var dismiss
    private let content: AtlasInfoContent

    init(manifest: AtlasManifest?) {
        content = AtlasInfoContent(manifest: manifest)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let dataset = content.dataset {
                        Text(dataset.name).font(.headline)
                        VStack(alignment: .leading) {
                            Text("DOI").foregroundStyle(.secondary)
                            Text(dataset.doi).textSelection(.enabled)
                        }
                        Text("Licence: \(dataset.license)")
                    }
                    Text(content.description)
                } header: {
                    Text(content.dataset == nil ? "Illustrative preview" : "Atlas source")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Text(content.warning)
                } header: {
                    Text("Educational use")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Brain Map \(content.versionLabel)")
                }
            }
            .navigationTitle("About Brain Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
