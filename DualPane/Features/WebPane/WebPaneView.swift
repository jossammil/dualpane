import Combine
import SwiftUI

struct WebPaneView: View {
    @Environment(\.openURL) private var openURL
    @Bindable var pane: PaneState
    @ObservedObject var controller: WebViewController

    @State private var showsAddressEntry = false
    @State private var addressDraft = ""

    var body: some View {
        VStack(spacing: 0) {
            browserToolbar
            Divider()
            browserContent
        }
        .onAppear {
            addressDraft = controller.currentURLString ?? pane.webURLString ?? ""
            controller.loadStoredAddressIfNeeded(pane.webURLString)
        }
        .onReceive(controller.$currentURLString.compactMap { $0 }) { value in
            pane.webURLString = value
            addressDraft = value
        }
        .onReceive(controller.$pageTitle) { title in
            if let title, !title.isEmpty {
                pane.displayTitle = title
            }
        }
        .sheet(isPresented: $showsAddressEntry) {
            addressSheet
                .presentationDetents([.height(190)])
        }
    }

    private var browserToolbar: some View {
        HStack(spacing: 4) {
            Button(action: controller.goBack) {
                Image(systemName: "chevron.backward")
                    .frame(minWidth: 32, minHeight: 32)
            }
            .disabled(!controller.canGoBack)
            .accessibilityLabel("Back")

            Button(action: controller.goForward) {
                Image(systemName: "chevron.forward")
                    .frame(minWidth: 32, minHeight: 32)
            }
            .disabled(!controller.canGoForward)
            .accessibilityLabel("Forward")

            Button {
                addressDraft = controller.currentURLString ?? pane.webURLString ?? ""
                showsAddressEntry = true
            } label: {
                HStack(spacing: 4) {
                    if controller.isLoading {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                    }
                    Text(addressLabel)
                        .lineLimit(1)
                        .font(.caption)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(.background, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Web address, \(addressLabel)")

            Button(action: controller.reloadOrStop) {
                Image(systemName: controller.isLoading ? "xmark" : "arrow.clockwise")
                    .frame(minWidth: 32, minHeight: 32)
            }
            .disabled(controller.currentURLString == nil && pane.webURLString == nil)
            .accessibilityLabel(controller.isLoading ? "Stop loading" : "Reload")

            Menu {
                Button(action: openCurrentPageInSafari) {
                    Label("Open in Safari", systemImage: "safari")
                }
                .disabled(currentURL == nil)

                Button(role: .destructive, action: closePage) {
                    Label("Close Page", systemImage: "xmark")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(minWidth: 32, minHeight: 32)
            }
            .accessibilityLabel("Web page actions")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(Color(uiColor: .tertiarySystemBackground))
    }

    @ViewBuilder
    private var browserContent: some View {
        if let failure = controller.failure {
            WebFailureView(
                failure: failure,
                retry: controller.retry,
                openInSafari: openCurrentPageInSafari
            )
        } else if controller.currentURLString == nil && pane.webURLString == nil {
            ContentUnavailableView {
                Label("Enter a Website", systemImage: "globe")
            } description: {
                Text("Open an address or search the web with Google.")
            } actions: {
                Button("Enter Address") {
                    addressDraft = ""
                    showsAddressEntry = true
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            WebView(controller: controller)
                .accessibilityLabel("Web page")
        }
    }

    private var addressSheet: some View {
        NavigationStack {
            Form {
                TextField("Website or search", text: $addressDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit(loadAddress)
            }
            .navigationTitle("Open Website")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showsAddressEntry = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Go", action: loadAddress)
                }
            }
        }
    }

    private var addressLabel: String {
        guard let value = controller.currentURLString ?? pane.webURLString,
              let url = URL(string: value) else {
            return "Enter address"
        }
        return url.host(percentEncoded: false) ?? value
    }

    private var currentURL: URL? {
        let value = controller.currentURLString ?? pane.webURLString
        return value.flatMap(URL.init(string:))
    }

    private func loadAddress() {
        switch URLNormalizer.resolve(addressDraft) {
        case .url(let url):
            pane.webURLString = url.absoluteString
            controller.load(url)
            showsAddressEntry = false
        case .invalid:
            controller.reportInvalidAddress()
            showsAddressEntry = false
        }
    }

    private func openCurrentPageInSafari() {
        guard let currentURL else { return }
        openURL(currentURL)
    }

    private func closePage() {
        controller.clear()
        pane.webURLString = nil
        pane.displayTitle = nil
        pane.contentType = .empty
    }
}

private struct WebFailureView: View {
    let failure: WebLoadFailure
    let retry: () -> Void
    let openInSafari: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(failure.title, systemImage: failure == .offline ? "wifi.slash" : "exclamationmark.triangle")
        } description: {
            Text(failure.message)
        } actions: {
            HStack {
                Button("Retry", action: retry)
                    .buttonStyle(.borderedProminent)
                Button("Safari", action: openInSafari)
                    .buttonStyle(.bordered)
            }
        }
    }
}
