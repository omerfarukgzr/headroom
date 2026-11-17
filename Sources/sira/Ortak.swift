import Darwin
import Foundation

/// Sırası gelmeyen komutun çıkış kodu (EX_TEMPFAIL).
let SIRADA: Int32 = 75

func hata(_ metin: String) {
    FileHandle.standardError.write(Data((metin + "\n").utf8))
}

func simdi() -> Double { Date().timeIntervalSince1970 }

/// Bu programın yolu; hook komutu ve gözcü bununla çağrılır.
func benimYolum() -> String { Bundle.main.executablePath ?? CommandLine.arguments[0] }
