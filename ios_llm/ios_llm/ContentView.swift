import SwiftUI
import UniformTypeIdentifiers

struct Message: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isUser: Bool
}

@MainActor
class ChatViewModel: ObservableObject {
    @Published var messages: [Message] = []
    @Published var isLoading = false
    @Published var status = "Model not loaded"
    @Published var showDocumentPicker = false

    private let bridge = LlmBridge()

    private var modelURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("gemma-4b-it.gguf")
    }

    var modelExists: Bool {
        FileManager.default.fileExists(atPath: modelURL.path)
    }

    func load() {
        guard modelExists else {
            status = "Model missing. Import gemma-4b-it.gguf via Files."
            return
        }
        Task {
            status = "Loading model..."
            let ok = await bridge.loadModel(modelURL.path)
            status = ok ? "Model loaded" : "Failed to load model"
        }
    }

    func importModel(from url: URL) {
        let target = modelURL
        do {
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.copyItem(at: url, to: target)
            load()
        } catch {
            status = "Import error: \(error.localizedDescription)"
        }
    }

    func send(_ text: String) {
        guard !text.isEmpty, !isLoading, status == "Model loaded" else { return }
        messages.append(Message(text: text, isUser: true))
        isLoading = true
        Task {
            let reply = await bridge.generate(text)
            messages.append(Message(text: reply, isUser: false))
            isLoading = false
        }
    }
}

struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @State private var input = ""

    var body: some View {
        VStack(spacing: 12) {
            Text(viewModel.status)
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.top, 8)

            if !viewModel.modelExists {
                Button("Import GGUF model") {
                    viewModel.showDocumentPicker = true
                }
                .buttonStyle(.borderedProminent)
            }

            List(viewModel.messages) { message in
                HStack {
                    if message.isUser { Spacer() }
                    Text(message.text)
                        .padding(10)
                        .background(message.isUser ? Color.blue.opacity(0.2) : Color.gray.opacity(0.2))
                        .cornerRadius(10)
                    if !message.isUser { Spacer() }
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)

            HStack {
                TextField("Type a prompt...", text: $input)
                    .textFieldStyle(.roundedBorder)
                Button("Send") {
                    viewModel.send(input)
                    input = ""
                }
                .disabled(viewModel.isLoading || input.isEmpty || viewModel.status != "Model loaded")
            }
            .padding()
        }
        .onAppear {
            viewModel.load()
        }
        .sheet(isPresented: $viewModel.showDocumentPicker) {
            DocumentPicker { url in
                viewModel.importModel(from: url)
            }
        }
    }
}

struct DocumentPicker: UIViewControllerRepresentable {
    var onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.data])
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void

        init(onPick: @escaping (URL) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onPick(url)
        }
    }
}
