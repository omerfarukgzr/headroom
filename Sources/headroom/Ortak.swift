import Darwin
import Foundation

/// Sırası gelmeyen komutun çıkış kodu (EX_TEMPFAIL).
let SIRADA: Int32 = 75

func hata(_ metin: String) {
    FileHandle.standardError.write(Data((metin + "\n").utf8))
}

func simdi() -> Double { Date().timeIntervalSince1970 }

/// Bu programın yolu; hook komutu ve gözcü bununla çağrılır. Program `sira` ya da `hr` bağıyla çağrılmışsa bağın
/// gösterdiği dosya (`headroom`) kullanılır: yeni sarma hangi adla çağrılırsa çağrılsın aynı yolu yazar. Yalnız son
/// bileşen çözülür; klasör yolu olduğu gibi kalır (izin kuralları bu yolla eşleşir).
func benimYolum() -> String {
    let yol = Bundle.main.executablePath ?? CommandLine.arguments[0]
    guard let hedef = try? FileManager.default.destinationOfSymbolicLink(atPath: yol) else { return yol }
    return hedef.hasPrefix("/") ? hedef : ((yol as NSString).deletingLastPathComponent as NSString).appendingPathComponent(hedef)
}
