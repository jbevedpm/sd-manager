import SwiftUI

/// The first screen of the first start: what Muninn is, in one picture and three lines.
/// It is shown once. Settings has a link to see it again.
struct WelcomeScreen: View {
    @ObservedObject var model: AppModel
    var still: Double? = nil

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                // Shown again from the gear, the welcome can be left the way it was reached.
                if model.tour {
                    Button { model.endTour() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                            Text(t("common.back")).font(.dpm(size: 13, weight: .medium))
                        }
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.working)
                }
                Spacer()
                LanguageMenu()
            }
            .padding(.top, 14).padding(.horizontal, 24)

            Spacer(minLength: 10)

            BigLogo()

            Text(t("welcome.tagline"))
                .font(.dpm(size: 24, weight: .heavy)).kerning(-0.5).textCase(.uppercase)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 44).padding(.horizontal, 40)

            HStack(alignment: .top, spacing: 12) {
                Benefit(symbol: "square.and.arrow.down", title: t("welcome.import.title"),
                        detail: t("welcome.import.detail"))
                Benefit(symbol: "calendar", title: t("welcome.rename.title"),
                        detail: t("welcome.rename.detail"))
                Benefit(symbol: "checkmark.shield", title: t("welcome.protect.title"),
                        detail: t("welcome.protect.detail"))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 32).padding(.horizontal, 30)

            Spacer(minLength: 10)

            Button { model.finishWelcome() } label: {
                HStack(spacing: 8) {
                    if model.busy == "start" {
                        ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
                    }
                    Text(t("welcome.start"))
                }
                .frame(minWidth: 190)
            }
            .buttonStyle(PrimaryButton())
            .disabled(model.working)
            .keyboardShortcut(.defaultAction)

            Credit(large: true).padding(.top, 18).padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The name of the app as it stands on the first screens.
struct BigLogo: View {
    var body: some View {
        AppName(width: 190)
    }
}

struct Benefit: View {
    var symbol: String
    var title: String
    var detail: String

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 21, weight: .regular))
                .foregroundStyle(Theme.accentText).frame(height: 26)
            Text(title).font(.dpm(size: 16, weight: .semibold))
            Text(detail).font(.dpm(size: 12.5)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.panel, in: Rounded(20))
        .overlay(Rounded(20).stroke(Theme.border, lineWidth: 1))
    }
}
