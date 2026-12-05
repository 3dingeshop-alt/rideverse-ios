import SwiftUI

struct ScooterConnectView:View {
    @StateObject private var model=ScooterGattInspector()
    @EnvironmentObject private var auth:AuthViewModel
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:RVSpacing.m) {
                Text(featureText("Verbinde ein kompatibles Fahrzeug oder einen Fahrradsensor. Standardisierte Geräte-, Akku-, Leistungs- und Trainingswerte werden automatisch zugeordnet. Geschützte Herstellerfunktionen benötigen eine freigegebene Schnittstelle.","Connect a compatible vehicle or cycling sensor. Standard device, battery, power and training data are mapped automatically. Protected manufacturer functions require an approved interface."))
                    .font(.footnote).foregroundColor(AppColor.textSecondary).padding(RVSpacing.m)
                // Versuch (nur Admin-Konten): Werte eines Xiaomi-Scooters mit eigenem Schlüssel anzeigen.
                if auth.currentUser?.role == .admin {
                    NavigationLink(featureText("Xiaomi-Werte anzeigen (Versuch)","Show Xiaomi values (experiment)")){XiaomiScooterView()}
                        .padding(.horizontal,RVSpacing.m)
                }
                stageContent
            }.padding(.vertical,RVSpacing.m)
        }
        .background(RVBackdrop())
        .navigationTitle(featureText("Fahrzeug verbinden","Connect vehicle"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear{model.disconnect()}
    }
    @ViewBuilder private var stageContent:some View {
        switch model.stage {
        case .idle:
            Button(featureText("Suche starten","Start search")){model.startScan()}.buttonStyle(.borderedProminent)
        case .scanning:
            VehicleScanResults(model:model)
        case .connecting:
            HStack{ProgressView();Text(featureText("Verbinde …","Connecting …"))}.padding(RVSpacing.m)
        case .connected:
            ConnectedVehiclePanel(model:model)
        case .error:
            Text(model.errorMessage ?? featureText("Verbindung fehlgeschlagen.","Connection failed.")).foregroundColor(AppColor.error).padding(RVSpacing.m)
            Button(featureText("Erneut versuchen","Try again")){model.startScan()}.buttonStyle(.borderedProminent)
        }
    }
}

private struct VehicleScanResults:View {
    @ObservedObject var model:ScooterGattInspector
    var body:some View {
        VStack(alignment:.leading,spacing:RVSpacing.m) {
            RVSectionHeader(title:featureText("Bluetooth-Geräte in deiner Nähe","Nearby Bluetooth devices"))
            if model.devices.isEmpty {ProgressView().tint(AppColor.accent).padding(RVSpacing.m)}
            ForEach(model.devices,id:\.id){device in
                Button{model.connect(to:device.id)}label:{
                    HStack {
                        Text(device.name ?? featureText("Unbenanntes Gerät","Unnamed device"))
                        Spacer()
                        Text("\(device.rssi) dBm").font(.caption).foregroundColor(AppColor.textSecondary)
                    }.padding(RVSpacing.m)
                }.buttonStyle(.plain)
                RVDivider()
            }
            Button(featureText("Suche beenden","Stop search")){model.stopScan()}
        }
    }
}

private struct ConnectedVehiclePanel:View {
    @ObservedObject var model:ScooterGattInspector
    @State private var details=false
    private var values:[VehicleValueDecoder.Value] {
        model.characteristics.compactMap { c in
            VehicleValueDecoder.decode(c.serviceUUID,c.characteristicUUID,model.lastValues[c.characteristicUUID])
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:RVSpacing.m) {
            RVSectionHeader(title:featureText("Dein Fahrzeug","Your vehicle"))
            VehicleDecodedValues(values:values)
            Button(featureText("Technische Details","Technical details")){details.toggle()}
            if details {VehicleTechnicalValues(characteristics:Array(model.characteristics.prefix(64)),lastValues:model.lastValues)}
            Button(featureText("Trennen","Disconnect")){model.disconnect()}
        }
    }
}

private struct VehicleDecodedValues:View {
    let values:[VehicleValueDecoder.Value]
    var body:some View {
        RVGroup {
            VStack(alignment:.leading,spacing:RVSpacing.m) {
                if values.isEmpty {
                    Text(featureText("Dieses Fahrzeug nutzt eine noch nicht unterstützte Herstellerschnittstelle. Es werden keine Werte oder Steuerbefehle geraten.","This vehicle uses an unsupported manufacturer interface. Values and control commands are never guessed.")).font(.footnote).foregroundColor(AppColor.textSecondary)
                }
                ForEach(values.indices,id:\.self){index in
                    VehicleDecodedRow(value:values[index])
                }
            }.padding(RVSpacing.m)
        }
    }
}

private struct VehicleDecodedRow:View {
    let value:VehicleValueDecoder.Value
    var body:some View {
        HStack {
            Text(featureText(value.de,value.en))
            Spacer()
            Text(value.value ?? featureText("Noch nicht verfügbar","Not available yet")).foregroundColor(AppColor.textSecondary)
        }.font(.subheadline)
    }
}

private struct VehicleTechnicalValues:View {
    let characteristics:[ScooterCharacteristicInfo]
    let lastValues:[String:String]
    var body:some View {
        VStack(alignment:.leading,spacing:RVSpacing.m) {
            ForEach(characteristics){c in
                VStack(alignment:.leading,spacing:RVSpacing.xs) {
                    Text(c.characteristicUUID).font(.footnote)
                    Text(lastValues[c.characteristicUUID] ?? "–").font(.caption).foregroundColor(AppColor.textSecondary)
                }.padding(RVSpacing.m)
                RVDivider()
            }
        }
    }
}
