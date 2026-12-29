import SwiftUI

struct WebPaneView: View {
    @Environment(\.openURL) private var openURL
    @Environment(WorkspaceSession.self) private var session
    @Bindable var pane: PaneState
    let controller: WebViewController

    @State private var showsAddressEntry = false

    var body: some View {
        VStack(spacing: 0) {
            browserToolbar
            Divider()
                .overlay(alignment: .top) { LoadProgressBar(controller: controller) }
            browserContent
        }
        .onAppear {
            controller.actions = WebPaneActions(
                openInOtherPane: { [session, paneID = pane.id] in session.openInOtherPane($0, from: paneID) },
                downloadFinished: { [session, paneID = pane.id] in session.downloadFinished($0, from: paneID) },
                downloadFailed: { [session] in session.show($0) },
                capture: { [session, pane] in session.capture($0, from: pane, withComment: $1) }
            )
            controller.setPrefersDesktopSite(pane.webPrefersDesktopSite)
            controller.loadStoredAddressIfNeeded(pane.webURLString)
        }
        .onChange(of: controller.currentURLString) { _, address in
            guard let address else { return }
            // Don't leave the last website's title over a page that has none.
            if URL(string: address)?.host != pane.webURLString.flatMap(URL.init(string:))?.host { pane.displayTitle = nil }
            pane.webURLString = address
        }
        .onChange(of: controller.pageTitle) { _, title in
            if let title, !title.isEmpty { pane.displayTitle = title }
        }
        .onChange(of: pane.webPrefersDesktopSite) { _, isOn in
            controller.setPrefersDesktopSite(isOn)
        }
        .sheet(isPresented: $showsAddressEntry) {
            AddressEntryView(address: address ?? "", open: open)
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
                showsAddressEntry = true
            } label: {
                HStack(spacing: 4) {
                    if address != nil {
                        Image(systemName: controller.isSecure ? "lock.fill" : "lock.slash")
                            .font(.caption2)
                            .foregroundStyle(controller.isSecure || controller.isLoading ? Color.secondary : Color.orange)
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
            .accessibilityValue(address == nil || controller.isLoading ? "" : controller.isSecure ? "Secure" : "Not secure")

            Button(action: controller.reloadOrStop) {
                Image(systemName: controller.isLoading ? "xmark" : "arrow.clockwise")
                    .frame(minWidth: 32, minHeight: 32)
            }
            .disabled(address == nil)
            .accessibilityLabel(controller.isLoading ? "Stop loading" : "Reload")

            pageMenu
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(Color(uiColor: .tertiarySystemBackground))
    }

    private var pageMenu: some View {
        Menu {
            Button(action: controller.findInPage) {
                Label("Find in Page", systemImage: "magnifyingglass")
            }
            .disabled(address == nil || controller.failure != nil)

            Toggle(isOn: $pane.webPrefersDesktopSite) {
                Label("Desktop Site", systemImage: "desktopcomputer")
            }

            if let currentURL {
                Section {
                    Button {
                        session.openInOtherPane(currentURL, from: pane.id)
                    } label: {
                        Label("Open in Other Pane", systemImage: "rectangle.split.2x1")
                    }
                    if controller.isShowingPDF {
                        Button(action: controller.downloadCurrentPage) {
                            Label("Download PDF", systemImage: "arrow.down.circle")
                        }
                    }
                    ShareLink(item: currentURL)
                    Button {
                        openURL(currentURL)
                    } label: {
                        Label("Open in Safari", systemImage: "safari")
                    }
                }
            }

            Button(role: .destructive, action: closePage) {
                Label("Close Page", systemImage: "xmark")
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(minWidth: 32, minHeight: 32)
        }
        .accessibilityLabel("Web page actions")
    }

    @ViewBuilder
    private var browserContent: some View {
        if let failure = controller.failure {
            ContentUnavailableView {
                Label(failure.title, systemImage: failure.systemImage)
            } description: {
                Text(failure.message)
            } actions: {
                HStack {
                    if failure == .invalidAddress {
                        Button("Enter Address") { showsAddressEntry = true }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Retry", action: controller.retry)
                            .buttonStyle(.borderedProminent)
                    }
                    if let currentURL {
                        Button("Safari") { openURL(currentURL) }
                            .buttonStyle(.bordered)
                    }
                }
            }
        } else if address == nil {
            ContentUnavailableView {
                Label("Enter a Website", systemImage: "globe")
            } description: {
                Text("Open an address or search the web with Google.")
            } actions: {
                Button("Enter Address") { showsAddressEntry = true }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            WebView(controller: controller)
                .accessibilityLabel("Web page")
        }
    }

    private var address: String? {
        controller.currentURLString ?? pane.webURLString
    }

    private var addressLabel: String {
        guard let address else { return "Enter address" }
        return currentURL?.host(percentEncoded: false) ?? address
    }

    private var currentURL: URL? {
        address.flatMap(URL.init(string:))
    }

    private func open(_ input: String) {
        switch URLNormalizer.resolve(input) {
        case .url(let url):
            pane.webURLString = url.absoluteString
            pane.displayTitle = nil
            controller.load(url)
        case .invalid:
            controller.reportInvalidAddress()
        }
    }

    private func closePage() {
        session.runtimes.closeWebPage(for: pane.id)
        pane.webURLString = nil
        pane.displayTitle = nil
        pane.contentType = .empty
    }
}

/// Its own view, so frequent progress updates don't redraw the whole pane.
private struct LoadProgressBar: View {
    let controller: WebViewController

    var body: some View {
        if controller.isLoading {
            GeometryReader { proxy in
                Rectangle()
                    .fill(.tint)
                    .frame(width: proxy.size.width * max(0.05, controller.loadProgress))
            }
            .frame(height: 2)
            .accessibilityHidden(true)
        }
    }
}

private struct AddressEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @State var address: String
    let open: (String) -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                HStack {
                    TextField("Website or search", text: $address)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.webSearch)
                        .submitLabel(.go)
                        .focused($isFocused)
                        .onSubmit(submit)
                    if !address.isEmpty {
                        Button {
                            address = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear address")
                    }
                }
            }
            .navigationTitle("Open Website")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Go", action: submit)
                        .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { isFocused = true }
        }
    }

    private func submit() {
        dismiss()
        open(address)
    }
}
