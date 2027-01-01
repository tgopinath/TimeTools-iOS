import SwiftUI

// String versions of the SwiftUI initialisers. Swift picks them for plain text, so every label goes through `tr`.
// Text typed by the user is shown with Text(verbatim:), which skips this.

extension Text {
    init(_ s: String) { self.init(verbatim: tr(s)) }
}

extension Label where Title == Text, Icon == Image {
    init(_ s: String, systemImage: String) { self.init { Text(s) } icon: { Image(systemName: systemImage) } }
}

extension Button where Label == Text {
    @MainActor init(_ s: String, action: @escaping @MainActor () -> Void) { self.init(action: action) { Text(s) } }
    @MainActor init(_ s: String, role: ButtonRole?, action: @escaping @MainActor () -> Void) { self.init(role: role, action: action) { Text(s) } }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    @MainActor init(_ s: String, systemImage: String, action: @escaping @MainActor () -> Void) { self.init(action: action) { SwiftUI.Label(s, systemImage: systemImage) } }
    @MainActor init(_ s: String, systemImage: String, role: ButtonRole?, action: @escaping @MainActor () -> Void) { self.init(role: role, action: action) { SwiftUI.Label(s, systemImage: systemImage) } }
}

extension Toggle where Label == Text {
    init(_ s: String, isOn: Binding<Bool>) { self.init(isOn: isOn) { Text(s) } }
}

extension Picker where Label == Text {
    init(_ s: String, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) { self.init(selection: selection, content: content) { Text(s) } }
}

extension Menu where Label == Text {
    init(_ s: String, @ViewBuilder content: () -> Content) { self.init(content: content) { Text(s) } }
}

extension Menu where Label == SwiftUI.Label<Text, Image> {
    init(_ s: String, systemImage: String, @ViewBuilder content: () -> Content) { self.init(content: content) { SwiftUI.Label(s, systemImage: systemImage) } }
}

extension Section where Parent == Text, Content: View, Footer == EmptyView {
    init(_ s: String, @ViewBuilder content: () -> Content) { self.init(content: content) { Text(s) } }
}

extension LabeledContent where Label == Text, Content: View {
    init(_ s: String, @ViewBuilder content: () -> Content) { self.init(content: content) { Text(s) } }
}

extension LabeledContent where Label == Text, Content == Text {
    init(_ s: String, value: String) { self.init { Text(value) } label: { Text(s) } }
}

extension Stepper where Label == Text {
    init<V: Strideable>(_ s: String, value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1) { self.init(value: value, in: bounds, step: step) { Text(s) } }
}

extension DatePicker where Label == Text {
    init(_ s: String, selection: Binding<Date>, displayedComponents: DatePickerComponents) { self.init(selection: selection, displayedComponents: displayedComponents) { Text(s) } }
    init(_ s: String, selection: Binding<Date>, in range: ClosedRange<Date>, displayedComponents: DatePickerComponents = [.hourAndMinute, .date]) {
        self.init(selection: selection, in: range, displayedComponents: displayedComponents) { Text(s) }
    }
    init(_ s: String, selection: Binding<Date>, in range: PartialRangeFrom<Date>, displayedComponents: DatePickerComponents = [.hourAndMinute, .date]) {
        self.init(selection: selection, in: range, displayedComponents: displayedComponents) { Text(s) }
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    init(_ s: String, systemImage: String, description: Text? = nil) { self.init { SwiftUI.Label(s, systemImage: systemImage) } description: { description } }
}

extension TextField where Label == Text {
    init(_ s: String, text: Binding<String>) { self.init(text: text, prompt: nil) { Text(s) } }
    init(_ s: String, text: Binding<String>, axis: Axis) { self.init(text: text, prompt: nil, axis: axis) { Text(s) } }
}

extension View {
    func help(_ s: String) -> some View { help(Text(s)) }
    func searchable(text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: String) -> some View { searchable(text: text, placement: placement, prompt: Text(prompt)) }
    func navigationTitle(_ s: String) -> some View { navigationTitle(Text(s)) }
    func accessibilityLabel(_ s: String) -> some View { accessibilityLabel(Text(s)) }
    func accessibilityHint(_ s: String) -> some View { accessibilityHint(Text(s)) }
    func accessibilityValue(_ s: String) -> some View { accessibilityValue(Text(s)) }
    func alert<A: View>(_ s: String, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { alert(Text(s), isPresented: isPresented, actions: actions) }
    func alert<A: View, M: View>(_ s: String, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View {
        alert(Text(s), isPresented: isPresented, actions: actions, message: message)
    }
    func confirmationDialog<A: View>(_ s: String, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A) -> some View {
        confirmationDialog(Text(s), isPresented: isPresented, titleVisibility: titleVisibility, actions: actions)
    }
    func confirmationDialog<A: View, M: View>(_ s: String, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View {
        confirmationDialog(Text(s), isPresented: isPresented, titleVisibility: titleVisibility, actions: actions, message: message)
    }

    /// Put on the top view of every window: redraws in the new language, keeps the layout left to right.
    func localized() -> some View { LangRoot { self } }
}

struct LangRoot<Content: View>: View {
    @ObservedObject private var lang = Lang.shared
    @ViewBuilder let content: () -> Content
    var body: some View {
        content().id(lang.code).environment(\.locale, Lang.locale).environment(\.layoutDirection, .leftToRight)
    }
}

/// "Language" row for Settings. The language names are shown in their own script.
struct LanguagePicker: View {
    @ObservedObject private var lang = Lang.shared
    var body: some View {
        Picker(selection: Binding(get: { lang.code }, set: { lang.set($0) })) {
            ForEach(Lang.all, id: \.code) { Text(verbatim: $0.name).tag($0.code) }
        } label: { Text("Language") }
        .pickerStyle(.menu)
    }
}

// Dates on screen use the chosen language and the device's region.
extension Date {
    func formatted(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String { Date.FormatStyle(date: date, time: time, locale: Lang.locale).format(self) }
    func formatted(_ style: Date.FormatStyle) -> String { style.locale(Lang.locale).format(self) }
    func formatted(_ style: Date.RelativeFormatStyle) -> String { var s = style; s.locale = Lang.locale; return s.format(self) }
}
