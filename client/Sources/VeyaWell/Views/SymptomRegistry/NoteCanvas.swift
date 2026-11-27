import SwiftUI

/// Draws a note's artwork at whatever width it's given and places `content` in the
/// note's writable box, tilted with the paper. `content` receives the scale
/// (points per SVG unit) so text can size itself to the note.
struct NoteFrame<Content: View>: View {
    let style: NoteStyle
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / style.viewBox.width
            ZStack(alignment: .topLeading) {
                Image(style.asset)
                    .resizable()
                    .accessibilityHidden(true)
                content(scale)
                    .frame(
                        width: style.textSize.width * scale,
                        height: style.textSize.height * scale,
                        alignment: .topLeading
                    )
                    .rotationEffect(.degrees(style.angle))
                    .position(x: style.textCenter.x * scale, y: style.textCenter.y * scale)
            }
        }
        .aspectRatio(style.viewBox.width / style.viewBox.height, contentMode: .fit)
    }
}

/// A note with writing on it.
struct NoteCanvas: View {
    let style: NoteStyle
    let font: NoteFont
    let text: String

    var body: some View {
        NoteFrame(style: style) { scale in
            Text(text)
                .font(font.font(size: style.fontSize(scale: scale)))
                .foregroundStyle(Theme.noteInk)
                .lineSpacing(2)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// A note you can write on: the text field sits on the paper, tilted with it.
struct NoteEditorCanvas: View {
    let style: NoteStyle
    let font: NoteFont
    @Binding var text: String
    var limit = 240

    @FocusState private var focused: Bool

    var body: some View {
        NoteFrame(style: style) { scale in
            TextField(
                "Note",
                text: $text,
                prompt: Text("How are you feeling?").foregroundStyle(Theme.noteInk.opacity(0.45)),
                axis: .vertical
            )
            .font(font.font(size: style.fontSize(scale: scale)))
            .foregroundStyle(Theme.noteInk)
            .tint(Theme.noteInk)
            .lineSpacing(2)
            .focused($focused)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: text) { _, newValue in
            if newValue.count > limit { text = String(newValue.prefix(limit)) }
        }
        .onAppear { focused = true }
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 24) {
            ForEach(NoteStyle.all) { style in
                NoteCanvas(style: style, font: .handwritten, text: "I don't feel so good. Feels very off due to a cold and cough.")
                    .frame(width: 300)
            }
        }
        .padding()
    }
    .background(Theme.background)
}
