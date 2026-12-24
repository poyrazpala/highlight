import SwiftUI

/// Step-by-step onboarding screen explaining how to use Highlight's floating toolbar
/// in Safari and over any PDF app without importing files.
struct ExtensionSetupGuideView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heroBanner

                    GuideCard(
                        badge: "1. Web Makaleleri",
                        title: "Safari Yandan Yüzen Boyama Toolbar'ı",
                        systemImage: "safari.fill",
                        tint: .blue,
                        steps: [
                            "Ayarlar → Uygulamalar → Safari → Uzantılar → Highlight'ı açın ve tüm siteler için izin verin.",
                            "Safari'de herhangi bir İngilizce makale açtığınızda sağ kenarda yüzen Highlight toolbar'ı belirir.",
                            "Toolbar'dan 'Kalem'i seçip parmağınızla veya Apple Pencil ile kelimenin üstünü çizin; Türkçesi hemen yanında açılır. İki parmakla sayfayı kaydırabilirsiniz.",
                            "Safari'de bir PDF bağlantısı açtığınızda da aynı toolbar çıkar. Çıkmazsa adres çubuğundaki uzantı menüsünden Highlight → 'PDF Aç'a dokunun."
                        ]
                    )

                    GuideCard(
                        badge: "2. PDF & Diğer Uygulamalar",
                        title: "Paylaş → Highlight ile Boya Katmanı",
                        systemImage: "highlighter",
                        tint: .orange,
                        steps: [
                            "Dosyalar, Kitaplar, Chrome, Mail veya WhatsApp'ta bir PDF okurken Paylaş düğmesine dokunun.",
                            "Listeden 'Highlight ile Boya' aksiyonunu seçin (Favorilere sabitleyebilirsiniz).",
                            "Dosyayı içeri yüklemeden, olduğu yerde yandan yüzen boyama toolbar'ıyla açılır: 1 parmakla boyayın veya kelimeye dokunun, 2 parmakla kaydırıp yakınlaştırın."
                        ]
                    )

                    LicensesCard()
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Yüzen Toolbar Kurulumu")
        }
    }

    private var heroBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Dosya Yüklemeden Olduğun Yerde Boya", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text("Highlight, okuduğun web sayfasının veya PDF'in üstünde yandan yüzen bir fosforlu kalem olarak çalışır. Boyadığın her kelime çevrimdışı sözlükten çevrilir ve Kelime Defteri'nde birikir.")
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// The dictionary's licences ask for its sources to be named.
private struct LicensesCard: View {
    private static let sources: [(name: String, use: String, address: String)] = [
        ("Wiktionary · CC BY-SA 4.0", "Anlamların ve okunuşların çoğu; Kaikki.org üzerinden alındı, seçilip düzenlendi.", "https://www.wiktionary.org/"),
        ("Tatoeba · CC BY 2.0 FR", "Anlamların sırası buradaki cümle çiftlerine göre belirlendi.", "https://tatoeba.org/"),
        ("PDF.js · Apache 2.0", "Safari'deki PDF görüntüleyicisi.", "https://mozilla.github.io/pdf.js/")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Kaynaklar ve Lisanslar")
                .font(.headline)
            ForEach(Self.sources, id: \.name) { source in
                VStack(alignment: .leading, spacing: 2) {
                    if let url = URL(string: source.address) {
                        Link(source.name, destination: url)
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(source.use)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Text("Bazı karşılıklar bu uygulama için bir yapay zekâ asistanıyla yazıldı ve bir sözlük uzmanınca denetlenmedi.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct GuideCard: View {
    let badge: String
    let title: String
    let systemImage: String
    let tint: Color
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(badge.uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.headline)
                }
            }

            Divider()

            ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(idx + 1)")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(tint, in: Circle())

                    Text(step)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
