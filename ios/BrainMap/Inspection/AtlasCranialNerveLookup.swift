extension AtlasManifest {
    /// Returns records with an explicit association in manifest order.
    func structures(
        forCranialNerve number: Int,
        associationsByID: [String: [Int]]
    ) -> [AtlasStructureRecord] {
        structures.filter { associationsByID[$0.id]?.contains(number) == true }
    }
}
