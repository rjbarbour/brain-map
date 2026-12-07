import RealityKit
import SwiftUI

enum BrainMapHello {
    static let headerTitle = "Brain Map — Hello World"
    static let placeholderSphereRadius: Float = 0.15

    @MainActor
    static func makePlaceholderSphere() -> ModelEntity {
        ModelEntity(
            mesh: .generateSphere(radius: placeholderSphereRadius),
            materials: [SimpleMaterial(color: .systemTeal, isMetallic: false)]
        )
    }
}

struct ContentView: View {
    var body: some View {
        VStack(spacing: 0) {
            Text(BrainMapHello.headerTitle)
                .font(.title2.weight(.semibold))
                .padding()

            RealityView { content in
                content.camera = .virtual
                let sphere = BrainMapHello.makePlaceholderSphere()
                content.add(sphere)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

#Preview {
    ContentView()
}
