import Foundation

/// A model LocalFlow downloads once. Every file is pinned to one revision and one checksum, so a
/// changed or damaged download is never used.
public struct ModelPackage: Sendable {
    public struct File: Sendable {
        let path: String
        let size: Int64
        let sha256: String

        init(_ path: String, _ size: Int64, _ sha256: String) {
            (self.path, self.size, self.sha256) = (path, size, sha256)
        }
    }

    let source: URL
    let folder: URL
    let files: [File]

    var size: Int64 { files.reduce(0) { $0 + $1.size } }

    /// Checks sizes only. Checksums were checked when the files arrived.
    public var isInstalled: Bool {
        files.allSatisfy { Self.size(of: folder.appendingPathComponent($0.path)) == $0.size }
    }

    static func size(of file: URL) -> Int64? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int64
    }

    private static func huggingFace(_ repository: String, revision: String) -> URL {
        URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)")!
    }

    /// What dictation needs. Downloaded when LocalFlow first starts.
    public static let required = [speech, cleanup]

    /// Fluid Speech Pro by FluidVoice, CC BY 4.0.
    static let speech = ModelPackage(
        source: huggingFace(
            "FluidVoice-Labs/fluid-speech-pro-coreml", revision: "3b9d38a93d606f84011e5a0a669b7ea146375a22"),
        folder: Paths.speechModel,
        files: [
            .init("Decoder.mlmodelc/analytics/coremldata.bin", 243, "d172cb80cbf3a2cd768952557164db1b50b9c6aef16af3653d2fd7c03d9fe8e5"),
            .init("Decoder.mlmodelc/coremldata.bin", 491, "5059c27aa8cc44eb735247d335e18da599d15e30d67b3d2d5633679fc5806f8a"),
            .init("Decoder.mlmodelc/metadata.json", 3311, "47ee2ad3514945b6ee3ccd4171ed3b2318e38f3b929e4398ce33b50aca606083"),
            .init("Decoder.mlmodelc/model.mil", 11823, "9d605291dfdaef07ef88b8d3dbf0702766f1ceea5649d5d6dee4d2322d8fa678"),
            .init("Decoder.mlmodelc/weights/weight.bin", 23_604_992, "7b3e3a4e3fbb580ae990613915f8ea2309226d85999ae37120912b8352d1df9e"),
            .init("Encoder.mlmodelc/analytics/coremldata.bin", 243, "ac53d09c1b1f7f00fd1a07a630d57c4193089b19fe0d3b1571a3ecf91be62aa4"),
            .init("Encoder.mlmodelc/coremldata.bin", 427, "abfbc09cc0b8aba7911e38390390f1c5850e3665862238035052e015659ebb74"),
            .init("Encoder.mlmodelc/metadata.json", 2758, "cc74be4442be9fe7d6428aa238364d40e91d3c0ca4ce3cfa2f4fef4ad7a42cee"),
            .init("Encoder.mlmodelc/model.mil", 621_903, "f71d68afe10e227c39d43af07c1aa1a88dd0eb2f63109a3e03711066e38a2e9d"),
            .init("Encoder.mlmodelc/weights/weight.bin", 613_088_448, "4abdc3b4af2ff9b2843105f29677f0e674d2b08638b1ce6feac60876c235c659"),
            .init("JointDecision.mlmodelc/analytics/coremldata.bin", 243, "3dd0d66c51f69d683c587d5c88f3256d5e1690105ecf9d8ca4b0c2b8e1c883c7"),
            .init("JointDecision.mlmodelc/coremldata.bin", 462, "febdb37a5ad1a119539c33cf68fac1c51f80f40f82c90b6ef312033191ff4063"),
            .init("JointDecision.mlmodelc/metadata.json", 2728, "36fa268dd3c132c7305bbe1f17b5891a00f91caf0a883782375c35a97e2f4ada"),
            .init("JointDecision.mlmodelc/model.mil", 7178, "618bc532db01d5d80da27d0137e4b50cf2f56dde54e0686a4a1e732d74c1a55c"),
            .init("JointDecision.mlmodelc/weights/weight.bin", 12_642_764, "f0939e8807dded497926a7c3634af698557ec8b155d804f8f40e367e97f90849"),
            .init("LICENSE", 18657, "9ba9550ad48438d0836ddab3da480b3b69ffa0aac7b7878b5a0039e7ab429411"),
            .init("NOTICE", 451, "fb46bca8b337792a755ec6c77e0e33ebd27d181f46540e4b88382d179942625c"),
            .init("Preprocessor.mlmodelc/analytics/coremldata.bin", 243, "886396da81b6b29d60d79d903bd5d1f00077a7a4323f40cd2e9214d4205d8e6b"),
            .init("Preprocessor.mlmodelc/coremldata.bin", 429, "38f130eac9ffde8c684043d76e3eecdd3b6f9564d9efa59f7a87a34a272a4901"),
            .init("Preprocessor.mlmodelc/metadata.json", 2606, "c25d98c19a181b7fa65ee50c34f5066f67172c22f0bf116a42b59443ee4bc37d"),
            .init("Preprocessor.mlmodelc/model.mil", 11891, "71d4ad016334b3ad73ea7b69b6813feefe3b81f59e0b5e924f90f088cb02a7c9"),
            .init("Preprocessor.mlmodelc/weights/weight.bin", 2_150_580, "44180071e400951080786feb46452bffc4fb26363a703655ebadb760c8ad4030"),
            .init("config.json", 646, "b688c4d174c4fb043b368dad402ae91d4ae68cf2a53db42ff663340913c907db"),
            .init("parakeet_v3_vocab.json", 151_122, "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735"),
            .init("parakeet_vocab.json", 151_122, "7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735"),
        ])

    /// Muesli's cleanup model, a fine-tuned Qwen3.5 0.8B, Apache 2.0.
    static let cleanup = ModelPackage(
        source: huggingFace(
            "Muesli-HQ/qwen35-0.8b-muesli-cleanup-v15-mlx-8bit", revision: "f388a62f70a01a4313b16abf61981ef547dfd955"),
        folder: Paths.cleanupModel,
        files: [
            .init("config.json", 1979, "6e7a421cfb63183ae494a529f209b4d35e53a459d486f3583f9e8c92d3e2841c"),
            .init("generation_config.json", 116, "e1b6129cc934dbc0a6e8f5fbc279e69cbc50d116a92ceb843db9caa68d40ffd0"),
            .init("model.safetensors", 799_963_376, "31dead9f43d541008aa774347bf0db665b839070ea4f799572521cdde333cf41"),
            .init("model.safetensors.index.json", 48244, "da53ed4abc2fe881f790e190725fb24d9893973f8a9ea846b4dde53ba57f1c16"),
            .init("tokenizer.json", 19_989_339, "a5cd9732badce41de57e6efce8302930ded1c1188c5f81feb2bd6c24c4a1941f"),
            .init("tokenizer_config.json", 1466, "f6fdf337c2c5f4ed8190168a772c83f5c9364d225abae63223fde372e3cfb71f"),
        ])

    /// IBM's Granite 4.1 3B, converted to 4-bit MLX by mlx-community, Apache 2.0. Only for Command Mode,
    /// so it is downloaded when that is first turned on.
    public static let editing = ModelPackage(
        source: huggingFace("mlx-community/granite-4.1-3b-4bit", revision: "b1b476b5a17c46b7d6cd663b4a8ed44b66720aef"),
        folder: Paths.editingModel,
        files: [
            .init("chat_template.jinja", 6099, "fed2756d2d24e127b951dcf139d0b03ab7db8ef23a456128ebc9c2db4901d476"),
            .init("config.json", 1067, "4e7692aa044e9faefc7ef89a09844f4db1d038e08ee9862eaf34cae209c0651f"),
            .init("generation_config.json", 147, "9117fb03fed79dbb459373edeef9a3eec966bce52a1842e03a6716e83117f0d1"),
            .init("model.safetensors", 2_127_162_429, "cff9d052cc3c68ea66b3d364788eb96fca2be82868d9ad92bd968e73b125194d"),
            .init("model.safetensors.index.json", 65320, "7e986d9c490d1ae27e1acbc2d3227ed90c5e5d38872813fd7a8591f073b30165"),
            .init("tokenizer.json", 7_153_434, "24665f2815ee47aba521e4710bfc52f8ca045a552ec3f60925cce5e0edecb657"),
            .init("tokenizer_config.json", 418, "fb2f8b5d9980cc7c2e4aa3361b34d3f43c6ff94f675276ac2e32fb2e9b751594"),
        ])
}
