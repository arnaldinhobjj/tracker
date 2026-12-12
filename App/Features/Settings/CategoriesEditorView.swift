import SharedModels
import SwiftUI

/// Settings → Categories → Your categories: make, rename and delete your own categories, each with
/// an icon and a colour. They can then be chosen on a transaction's page, given a budget and used
/// in category rules, like the built-in ones.
struct CategoriesEditorView: View {
    let rules: MerchantCategoryRules

    @State private var categories: [CustomCategory] = CustomCategories.all
    @State private var editing: CategoryForm.Target?
    @State private var deleting: CustomCategory?

    var body: some View {
        List {
            Section {
                if categories.isEmpty {
                    Text("You haven't made any categories yet.")
                        .foregroundStyle(Design.Palette.textSecondary)
                        .accessibilityIdentifier("noCustomCategories")
                }
                ForEach(categories) { category in
                    Button {
                        editing = .existing(category)
                    } label: {
                        Label {
                            Text(verbatim: category.name)
                                .foregroundStyle(Design.Palette.textPrimary)
                        } icon: {
                            Image(systemName: category.symbolName)
                                .foregroundStyle(Color(categoryHex: category.colorHex))
                        }
                    }
                    .accessibilityHint(Text("Rename, or change the icon and colour"))
                    .accessibilityIdentifier("customCategory")
                    .swipeActions {
                        Button("Delete", role: .destructive) { deleting = category }
                    }
                }
                if categories.count < CustomCategories.maximumCount {
                    Button {
                        editing = .new
                    } label: {
                        Label("Add a category", systemImage: "plus.circle")
                    }
                    .accessibilityIdentifier("addCustomCategory")
                }
            } footer: {
                Text("Use them on a transaction's page, for budgets and in category rules. They're kept on this iPhone.")
            }

            Section {
                ForEach(SpendCategory.builtIn, id: \.self) { category in
                    Label(category.displayName, systemImage: category.symbolName)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
            } header: {
                Text("Built in")
            } footer: {
                Text("Built-in categories can't be renamed or deleted.")
            }
        }
        .navigationTitle("Your categories")
        .onAppear { categories = CustomCategories.reloaded() }
        .sheet(item: $editing) { target in
            CategoryForm(target: target, categories: categories) { updated in
                save(updated)
            }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { category in
            Button("Delete", role: .destructive) { delete(category) }
                .accessibilityIdentifier("confirmDeleteCategory")
            Button("Cancel", role: .cancel) {}
        } message: { category in
            Text(deleteMessage(for: category))
        }
    }

    private var deleteTitle: String {
        deleting.map { String(localized: "Delete \($0.name)?") } ?? ""
    }

    private func deleteMessage(for category: CustomCategory) -> String {
        let ruleCount = rules.count(for: category.category)
        let rulesText = ruleCount == 0 ? ""
            : ruleCount == 1 ? String(localized: " Its category rule is removed too.")
            : String(localized: " Its \(ruleCount) category rules are removed too.")
        return String(localized: "Its payments move to Other and its budget is removed.") + rulesText
    }

    private func save(_ updated: [CustomCategory]) {
        categories = updated
        CustomCategories.replace(with: updated)
    }

    private func delete(_ category: CustomCategory) {
        rules.removeRules(for: category.category)
        save(CustomCategories.deleting(category.id, from: categories))
        deleting = nil
    }
}

/// Adding or changing one of the user's categories: its name, icon and colour.
private struct CategoryForm: View {
    enum Target: Identifiable {
        case new
        case existing(CustomCategory)

        var id: String {
            switch self {
            case .new: "new"
            case .existing(let category): category.id
            }
        }
    }

    let target: Target
    let categories: [CustomCategory]
    let onSave: ([CustomCategory]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbolName = CustomCategories.symbolChoices[0]
    @State private var colorHex = CustomCategories.colorChoices[0]
    @State private var hasLoaded = false
    @FocusState private var nameFocused: Bool
    @ScaledMetric(relativeTo: .body) private var swatchSize: CGFloat = 36

    private var editingID: String? {
        if case .existing(let category) = target { return category.id }
        return nil
    }

    private var problem: CustomCategories.NameProblem? {
        CustomCategories.problem(with: name, among: categories, editing: editingID)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: Design.Spacing.md) {
                        Image(systemName: symbolName)
                            .font(.title3)
                            .foregroundStyle(Color(categoryHex: colorHex))
                            .frame(width: swatchSize, height: swatchSize)
                            .background(Color(categoryHex: colorHex).opacity(0.15), in: Circle())
                            .accessibilityHidden(true)
                        TextField("Name", text: $name)
                            .focused($nameFocused)
                            .textInputAutocapitalization(.sentences)
                            .submitLabel(.done)
                            .onChange(of: name) { _, typed in
                                if typed.count > CustomCategories.maximumNameLength {
                                    name = String(typed.prefix(CustomCategories.maximumNameLength))
                                }
                            }
                            .accessibilityIdentifier("customCategoryName")
                    }
                } footer: {
                    if problem == .taken {
                        Text("There's already a category with this name.")
                            .foregroundStyle(Design.Palette.warning)
                            .accessibilityIdentifier("customCategoryNameTaken")
                    }
                }

                Section("Icon") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: swatchSize + Design.Spacing.sm), spacing: Design.Spacing.sm)],
                              spacing: Design.Spacing.sm) {
                        ForEach(CustomCategories.symbolChoices, id: \.self) { symbol in
                            Button {
                                symbolName = symbol
                            } label: {
                                Image(systemName: symbol)
                                    .font(.body)
                                    .frame(width: swatchSize, height: swatchSize)
                                    .foregroundStyle(symbol == symbolName ? Design.Palette.accent : Design.Palette.textPrimary)
                                    .background(symbol == symbolName ? Design.Palette.accentSoft : Design.Palette.nestedBackground,
                                                in: RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous))
                                    .overlay {
                                        if symbol == symbolName {
                                            RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous)
                                                .strokeBorder(Design.Palette.accent, lineWidth: 1.5)
                                        }
                                    }
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text(verbatim: symbol.replacingOccurrences(of: ".", with: " ")))
                            .accessibilityAddTraits(symbol == symbolName ? .isSelected : [])
                            .accessibilityIdentifier("categoryIcon.\(symbol)")
                        }
                    }
                    .padding(.vertical, Design.Spacing.xs)
                }

                Section("Colour") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: swatchSize + Design.Spacing.sm), spacing: Design.Spacing.sm)],
                              spacing: Design.Spacing.sm) {
                        ForEach(CustomCategories.colorChoices, id: \.self) { hex in
                            Button {
                                colorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(categoryHex: hex))
                                    .frame(width: swatchSize, height: swatchSize)
                                    .overlay {
                                        // A tick, so the choice doesn't show by colour alone.
                                        if hex == colorHex {
                                            Image(systemName: "checkmark")
                                                .font(.body.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text(Self.colorName(hex)))
                            .accessibilityAddTraits(hex == colorHex ? .isSelected : [])
                            .accessibilityIdentifier("categoryColour")
                        }
                    }
                    .padding(.vertical, Design.Spacing.xs)
                }
            }
            .navigationTitle(editingID == nil ? "New category" : "Edit category")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(problem != nil)
                        .accessibilityIdentifier("saveCustomCategory")
                }
            }
            .onAppear {
                guard !hasLoaded else { return }
                hasLoaded = true
                switch target {
                case .new:
                    colorHex = CustomCategories.suggestedColor(among: categories)
                    nameFocused = true
                case .existing(let category):
                    name = category.name
                    symbolName = category.symbolName
                    colorHex = category.colorHex
                }
            }
        }
    }

    private func save() {
        let updated: [CustomCategory]?
        if let editingID {
            updated = CustomCategories.updating(editingID, name: name, symbolName: symbolName, colorHex: colorHex, in: categories)
        } else {
            updated = CustomCategories.adding(name: name, symbolName: symbolName, colorHex: colorHex, to: categories)
        }
        guard let updated else { return }
        onSave(updated)
        dismiss()
    }

    /// VoiceOver names for `CustomCategories.colorChoices`.
    private static func colorName(_ hex: UInt32) -> String {
        switch hex {
        case 0xE5484D: String(localized: "Red")
        case 0xF76B15: String(localized: "Orange")
        case 0xB08800: String(localized: "Yellow")
        case 0x30A46C: String(localized: "Green")
        case 0x12A594: String(localized: "Teal")
        case 0x0090FF: String(localized: "Blue")
        case 0x3E63DD: String(localized: "Indigo")
        case 0x8E4EC6: String(localized: "Purple")
        case 0xD6409F: String(localized: "Pink")
        default: String(localized: "Grey")
        }
    }
}

extension Color {
    /// A colour from a category's 0xRRGGBB value, the same in Light and Dark Mode.
    init(categoryHex hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension SpendCategory {
    /// The colour for this category's icon: the user's choice for their own, otherwise `fallback`.
    func tint(or fallback: Color) -> Color {
        colorHex.map(Color.init(categoryHex:)) ?? fallback
    }
}
