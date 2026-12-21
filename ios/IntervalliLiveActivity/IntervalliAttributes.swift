import ActivityKit
import Foundation

/// Dati condivisi tra l'app e l'estensione Live Activity.
/// Lo stato contiene gli orari assoluti dell'intervallo corrente:
/// il conto alla rovescia sulla schermata di blocco avanza da solo
/// (Text con timerInterval), senza bisogno di aggiornamenti continui.
@available(iOS 16.1, *)
struct IntervalliAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var nomeIntervallo: String
    var inizioIntervallo: Date
    var fineIntervallo: Date
    var nomeProssimo: String?
    var durataProssimoSecondi: Int?
    var fineTotale: Date
    var inPausa: Bool
    var inAttesa: Bool
    var rimanenteSecondi: Int
  }

  var titolo: String
}
