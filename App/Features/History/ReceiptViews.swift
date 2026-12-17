import PhotosUI
import SharedModels
import SwiftUI
import UIKit
import VisionKit

/// "Receipt" on a payment's page: add a photo from the camera, the photo library or a document scan,
/// view it full screen, or delete it. Kept on this iPhone only (`ReceiptStore`).
struct ReceiptSection: View {
    let transactionID: String
    let store: ReceiptStore
    /// For "Split the bill": the payment and where to save its split. Nil hides it.
    var payment: BankTransaction?
    var repository: TransactionRepository?
    /// After the bill was split (the payment's page reloads its split).
    var onSplit: () -> Void = {}

    @State private var libraryItem: PhotosPickerItem?
    @State private var isPickingFromLibrary = false
    @State private var isTakingPhoto = false
    @State private var isScanning = false
    @State private var isViewing = false
    @State private var isConfirmingDelete = false
    @State private var failed = false
    @State private var isSplittingBill = false

    var body: some View {
        Section {
            if let image = store.image(for: transactionID) {
                Button {
                    isViewing = true
                } label: {
                    HStack(spacing: Design.Spacing.md) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous))
                            .accessibilityHidden(true)
                        Text("View receipt")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("viewReceipt")

                if let payment, repository != nil, TransactionSplit.canSplit(payment) {
                    Button {
                        isSplittingBill = true
                    } label: {
                        Label("Split the bill", systemImage: "person.2")
                    }
                    .accessibilityIdentifier("splitBillFromReceipt")
                }

                addMenu(label: "Replace receipt")

                Button("Delete receipt", role: .destructive) { isConfirmingDelete = true }
                    .accessibilityIdentifier("deleteReceipt")
            } else {
                addMenu(label: "Add a receipt")
            }
        } header: {
            Text("Receipt")
        } footer: {
            Text("Receipts stay on this iPhone. They aren't synced or included in backups.")
        }
        .photosPicker(isPresented: $isPickingFromLibrary, selection: $libraryItem, matching: .images)
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            libraryItem = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                    failed = true
                    return
                }
                save(image)
            }
        }
        .fullScreenCover(isPresented: $isTakingPhoto) {
            CameraPicker { image in
                isTakingPhoto = false
                if let image { save(image) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $isScanning) {
            DocumentScanner { image in
                isScanning = false
                if let image { save(image) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $isViewing) {
            if let image = store.image(for: transactionID) {
                ReceiptViewer(image: image) { isViewing = false }
            }
        }
        .sheet(isPresented: $isSplittingBill) {
            if let payment, let repository, let image = store.image(for: transactionID) {
                ReceiptSplitView(payment: payment, image: image, repository: repository, onSplit: onSplit)
            }
        }
        .confirmationDialog("Delete this receipt?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete receipt", role: .destructive) { store.delete(for: transactionID) }
                .accessibilityIdentifier("confirmDeleteReceipt")
        }
        .alert("The receipt couldn't be saved", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func addMenu(label: LocalizedStringKey) -> some View {
        Menu {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    isTakingPhoto = true
                } label: {
                    Label("Take a photo", systemImage: "camera")
                }
            }
            if VNDocumentCameraViewController.isSupported {
                Button {
                    isScanning = true
                } label: {
                    Label("Scan a document", systemImage: "doc.viewfinder")
                }
            }
            Button {
                isPickingFromLibrary = true
            } label: {
                Label("Choose from your photos", systemImage: "photo.on.rectangle")
            }
            .accessibilityIdentifier("receiptFromLibrary")
        } label: {
            Label(label, systemImage: "doc.text.image")
        }
        .accessibilityIdentifier("addReceipt")
    }

    private func save(_ image: UIImage) {
        do {
            try store.save(image, for: transactionID)
        } catch {
            failed = true
        }
    }
}

/// The receipt full screen: pinch or double-tap to zoom.
private struct ReceiptViewer: View {
    let image: UIImage
    let onClose: () -> Void

    @State private var scale: CGFloat = 1
    @State private var settledScale: CGFloat = 1

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView([.horizontal, .vertical], showsIndicators: false) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: proxy.size.width * scale, height: proxy.size.height * scale)
                        .accessibilityLabel(Text("Receipt photo"))
                        .accessibilityIdentifier("receiptImage")
                }
                .gesture(MagnifyGesture()
                    .onChanged { value in scale = min(max(settledScale * value.magnification, 1), 5) }
                    .onEnded { _ in settledScale = scale })
                .onTapGesture(count: 2) {
                    withAnimation { scale = scale > 1 ? 1 : 2.5 }
                    settledScale = scale
                }
            }
            .background(Color.black)
            .navigationTitle("Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onClose)
                        .accessibilityIdentifier("closeReceipt")
                }
            }
        }
    }
}

/// The camera, for one photo. Calls back with nil when cancelled.
private struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: @MainActor @Sendable (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: @MainActor @Sendable (UIImage?) -> Void
        init(onFinish: @escaping @MainActor @Sendable (UIImage?) -> Void) { self.onFinish = onFinish }

        nonisolated func imagePickerController(_ picker: UIImagePickerController,
                                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            // UIKit calls its delegate on the main thread.
            let onFinish = self.onFinish
            let image = info[.originalImage] as? UIImage
            MainActor.assumeIsolated { onFinish(image) }
        }

        nonisolated func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            let onFinish = self.onFinish
            MainActor.assumeIsolated { onFinish(nil) }
        }
    }
}

/// VisionKit's document scanner. A receipt is one page, so the first page scanned is kept.
private struct DocumentScanner: UIViewControllerRepresentable {
    let onFinish: @MainActor @Sendable (UIImage?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onFinish: @MainActor @Sendable (UIImage?) -> Void
        init(onFinish: @escaping @MainActor @Sendable (UIImage?) -> Void) { self.onFinish = onFinish }

        nonisolated func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                                      didFinishWith scan: VNDocumentCameraScan) {
            // VisionKit calls its delegate on the main thread.
            let onFinish = self.onFinish
            let image = scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil
            MainActor.assumeIsolated { onFinish(image) }
        }

        nonisolated func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            let onFinish = self.onFinish
            MainActor.assumeIsolated { onFinish(nil) }
        }

        nonisolated func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                                      didFailWithError error: Error) {
            let onFinish = self.onFinish
            MainActor.assumeIsolated { onFinish(nil) }
        }
    }
}
