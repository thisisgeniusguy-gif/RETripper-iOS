// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct BikesView: View {
    @ObservedObject var garage: Garage
    @AppStorage("imperial") private var imperial = false
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Bike?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    RoundButton(icon: "chevron.left", name: "Back to settings", size: 48, fill: Theme.key) { dismiss() }
                    Text("Bikes").font(.system(size: 30, weight: .bold)).accessibilityAddTraits(.isHeader)
                }
                Text("Tap the bike you're riding. Each one remembers its own Pod.")
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.soft)
                ForEach(garage.bikes) { bike in row(bike) }
                Button { editing = Bike(name: "") } label: { Label("Add a bike", systemImage: "plus") }
                    .buttonStyle(WideButtonStyle())
                    .padding(.top, 8)
            }
            .padding(20)
        }
        .background(Theme.panel)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $editing) { bike in BikeForm(garage: garage, bike: bike) }
    }

    private func row(_ bike: Bike) -> some View {
        let active = bike.id == garage.activeID
        return HStack(spacing: 0) {
            Button { garage.select(bike.id) } label: {
                HStack(spacing: 14) {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 26))
                        .foregroundStyle(active ? Theme.go : Theme.dim)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(bike.name).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                        Text(bike.model.rawValue + ", " + RideFormat.economy(bike.kmpl, imperial: imperial))
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.dim)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .padding(18)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(active ? "\(bike.name), riding now" : "Ride \(bike.name)")
            Button { editing = bike } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.soft)
                    .frame(width: 60, height: 60)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Edit \(bike.name)")
        }
        .background(active ? Theme.podCard : Theme.card, in: RoundedRectangle(cornerRadius: 22))
    }
}

/// Adds a bike, or changes or deletes one.
struct BikeForm: View {
    @ObservedObject var garage: Garage
    @State var bike: Bike
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    private var isNew: Bool { !garage.bikes.contains { $0.id == bike.id } }
    private var name: String { bike.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SheetHeader(title: isNew ? "Add a bike" : "Edit bike")
                field("Name") {
                    TextField("", text: $bike.name, prompt: Text("Like My Hunter").foregroundStyle(Theme.dim))
                        .accessibilityLabel("Bike name")
                        .submitLabel(.done)
                        .onChange(of: bike.name) { if bike.name.count > 30 { bike.name = String(bike.name.prefix(30)) } }
                }
                field("Model") {
                    Picker("Model", selection: $bike.model) {
                        ForEach(BikeModel.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if bike.model == .custom {
                    field("Kilometres per litre") {
                        TextField("35", value: $bike.customKmpl, format: .number)
                            .accessibilityLabel("Kilometres per litre")
                            .keyboardType(.decimalPad)
                    }
                }
                Button(isNew ? "Add bike" : "Save") {
                    bike.name = name
                    garage.save(bike)
                    dismiss()
                }
                .buttonStyle(WideButtonStyle(fill: name.isEmpty ? Theme.key : Theme.go, text: name.isEmpty ? Theme.soft : Theme.panel))
                .disabled(name.isEmpty)
                if !isNew {
                    if garage.bikes.count > 1 {
                        Button("Delete bike") { confirmDelete = true }
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.love)
                            .frame(maxWidth: .infinity, minHeight: 52)
                    } else {
                        Text("This is your only bike, so it can't be deleted. Add another one first.")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.soft)
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.panel)
        .tint(Theme.go)
        .confirmationDialog("Delete \(bike.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete bike", role: .destructive) {
                garage.remove(bike.id)
                dismiss()
            }
        } message: {
            Text("Its Pod pairing is removed from this app. Your saved trips stay.")
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.dim)
            content()
                .font(.system(size: 18, weight: .medium))
                .padding(.horizontal, 16)
                .frame(minHeight: 58)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
        }
    }
}
