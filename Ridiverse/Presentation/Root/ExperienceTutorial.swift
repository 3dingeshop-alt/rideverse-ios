import SwiftUI

struct ExperienceTutorial:View {
    let done:()->Void
    @State private var page=0
    private var pages:[(String,String,String)] {[
        ("plus.app",featureText("Dein Feed","Your feed"),featureText("Mit dem +-Knopf unten erstellst du Videos, Bilder und Textbeiträge.","Use the + button at the bottom to create videos, images and text posts.")),
        ("figure.outdoor.cycle",featureText("Einfach losfahren","Just ride"),featureText("Normale Fahrten funktionieren ohne eingerichtetes SOS. Fahrtdaten und Lernwerte bleiben auf deinem Gerät. Automatische Erkennung kannst du nach drei geeigneten Fahrten bewusst aktivieren.","Normal rides work without SOS setup. Ride and learning data stay on your device. You can explicitly enable automatic detection after three suitable rides.")),
        ("photo",featureText("Deine Garage","Your garage"),featureText("Der +-Knopf öffnet Fahrzeug hinzufügen, Hintergrund hochladen und Hintergrund herunterladen. Fahrzeugfotos bleiben privat im Konto. Nur ausdrücklich geteilte Hintergründe kommen in die Community-Bibliothek.","The + button opens add vehicle, upload background and download background. Vehicle photos stay private in your account. Only explicitly shared backgrounds enter the community library.")),
        ("cross.case",featureText("SOS bewusst einrichten","Set up SOS deliberately"),featureText("Bestätige Notfallkontakte und prüfe die benötigten Berechtigungen vor der Fahrt. SOS ersetzt keinen Notruf. Bei iOS benötigt der Empfang in der geschlossenen App eine Push-fähige Apple-Signierung.","Confirm emergency contacts and check required permissions before your ride. SOS does not replace emergency services. Receiving an SOS with the iOS app closed requires Apple push-capable signing."))
    ] }
    var body:some View {
        VStack(alignment:.leading,spacing:RVSpacing.l){
            HStack{Text("RideVerse").font(.headline);Spacer();Button(featureText("Überspringen","Skip"),action:done)}
            ProgressView(value:Double(page+1),total:Double(pages.count)).tint(AppColor.accent)
            ScrollView{VStack(alignment:.leading,spacing:RVSpacing.l){
                Image(systemName:pages[page].0).font(.largeTitle).foregroundColor(AppColor.accent)
                Text(pages[page].1).font(.title2.bold())
                Text(pages[page].2).font(.body)
            }.frame(maxWidth:.infinity,alignment:.leading)}
            HStack{Text("\(page+1) / \(pages.count)").font(.caption).foregroundColor(AppColor.textSecondary);Spacer()
                Button(page==pages.count-1 ? featureText("Los geht’s","Let's go") : featureText("Weiter","Next")){if page==pages.count-1{done()}else{page+=1}}.buttonStyle(.borderedProminent)
            }
        }.padding(RVSpacing.xl).frame(maxWidth:.infinity,maxHeight:.infinity).background(AppColor.background).foregroundColor(AppColor.textPrimary)
    }
}
