import SwiftUI
struct SafetyNavigationView:View {
 @State private var destination=""
 @Environment(\.openURL) private var openURL
 var body:some View {
  Form {
   TextField(featureText("Ziel oder Adresse","Destination or address"),text:$destination)
   Button(featureText("Navigation starten","Start navigation")){
    var url=URLComponents(string:"https://maps.apple.com/")!
    url.queryItems=[URLQueryItem(name:"daddr",value:destination.trimmingCharacters(in:.whitespacesAndNewlines)),URLQueryItem(name:"dirflg",value:"d")]
    if let address=url.url{openURL(address)}
   }.disabled(destination.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
  }.navigationTitle(featureText("Navigation","Navigation"))
 }
}
