import SwiftUI

/// Veri arka planda okunurken kutunun içinde duran küçük dönen işaret ve "Yükleniyor…" yazısı.
/// Kutu dolu haliyle aynı yerde ve boyda kalır; veri gelince işaret kalkar, hiçbir şey kaymaz.
struct Yukleniyor: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Yükleniyor…").font(Tema.yazi(12)).foregroundStyle(Tema.y2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
