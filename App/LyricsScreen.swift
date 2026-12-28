import SwiftUI

/// The whole song, with the line being sung in amber, and the three buttons.
struct LyricsScreen: View {
    @ObservedObject var model: ProbeModel
    let run: (PlayerCommand) -> Void
    let close: () -> Void
    @State private var dragged: CGFloat = 0
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        Group {
            if height == .compact {
                // The phone lies on its side, in a car holder say.
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        header
                        Spacer(minLength: 0)
                        SongProgress(model: model).padding(.horizontal, 28)
                        controls
                    }
                    .frame(width: 320)
                    words
                }
            } else {
                VStack(spacing: 0) {
                    header
                    words
                    SongProgress(model: model).padding(.horizontal, 28).padding(.top, 12)
                    controls
                }
            }
        }
        .background { backdrop }
        .offset(y: dragged)
        .accessibilityAction(.escape, close)
    }

    @ViewBuilder private var words: some View {
        if let lyrics = model.lyrics, !lyrics.lines.isEmpty {
            LyricLines(lines: lyrics.lines.map(\.text), current: model.lineIndex).id(model.frame.title + model.frame.artist)
        } else {
            VStack(spacing: 24) {
                LyricMark()
                Text(model.lyricMessage).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            AsyncImage(url: model.artwork) { $0.resizable().scaledToFill() } placeholder: { LyricMark(size: 28) }
                .frame(width: 52, height: 52)
                .background(.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.frame.title.isEmpty ? "还没有在放歌" : model.frame.title).font(.headline)
                Text(model.frame.artist).font(.subheadline).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "chevron.down").font(.headline).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起歌词")
        }
        .padding(.leading, 24).padding(.trailing, 14).padding(.vertical, 12)
        .contentShape(Rectangle())
        // The header moves with the finger, so the distance has to be measured on the screen, not in the header.
        .gesture(DragGesture(coordinateSpace: .global)
            .onChanged { dragged = max(0, $0.translation.height) }
            .onEnded { drag in
                if drag.predictedEndTranslation.height > 260 { close() } else { withAnimation(.spring(duration: 0.3)) { dragged = 0 } }
            })
    }

    private var controls: some View {
        HStack(spacing: 0) {
            button("backward.fill", "上一首", .title) { run(.previous) }
            button(model.frame.playing ? "pause.fill" : "play.fill", model.frame.playing ? "暂停" : "播放", .system(size: 44)) { run(.toggle) }
            button("forward.fill", "下一首", .title) { run(.next) }
        }
        .padding(.horizontal, 28).padding(.bottom, 8)
        .disabled(model.frame.title.isEmpty)
    }

    private func button(_ icon: String, _ name: String, _ font: Font, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(font).frame(maxWidth: .infinity, minHeight: 84).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }

    /// The cover of the album, blurred and dark enough for the words to stay easy to read.
    private var backdrop: some View {
        Rectangle().fill(.ink)
            .overlay {
                AsyncImage(url: model.artwork) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                    .blur(radius: 70, opaque: true).saturation(1.3).opacity(model.artwork == nil ? 0 : 0.24)
            }
            .clipped()
            .ignoresSafeArea()
    }
}

/// Follows the song. After the user scrolls it waits a few seconds before it goes back to the current line.
struct LyricLines: View {
    let lines: [String]
    let current: Int?
    @State private var touchedAt = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ForEach(lines.indices, id: \.self) { i in
                        Text(lines[i].isEmpty ? "♪" : lines[i])
                            .font(.title.bold())
                            .foregroundStyle(i == current ? AnyShapeStyle(.amber) : AnyShapeStyle(.white.opacity(0.42)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(i == current ? .isSelected : [])
                            .id(i)
                    }
                }
                .padding(.horizontal, 28).padding(.top, 40).padding(.bottom, 260)
            }
            .scrollIndicators(.hidden)
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                                       .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .onScrollPhaseChange { _, phase in if phase == .interacting || phase == .decelerating { touchedAt = .now } }
            .onAppear { if let current { scroll.scrollTo(current, anchor: Self.place) } }
            .onChange(of: current) { _, new in
                guard Date.now.timeIntervalSince(touchedAt) > 4 else { return }
                // No current line: the song is back in its intro.
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { scroll.scrollTo(new ?? 0, anchor: Self.place) }
            }
        }
    }

    private static let place = UnitPoint(x: 0.5, y: 0.32)
}

struct SongProgress: View {
    @ObservedObject var model: ProbeModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let (position, duration) = model.progress
            VStack(spacing: 6) {
                GeometryReader { space in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white.opacity(0.75)).frame(width: duration > 0 ? space.size.width * position / duration : 0)
                    }
                }
                .frame(height: 4)
                HStack {
                    Text(Self.time(position))
                    Spacer()
                    Text(Self.time(duration))
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("进度")
            .accessibilityValue("\(Self.time(position))，共 \(Self.time(duration))")
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
