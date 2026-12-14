import SwiftUI
import MacPickCore
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var targeted = false
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 36)

            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("打开压缩包")
                        .font(.system(size: 28, weight: .semibold))
                        .tracking(-0.6)
                }

                dropZone

                Text("ZIP · 7z · RAR · TAR")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)

            Spacer()
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.24)) { appeared = true }
        }
    }

    private var dropZone: some View {
        VStack(spacing: 18) {
            Image(systemName: "arrow.down")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(targeted ? Palette.ink : Palette.subtle)

            Text(targeted ? "松手" : "拖入文件")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(targeted ? Color.primary : Color.secondary)

            HStack(spacing: 8) {
                Button {
                    model.chooseArchive()
                } label: {
                    Text("打开压缩包")
                }
                .buttonStyle(SoftButtonStyle(prominent: true))

                Button {
                    model.chooseFilesToCompress()
                } label: {
                    Text("压缩文件")
                }
                .buttonStyle(SoftButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 286)
        .background(
            targeted ? Color.primary.opacity(0.035) : Color.clear,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    targeted ? Palette.ink.opacity(0.45) : Palette.hairline,
                    style: StrokeStyle(lineWidth: 1, dash: [5, 5])
                )
        )
        .dropDestination(for: URL.self) { urls, _ in
            model.handleDrop(urls)
            return true
        } isTargeted: { isTargeted in
            targeted = isTargeted
        }
    }
}
