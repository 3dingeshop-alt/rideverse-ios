import Foundation
@main struct VehicleValueChecks {
    static func main() {
        let cases:[(String,String,String,String?)]=[
            ("180f","2a19","50","80 %"),("180f","2a19","ff",nil),
            ("180f","2a19","0102",nil),("1234","2a19","50",nil),
            ("180a","2a29","58 69 61 6f 6d 69","Xiaomi"),("180a","2a29","ff",nil),
            ("180a","2a29","00",nil),("180a","0005","50",nil),
            ("1818","2a63","00 00 FA 00","250 W"),("1818","2a63","00 00 9C FF","-100 W"),
            ("1818","2a63","00 00 FA",nil),("fff0","2a63","00 00 FA 00",nil),
            ("1826","2ad2","00 00 C4 09","25.00 km/h"),("1826","2ad2","01 00 C4 09",nil)
        ]
        for (s,c,h,expected) in cases {precondition(VehicleValueDecoder.decode(s,c,h)?.value==expected,"Vehicle decode mismatch: \(s)/\(c)")}
        precondition(VehicleValueDecoder.decode("0000180f-0000-1000-8000-00805f9b34fb","00002a19-0000-1000-8000-00805f9b34fb","50")?.value=="80 %")
        print("15 vehicle decoder cases passed")
    }
}
