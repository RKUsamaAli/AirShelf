import SwiftUI
import UIKit

/// Asks for the network guests should join (usually this iPhone's Personal
/// Hotspot), so each connection can show a "Join Wi-Fi" QR code before the
/// gallery link. iOS doesn't let apps read the hotspot's name or password,
/// so the owner types them once; the name is pre-filled when iOS shares it.
struct WiFiSetupView: View {
    /// Called after saving or skipping.
    let onFinish: () -> Void
    /// Shown during onboarding: a "Skip for now" button instead of Cancel.
    var isOnboarding = false

    @EnvironmentObject private var wifi: WiFiDetails
    @State private var name = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var reveal = false
    @State private var showHelp = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var passwordTooShort: Bool { !password.isEmpty && password.count < 8 }
    private var mismatch: Bool { !confirm.isEmpty && confirm != password }
    private var canSave: Bool { !trimmedName.isEmpty && password.count >= 8 && confirm == password }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(Color("BrandViolet"))
                    Text("Let guests join in one scan")
                        .font(.title3.weight(.semibold))
                    Text("Gallerybeam can show a QR code that joins your Wi-Fi or Personal Hotspot, then a second one that opens the gallery. Nobody has to type a password.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 6)
            }

            Section(header: Text("Network"), footer: nameFooter) {
                TextField("Network name", text: $name)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .textContentType(.username)
            }

            Section(header: Text("Password"), footer: passwordFooter) {
                field("Password", text: $password)
                field("Type it again", text: $confirm)
                Toggle("Show password", isOn: $reveal)
            }

            Section {
                DisclosureGroup("Where do I find these?", isExpanded: $showHelp) {
                    VStack(alignment: .leading, spacing: 10) {
                        HelpStep(number: 1, text: "**Name:** open Settings › General › About › Name. Your Personal Hotspot uses this name, for example “Usama’s iPhone”.")
                        HelpStep(number: 2, text: "**Password:** open Settings › Personal Hotspot › Wi-Fi Password. Tap it to see or change it.")
                        HelpStep(number: 3, text: "**Sharing over a Wi-Fi router instead?** Use that network's name and password.")
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        } label: {
                            Label("Open Settings", systemImage: "arrow.up.forward.app")
                        }
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 6)
                }
            }

            Section(footer: Text("The password is saved only on this iPhone, in the Keychain. You can change or remove it any time in Settings.")) {
                Button {
                    wifi.name = trimmedName
                    wifi.password = password
                    onFinish()
                } label: {
                    Text("Save").font(.headline).frame(maxWidth: .infinity)
                }
                .disabled(!canSave)
                if wifi.isConfigured && !isOnboarding {
                    Button("Remove Wi-Fi details", role: .destructive) {
                        wifi.name = ""
                        wifi.password = ""
                        onFinish()
                    }
                }
            }
        }
        .navigationTitle("Wi-Fi QR code")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(isOnboarding ? "Skip for now" : "Cancel", action: onFinish)
            }
        }
        .onAppear {
            name = wifi.name.isEmpty ? Self.suggestedName() : wifi.name
            password = wifi.password
            confirm = wifi.password
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        Group {
            if reveal {
                TextField(title, text: text)
            } else {
                SecureField(title, text: text)
            }
        }
        .textInputAutocapitalization(.never)
        .disableAutocorrection(true)
    }

    private var nameFooter: Text {
        Text(name.isEmpty ? "iOS doesn't share your iPhone's name with apps. Type it as shown in Settings › General › About." : "Check this matches your hotspot or Wi-Fi name exactly, including capitals and apostrophes.")
    }

    private var passwordFooter: Text {
        if passwordTooShort { return Text("Hotspot and Wi-Fi passwords have at least 8 characters.").foregroundColor(.red) }
        if mismatch { return Text("The two passwords don't match.").foregroundColor(.red) }
        if canSave { return Text("Passwords match.").foregroundColor(.green) }
        return Text("Type it twice so a typo can't stop guests joining.")
    }

    /// The device name when iOS shares it. Since iOS 16 apps usually only see
    /// "iPhone", which isn't the hotspot name, so leave the field empty then.
    static func suggestedName() -> String {
        let name = UIDevice.current.name
        let generic = ["iPhone", "iPad", "iPod touch", UIDevice.current.model]
        return generic.contains(name) ? "" : name
    }
}

private struct HelpStep: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color("BrandViolet"))
                .frame(width: 20, height: 20)
                .background(Color("BrandViolet").opacity(0.12), in: Circle())
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
    }
}
