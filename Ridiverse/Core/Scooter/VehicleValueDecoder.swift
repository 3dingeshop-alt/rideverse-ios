import Foundation

/// Bluetooth SIG GATT Supplement: values are decoded only in their specified service.
enum VehicleValueDecoder {
    struct Value { let de:String;let en:String;let value:String? }
    static func short(_ id:String)->Int? {
        let s=id.lowercased()
        if s.count==4 {return Int(s,radix:16)}
        guard s.hasPrefix("0000"),s.hasSuffix("-0000-1000-8000-00805f9b34fb"),s.count==36 else{return nil}
        return Int(s.dropFirst(4).prefix(4),radix:16)
    }
    static func decode(_ service:String,_ characteristic:String,_ hex:String?)->Value? {
        let s=short(service),c=short(characteristic)
        var data:[UInt8]?=nil
        if let clean=hex?.replacingOccurrences(of:" ",with:""),!clean.isEmpty,clean.count<=1024,clean.count%2==0 {
            var bytes:[UInt8]=[];var index=clean.startIndex
            while index<clean.endIndex {
                let end=clean.index(index,offsetBy:2)
                guard let byte=UInt8(clean[index..<end],radix:16) else{return known(s,c,nil)}
                bytes.append(byte);index=end
            };data=bytes
        }
        return known(s,c,data)
    }
    private static func known(_ s:Int?,_ c:Int?,_ b:[UInt8]?)->Value? {
        if s==0x180f && c==0x2a19 {return Value(de:"Akkustand",en:"Battery level",value:b.flatMap{$0.count==1 && $0[0]<=100 ? "\($0[0]) %":nil})}
        if s==0x1818 && c==0x2a63 {
            let v=b.flatMap {v->String? in guard v.count>=4 else{return nil};return "\(Int16(bitPattern:UInt16(v[2]) | UInt16(v[3])<<8)) W"}
            return Value(de:"Tretleistung",en:"Cycling power",value:v)
        }
        if s==0x1826 && c==0x2ad2 {
            let v=b.flatMap{v->String? in guard v.count>=4,v[0]&1==0 else{return nil};return String(format:"%.2f km/h",locale:Locale(identifier:"en_US_POSIX"),Double(UInt16(v[2]) | UInt16(v[3])<<8)/100)}
            return Value(de:"Trainingsgeschwindigkeit",en:"Indoor bike speed",value:v)
        }
        let names:[Int:(String,String)]=[0x2a24:("Modell","Model"),0x2a25:("Seriennummer","Serial number"),0x2a26:("Firmware","Firmware"),0x2a27:("Hardware","Hardware"),0x2a28:("Software","Software"),0x2a29:("Hersteller","Manufacturer")]
        let name = s==0x1800 && c==0x2a00 ? ("Gerätename","Device name") : s==0x180a ? names[c ?? -1] : nil
        guard let name else{return nil}
        let text=b.flatMap{String(bytes:$0,encoding:.utf8)}?.trimmingCharacters(in:CharacterSet(charactersIn:"\0"))
        let value=text.flatMap {t->String? in let v=String(t.prefix(120));return !v.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !v.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) ? v:nil}
        return Value(de:name.0,en:name.1,value:value)
    }
}
